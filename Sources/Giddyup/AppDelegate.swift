import AppKit

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private var overlay: OverlayController?
    private var statusItem: StatusItemController?

    func applicationDidFinishLaunching(_ notification: Notification) {
        do {
            let overlay = try OverlayController()
            self.overlay = overlay
            statusItem = StatusItemController(onCrack: { [weak overlay] in
                overlay?.scene.crackWhip()
            })
            overlay.show()
        } catch {
            let alert = NSAlert()
            alert.messageText = "Giddyup could not start"
            alert.informativeText = String(describing: error)
            alert.runModal()
            NSApp.terminate(nil)
        }
    }
}
