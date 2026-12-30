import AppKit
import IOKit.hid

/// Finds the mouse and keeps its battery reading current.
@MainActor
final class BatteryMonitor {
    private static let logitech = 0x046D
    private static let vendorUsagePage = 0xFF00
    private static let pollInterval = Duration.seconds(300)
    /// Used until the mouse answers: it does not reply while it is asleep.
    private static let retryInterval = Duration.seconds(30)

    /// The last known reading. It stays while the mouse sleeps, and clears when the USB device is gone.
    private(set) var battery: Battery?
    private(set) var name: String?
    private(set) var updated: Date?
    var onChange: (() -> Void)?

    private let manager = IOHIDManagerCreate(kCFAllocatorDefault, IOOptionBits(kIOHIDOptionsTypeNone))
    private var devices: [HIDPPDevice] = []
    private var isRefreshing = false
    private var needsRefresh = false
    private var nextPoll: Task<Void, Never>?

    func start() {
        let matching: [String: Int] = [
            kIOHIDVendorIDKey: Self.logitech,
            kIOHIDPrimaryUsagePageKey: Self.vendorUsagePage,
        ]
        IOHIDManagerSetDeviceMatching(manager, matching as CFDictionary)
        // The monitor lives as long as the app, so an unretained pointer is safe here.
        let context = Unmanaged.passUnretained(self).toOpaque()
        IOHIDManagerRegisterDeviceMatchingCallback(manager, { context, _, _, device in
            BatteryMonitor.onMain(context, device) { $0.attached($1) }
        }, context)
        IOHIDManagerRegisterDeviceRemovalCallback(manager, { context, _, _, device in
            BatteryMonitor.onMain(context, device) { $0.detached($1) }
        }, context)
        IOHIDManagerScheduleWithRunLoop(manager, CFRunLoopGetMain(), CFRunLoopMode.commonModes.rawValue)
        IOHIDManagerOpen(manager, IOOptionBits(kIOHIDOptionsTypeNone))

        NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didWakeNotification, object: nil, queue: .main
        ) { _ in
            MainActor.assumeIsolated { self.refresh() }
        }
    }

    /// Asks for a new reading now, then schedules the next one.
    func refresh() {
        guard !isRefreshing else {
            needsRefresh = true
            return
        }
        isRefreshing = true
        nextPoll?.cancel()
        Task {
            var answered = false
            repeat {
                needsRefresh = false
                answered = await poll()
            } while needsRefresh
            isRefreshing = false
            schedulePoll(after: answered ? Self.pollInterval : Self.retryInterval)
        }
    }

    private func poll() async -> Bool {
        for device in devices {
            if let battery = await device.readBattery(), devices.contains(where: { $0 === device }) {
                update(battery, from: device)
                return true
            }
        }
        return false
    }

    private func schedulePoll(after interval: Duration) {
        nextPoll = Task {
            try? await Task.sleep(for: interval)
            if !Task.isCancelled { refresh() }
        }
    }

    private func update(_ battery: Battery, from device: HIDPPDevice) {
        self.battery = battery
        name = device.name
        updated = .now
        onChange?()
    }

    private func attached(_ hidDevice: IOHIDDevice) {
        guard !devices.contains(where: { $0.device == hidDevice }), let device = HIDPPDevice(hidDevice) else { return }
        device.onBattery = { [weak self, weak device] battery in
            guard let self, let device else { return }
            self.update(battery, from: device)
        }
        device.onConnect = { [weak self] in self?.refresh() }
        devices.append(device)
        refresh()
    }

    private func detached(_ hidDevice: IOHIDDevice) {
        guard let position = devices.firstIndex(where: { $0.device == hidDevice }) else { return }
        devices.remove(at: position).close()
        if devices.isEmpty {
            battery = nil
            name = nil
            updated = nil
            onChange?()
        } else {
            refresh()
        }
    }

    /// Hands a system callback, which arrives on the main run loop, to the monitor.
    private nonisolated static func onMain(
        _ context: UnsafeMutableRawPointer?, _ device: IOHIDDevice,
        _ body: @MainActor (BatteryMonitor, IOHIDDevice) -> Void
    ) {
        guard let context else { return }
        nonisolated(unsafe) let monitor = context
        nonisolated(unsafe) let hidDevice = device
        MainActor.assumeIsolated {
            body(Unmanaged<BatteryMonitor>.fromOpaque(monitor).takeUnretainedValue(), hidDevice)
        }
    }
}
