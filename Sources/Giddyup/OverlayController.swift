import AppKit
import GiddyupKit
import SpriteKit

/// Owns the transparent, screen-sized window the characters live in, and keeps it
/// out of the way: it only accepts the mouse while the pointer is on the cowboy.
@MainActor
final class OverlayController {
    let scene: StageScene
    let panel: OverlayPanel
    let view: StageView
    private var screenObserver: NSObjectProtocol?
    private var layoutCheckCountdown = 0

    enum StartupError: Error, CustomStringConvertible {
        case noScreen

        var description: String { "No display is attached." }
    }

    init() throws {
        guard let screen = Self.stageScreen else { throw StartupError.noScreen }
        scene = try StageScene(
            size: screen.frame.size,
            floorY: Self.floorHeight(on: screen),
            pixelsPerPoint: screen.backingScaleFactor,
            seed: UInt64.random(in: .min ... .max)
        )
        panel = OverlayPanel(frame: screen.frame)
        view = StageView(frame: CGRect(origin: .zero, size: screen.frame.size))
        view.autoresizingMask = [.width, .height]
        view.allowsTransparency = true
        view.preferredFramesPerSecond = 60
        view.ignoresSiblingOrder = false
        panel.contentView = view
        view.presentScene(scene)

        scene.onFrame = { [weak self] in self?.frameDidRender() }
        screenObserver = NotificationCenter.default.addObserver(
            forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.relayout() }
        }
    }

    func show() {
        panel.orderFrontRegardless()
    }

    /// The characters live on the primary display, the one with the menu bar.
    private static var stageScreen: NSScreen? {
        NSScreen.screens.first ?? NSScreen.main
    }

    /// Height of the floor above the bottom of the screen: the top of the Dock when it
    /// sits along the bottom edge, otherwise the bottom of the screen itself.
    private static func floorHeight(on screen: NSScreen) -> CGFloat {
        max(0, screen.visibleFrame.minY - screen.frame.minY)
    }

    private func frameDidRender() {
        updateMousePassThrough()
        // The Dock can be resized, hidden or moved without any notification, so look
        // for a changed floor about once a second.
        layoutCheckCountdown -= 1
        if layoutCheckCountdown <= 0 {
            layoutCheckCountdown = 60
            relayout()
        }
    }

    /// Clicks fall through the overlay to whatever is underneath, except when the
    /// pointer is over something on stage that wants it.
    private func updateMousePassThrough() {
        let wantsPointer = wantsMouse(atScreenPoint: NSEvent.mouseLocation)
        if panel.ignoresMouseEvents == wantsPointer {
            panel.ignoresMouseEvents = !wantsPointer
        }
    }

    /// Whether a point on the screen is over something on stage that reacts to the mouse.
    func wantsMouse(atScreenPoint point: CGPoint) -> Bool {
        scene.wantsPointer(at: stagePoint(fromScreen: point))
    }

    /// Converts a point in screen coordinates to stage coordinates.
    func stagePoint(fromScreen point: CGPoint) -> CGPoint {
        let inWindow = panel.convertPoint(fromScreen: point)
        return view.convert(view.convert(inWindow, from: nil), to: scene)
    }

    /// Converts a point in stage coordinates to screen coordinates.
    func screenPoint(fromStage point: CGPoint) -> CGPoint {
        let inWindow = view.convert(view.convert(point, from: scene), to: nil)
        return panel.convertPoint(toScreen: inWindow)
    }

    private func relayout() {
        guard let screen = Self.stageScreen else { return }
        let floor = Self.floorHeight(on: screen)
        if panel.frame != screen.frame {
            panel.setFrame(screen.frame, display: true)
        }
        if scene.size != screen.frame.size || scene.floorHeight != floor {
            scene.layout(size: screen.frame.size, floorY: floor)
        }
    }
}

/// A borderless, see-through panel that floats over everything, on every Space, and
/// never takes focus away from the app you are working in.
final class OverlayPanel: NSPanel {
    init(frame: CGRect) {
        super.init(contentRect: frame, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        isOpaque = false
        backgroundColor = .clear
        hasShadow = false
        level = .statusBar
        collectionBehavior = [.canJoinAllSpaces, .stationary, .fullScreenAuxiliary, .ignoresCycle]
        ignoresMouseEvents = true
        hidesOnDeactivate = false
        isReleasedWhenClosed = false
        isMovable = false
        animationBehavior = .none
    }

    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }
}

/// Hosts the stage and turns mouse events into pointer input for it.
final class StageView: SKView {
    private var stage: StageScene? { scene as? StageScene }

    // The app is never active, so every click on the cowboy is a "first" click.
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func mouseDown(with event: NSEvent) {
        guard let stage else { return }
        stage.pointerDown(at: event.location(in: stage))
    }

    override func mouseDragged(with event: NSEvent) {
        guard let stage else { return }
        stage.pointerMoved(to: event.location(in: stage))
    }

    override func mouseUp(with event: NSEvent) {
        guard let stage else { return }
        stage.pointerUp(at: event.location(in: stage))
    }
}
