import AppKit

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private var overlay: OverlayController?
    private var statusItem: StatusItemController?
    private var animationActivity: NSObjectProtocol?

    func applicationDidFinishLaunching(_ notification: Notification) {
        // The app is always in the background, which makes it a candidate for App Nap.
        // Napping throttles the frame clock and the characters would stutter, so opt
        // out. This does not keep the Mac or its display awake.
        animationActivity = ProcessInfo.processInfo.beginActivity(
            options: .userInitiatedAllowingIdleSystemSleep, reason: "Animating the desktop characters"
        )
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
