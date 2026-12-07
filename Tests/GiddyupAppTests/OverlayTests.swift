import AppKit
import GiddyupKit
import Testing
@testable import Giddyup

/// Exercises the app shell the way the window server does: mouse events delivered to
/// the overlay window, which must find their way to the right spot on the stage.
@MainActor
@Suite(.serialized) struct OverlayTests {
    private static let frame: CGFloat = 1.0 / 60.0

    /// An overlay whose stage is stepped by the test instead of by the display.
    private func makeOverlay() throws -> OverlayController {
        _ = NSApplication.shared
        let overlay = try OverlayController()
        overlay.show()
        overlay.view.isPaused = true
        return overlay
    }

    private func step(_ overlay: OverlayController, for seconds: CGFloat) {
        var elapsed: CGFloat = 0
        while elapsed < seconds {
            overlay.scene.advance(by: Self.frame)
            elapsed += Self.frame
        }
    }

    /// Delivers a mouse event to the overlay window at a point given in screen coordinates.
    private func send(_ type: NSEvent.EventType, atScreenPoint point: CGPoint, to overlay: OverlayController) throws {
        let event = try #require(NSEvent.mouseEvent(
            with: type, location: overlay.panel.convertPoint(fromScreen: point), modifierFlags: [],
            timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: overlay.panel.windowNumber,
            context: nil, eventNumber: 0, clickCount: 1, pressure: 1
        ))
        overlay.panel.sendEvent(event)
    }

    @Test func overlayCoversTheScreenAndStaysOutOfTheWay() throws {
        let overlay = try makeOverlay()
        defer { overlay.panel.close() }
        let screen = try #require(NSScreen.screens.first)

        #expect(overlay.panel.frame == screen.frame)
        #expect(!overlay.panel.isOpaque)
        #expect(overlay.panel.backgroundColor == .clear)
        #expect(overlay.view.allowsTransparency)
        // Click-through until the pointer is on something, and never steals focus.
        #expect(overlay.panel.ignoresMouseEvents)
        #expect(!overlay.panel.canBecomeKey)
        #expect(overlay.panel.styleMask.contains(.nonactivatingPanel))
        // The floor is the bottom edge of the screen, not the top of the Dock.
        #expect(overlay.scene.floorHeight == OverlayController.floorHeight)
        #expect(overlay.scene.floorHeight < 10)
    }

    @Test func onlyTheCowboyWantsTheMouse() throws {
        let overlay = try makeOverlay()
        defer { overlay.panel.close() }
        step(overlay, for: 0.2)
        let screen = try #require(NSScreen.screens.first)

        let head = overlay.screenPoint(fromStage: overlay.scene.cowboyHeadPosition)
        #expect(overlay.wantsMouse(atScreenPoint: head))
        // The middle of the screen, the menu bar, and Clawd are all left alone.
        #expect(!overlay.wantsMouse(atScreenPoint: CGPoint(x: screen.frame.midX, y: screen.frame.midY)))
        #expect(!overlay.wantsMouse(atScreenPoint: CGPoint(x: screen.frame.midX, y: screen.frame.maxY - 10)))
        let clawd = try #require(overlay.scene.position(of: .claude))
        #expect(!overlay.wantsMouse(atScreenPoint: overlay.screenPoint(fromStage: CGPoint(x: clawd.x, y: clawd.y + 30))))
    }

    @Test func clickingTheCowboyCracksTheWhip() throws {
        let overlay = try makeOverlay()
        defer { overlay.panel.close() }
        var cracks = 0
        overlay.scene.onEvent = { event in
            if case .crack = event { cracks += 1 }
        }
        step(overlay, for: 0.2)

        let head = overlay.screenPoint(fromStage: overlay.scene.cowboyHeadPosition)
        try send(.leftMouseDown, atScreenPoint: head, to: overlay)
        try send(.leftMouseUp, atScreenPoint: head, to: overlay)
        step(overlay, for: 1.5)
        #expect(cracks == 1)
    }

    @Test func draggingTheCowboyLiftsHimAndDroppingLetsHimFall() throws {
        let overlay = try makeOverlay()
        defer { overlay.panel.close() }
        step(overlay, for: 0.2)

        let scene = overlay.scene
        let grabbedAt = scene.cowboyHeadPosition
        let lifted = CGPoint(x: grabbedAt.x + 40, y: grabbedAt.y + 260)
        try send(.leftMouseDown, atScreenPoint: overlay.screenPoint(fromStage: grabbedAt), to: overlay)
        for index in 1...30 {
            let point = lerp(grabbedAt, lifted, CGFloat(index) / 30)
            try send(.leftMouseDragged, atScreenPoint: overlay.screenPoint(fromStage: point), to: overlay)
            step(overlay, for: Self.frame)
        }
        step(overlay, for: 0.5)

        // He hangs from the pointer by his head, off his feet.
        #expect(!scene.isCowboyStanding)
        #expect(scene.cowboyHeadPosition.distance(to: lifted) < 2)
        // While he is held the whole overlay takes the mouse, wherever the pointer goes.
        #expect(overlay.wantsMouse(atScreenPoint: .zero))

        try send(.leftMouseUp, atScreenPoint: overlay.screenPoint(fromStage: lifted), to: overlay)
        step(overlay, for: 6)
        #expect(scene.isCowboyStanding)
        #expect(abs(scene.cowboyHeadPosition.y - grabbedAt.y) < 6)
    }
}
