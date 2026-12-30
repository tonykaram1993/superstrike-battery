import AppKit
import ServiceManagement

/// The menu bar item and its menu.
@MainActor
final class StatusItem: NSObject, NSMenuDelegate {
    private let monitor: BatteryMonitor
    private let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
    private let menu = NSMenu()

    init(monitor: BatteryMonitor) {
        self.monitor = monitor
        super.init()
        menu.delegate = self
        item.menu = menu
        item.button?.imagePosition = .imageLeading
        monitor.onChange = { [weak self] in self?.update() }
        update()
    }

    private func update() {
        guard let button = item.button else { return }
        Self.draw(monitor.battery, in: button)
        button.setAccessibilityLabel("Mouse battery: \(Self.describe(monitor.battery))")
        rebuildMenu()
    }

    static func draw(_ battery: Battery?, in button: NSStatusBarButton) {
        let isLow = battery?.isLow ?? false
        let symbol = battery?.state == .charging ? "bolt.fill" : "computermouse.fill"
        var configuration = NSImage.SymbolConfiguration(pointSize: 12, weight: .regular)
        if isLow { configuration = configuration.applying(.init(paletteColors: [.systemRed])) }
        let image = NSImage(systemSymbolName: symbol, accessibilityDescription: nil)?
            .withSymbolConfiguration(configuration)
        image?.isTemplate = !isLow
        button.image = image

        var attributes: [NSAttributedString.Key: Any] = [
            .font: NSFont.monospacedDigitSystemFont(ofSize: NSFont.systemFontSize, weight: .regular)
        ]
        if isLow { attributes[.foregroundColor] = NSColor.systemRed }
        let text = battery.map { "\($0.percent)%" } ?? "–"
        button.attributedTitle = NSAttributedString(string: " " + text, attributes: attributes)
    }

    private static func describe(_ battery: Battery?) -> String {
        guard let battery else { return "Waiting for the mouse" }
        switch battery.state {
        case .discharging: return "\(battery.percent)%"
        case .charging: return "\(battery.percent)%, charging"
        case .full: return "\(battery.percent)%, fully charged"
        case .error: return "\(battery.percent)%, charging problem"
        }
    }

    // MARK: Menu

    func menuNeedsUpdate(_ menu: NSMenu) { rebuildMenu() }

    func menuWillOpen(_ menu: NSMenu) { monitor.refresh() }

    private func rebuildMenu() {
        menu.removeAllItems()
        if let name = monitor.name { menu.addItem(.sectionHeader(title: name)) }
        menu.addItem(label(Self.describe(monitor.battery)))
        if let updated = monitor.updated {
            menu.addItem(label("Updated at \(updated.formatted(date: .omitted, time: .shortened))"))
        }
        menu.addItem(.separator())
        let login = NSMenuItem(title: "Start at Login", action: #selector(toggleLogin), keyEquivalent: "")
        login.target = self
        login.state = SMAppService.mainApp.status == .enabled ? .on : .off
        menu.addItem(login)
        menu.addItem(NSMenuItem(title: "Quit", action: #selector(NSApplication.terminate), keyEquivalent: "q"))
    }

    private func label(_ title: String) -> NSMenuItem {
        let item = NSMenuItem(title: title, action: nil, keyEquivalent: "")
        item.isEnabled = false
        return item
    }

    @objc private func toggleLogin() {
        let service = SMAppService.mainApp
        do {
            if service.status == .enabled { try service.unregister() } else { try service.register() }
        } catch {
            NSApp.activate()
            NSAlert(error: error).runModal()
        }
        if service.status == .requiresApproval { SMAppService.openSystemSettingsLoginItems() }
    }
}
