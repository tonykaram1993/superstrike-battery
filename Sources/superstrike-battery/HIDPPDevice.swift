import Foundation
import IOKit.hid

/// Talks HID++ 2.0 to one Logitech USB device: a wireless receiver, or a mouse on its cable.
///
/// Only the vendor interface is opened, never the one that carries movement and clicks.
@MainActor
final class HIDPPDevice {
    /// Where the mouse's battery feature lives behind this device.
    private struct Mouse {
        let index: UInt8
        let batteryFeature: UInt8
        let name: String
    }

    private struct Pending {
        let id: Int
        let index: UInt8
        let feature: UInt8
        let call: UInt8
        let continuation: CheckedContinuation<[UInt8]?, Never>
    }

    private enum Feature {
        static let root: UInt8 = 0x00
        static let nameAndType: UInt16 = 0x0005
        static let unifiedBattery: UInt16 = 0x1004
    }

    /// Marks our requests, so replies meant for other software are ignored.
    private static let softwareID: UInt8 = 0x0A
    private static let longReport: UInt8 = 0x11
    private static let longReportSize = 20
    private static let mouseType: UInt8 = 3
    /// The first two are paired devices behind a receiver. 0xFF is a device on its own cable.
    private static let deviceIndexes: [UInt8] = [1, 2, 0xFF]

    let device: IOHIDDevice
    /// Called when the mouse reports a battery change by itself.
    var onBattery: ((Battery) -> Void)?
    /// Called when the mouse connects to the receiver, for example after sleep.
    var onConnect: (() -> Void)?
    var name: String? { mouse?.name }

    private nonisolated(unsafe) let buffer: UnsafeMutablePointer<UInt8>
    private let bufferSize = 64
    private var mouse: Mouse?
    private var pending: Pending?
    private var lastID = 0

    init?(_ device: IOHIDDevice) {
        guard IOHIDDeviceOpen(device, IOOptionBits(kIOHIDOptionsTypeNone)) == kIOReturnSuccess else { return nil }
        self.device = device
        buffer = .allocate(capacity: bufferSize)
        IOHIDDeviceRegisterInputReportCallback(device, buffer, bufferSize, { context, _, _, _, _, report, length in
            guard let context else { return }
            let bytes = Array(UnsafeBufferPointer(start: report, count: length))
            let address = UInt(bitPattern: context)
            // The manager is scheduled on the main run loop, so this is the main thread.
            MainActor.assumeIsolated {
                guard let pointer = UnsafeRawPointer(bitPattern: address) else { return }
                Unmanaged<HIDPPDevice>.fromOpaque(pointer).takeUnretainedValue().received(bytes)
            }
        }, Unmanaged.passUnretained(self).toOpaque())
    }

    /// Call before dropping the device: the system holds an unretained pointer to it until then.
    func close() {
        IOHIDDeviceRegisterInputReportCallback(device, buffer, bufferSize, nil, nil)
        IOHIDDeviceClose(device, IOOptionBits(kIOHIDOptionsTypeNone))
        finish(with: nil)
        onBattery = nil
        onConnect = nil
    }

    deinit { buffer.deallocate() }

    /// Asks the mouse for its battery. Returns nil if there is no mouse, or it is asleep or off.
    func readBattery() async -> Battery? {
        if mouse == nil { mouse = await findMouse() }
        guard let mouse,
              let reply = await request(mouse.index, mouse.batteryFeature, function: 1) else { return nil }
        return Battery(payload: reply[4...])
    }

    private func findMouse() async -> Mouse? {
        for index in Self.deviceIndexes {
            guard let nameFeature = await featureIndex(of: Feature.nameAndType, on: index),
                  let type = await request(index, nameFeature, function: 2), type[4] == Self.mouseType,
                  let battery = await featureIndex(of: Feature.unifiedBattery, on: index) else { continue }
            let name = await readName(index, nameFeature) ?? "Logitech mouse"
            return Mouse(index: index, batteryFeature: battery, name: name)
        }
        return nil
    }

    /// Feature positions differ between devices, so ask the device where a feature is.
    private func featureIndex(of feature: UInt16, on index: UInt8) async -> UInt8? {
        let parameters = [UInt8(feature >> 8), UInt8(feature & 0xFF)]
        guard let reply = await request(index, Feature.root, function: 0, parameters), reply[4] != 0 else { return nil }
        return reply[4]
    }

    private func readName(_ index: UInt8, _ feature: UInt8) async -> String? {
        guard let reply = await request(index, feature, function: 0) else { return nil }
        let length = Int(reply[4])
        var characters: [UInt8] = []
        while characters.count < length {
            guard let part = await request(index, feature, function: 1, [UInt8(characters.count)]) else { return nil }
            characters += part[4...].prefix(length - characters.count)
        }
        return String(decoding: characters, as: UTF8.self)
    }

    /// Sends one request and waits for its reply. Callers must not overlap requests.
    private func request(
        _ index: UInt8, _ feature: UInt8, function: UInt8, _ parameters: [UInt8] = []
    ) async -> [UInt8]? {
        let call = function << 4 | Self.softwareID
        var report = [Self.longReport, index, feature, call] + parameters
        report += [UInt8](repeating: 0, count: Self.longReportSize - report.count)
        lastID += 1
        let id = lastID

        return await withCheckedContinuation { continuation in
            finish(with: nil)
            pending = Pending(id: id, index: index, feature: feature, call: call, continuation: continuation)
            let result = IOHIDDeviceSetReport(
                device, kIOHIDReportTypeOutput, CFIndex(Self.longReport), report, report.count)
            guard result == kIOReturnSuccess else { return finish(with: nil) }
            Task {
                try? await Task.sleep(for: .seconds(1))
                if self.pending?.id == id { self.finish(with: nil) }
            }
        }
    }

    private func finish(with reply: [UInt8]?) {
        let finished = pending
        pending = nil
        finished?.continuation.resume(returning: reply)
    }

    private func received(_ report: [UInt8]) {
        guard report.count >= 7 else { return }
        if let pending, report[1] == pending.index {
            let isError = report[2] == 0x8F || report[2] == 0xFF
            if isError, report[3] == pending.feature, report[4] == pending.call { return finish(with: nil) }
            if report[0] == Self.longReport, report.count == Self.longReportSize,
               report[2] == pending.feature, report[3] == pending.call { return finish(with: report) }
        }
        // A battery event has the same payload as a reply, with no function or software ID.
        if let mouse, report[0] == Self.longReport, report[1] == mouse.index,
           report[2] == mouse.batteryFeature, report[3] == 0, let battery = Battery(payload: report[4...]) {
            onBattery?(battery)
        }
        // Receiver notice 0x41: a paired device came or went. Bit 6 set means it went.
        if report[0] == 0x10, report[2] == 0x41, report[4] & 0x40 == 0 { onConnect?() }
    }
}
