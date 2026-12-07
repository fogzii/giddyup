import AppKit
import GiddyupKit

/// The menu bar item: a cowboy hat with the app's menu hanging off it.
@MainActor
final class StatusItemController: NSObject {
    private let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
    private let onCrack: () -> Void

    init(onCrack: @escaping () -> Void) {
        self.onCrack = onCrack
        super.init()

        if let button = item.button {
            button.image = MenuBarIcon.image()
            button.toolTip = "Giddyup"
            button.setAccessibilityLabel("Giddyup")
        }

        let menu = NSMenu()
        let crack = NSMenuItem(title: "Crack the Whip", action: #selector(crackWhip), keyEquivalent: "")
        crack.target = self
        menu.addItem(crack)
        menu.addItem(.separator())
        let quit = NSMenuItem(title: "Quit Giddyup", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        menu.addItem(quit)
        item.menu = menu
    }

    @objc private func crackWhip() {
        onCrack()
    }
}
