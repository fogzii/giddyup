import AppKit

// Giddyup lives in the menu bar: no Dock icon, no main window, just the overlay.
let application = NSApplication.shared
let delegate = AppDelegate()
application.delegate = delegate
application.setActivationPolicy(.accessory)
application.run()
