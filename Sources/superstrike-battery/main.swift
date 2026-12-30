import AppKit

let app = NSApplication.shared
app.setActivationPolicy(.accessory)
let monitor = BatteryMonitor()
let statusItem = StatusItem(monitor: monitor)
monitor.start()
app.run()
