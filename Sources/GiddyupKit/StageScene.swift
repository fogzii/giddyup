import SpriteKit

/// The whole show: Clawd, the cowboy, his whip and the effects, on a transparent stage
/// the size of the screen whose floor is the bottom of the desktop.
///
/// The scene knows nothing about windows or menus. Whoever hosts it forwards pointer
/// input, asks for cracks, and listens to `onEvent` (which is where sound will hook in).
@MainActor
public final class StageScene: SKScene {
    /// Things that happen on stage that a host may want to react to, for example with sound.
    public enum Event: Sendable {
        /// The cowboy has started winding up.
        case windup
        /// The whip has landed.
        case crack(at: CGPoint)
        /// Clawd has been hit and yelps.
        case yelp
        /// The cowboy hit the floor. `strength` runs from 0 to 1.
        case thud(strength: CGFloat)
    }

    public var onEvent: ((Event) -> Void)?
    /// Called once per rendered frame, after the stage has been stepped.
    public var onFrame: (() -> Void)?

    private let clawd: ClawdNode
    private let cowboy: CowboyNode
    private let effects: EffectsLayer
    private var taunts: Taunts
    private var floorY: CGFloat
    private var lastUpdate: TimeInterval?
    private var lastThud: CGFloat = -1
    private var clock: CGFloat = 0

    /// A press on the cowboy that has not yet become either a click or a drag.
    private struct Press {
        let start: CGPoint
        var dragging: Bool
    }

    private var press: Press?
    /// How far the pointer may wander during a press and still count as a click.
    private static let clickSlop: CGFloat = 5

    /// - Parameters:
    ///   - size: Size of the stage in points (the screen).
    ///   - floorY: Height of the floor above the bottom of the stage.
    ///   - pixelsPerPoint: Backing scale to render textures at.
    ///   - seed: Seed for everything random, so runs can be reproduced.
    public init(size: CGSize, floorY: CGFloat, pixelsPerPoint: CGFloat, seed: UInt64) throws {
        self.floorY = floorY
        let bounds = CGRect(origin: .zero, size: size)
        clawd = try ClawdNode(
            pixelsPerPoint: pixelsPerPoint, x: size.width * 0.62, floorY: floorY, bounds: bounds, seed: seed
        )
        cowboy = try CowboyNode(pixelsPerPoint: pixelsPerPoint, x: size.width * 0.42, floorY: floorY, bounds: bounds)
        effects = EffectsLayer(pixelsPerPoint: pixelsPerPoint)
        taunts = Taunts(seed: seed &+ 1)
        super.init(size: size)

        backgroundColor = .clear
        scaleMode = .resizeFill
        anchorPoint = .zero

        clawd.zPosition = 10
        cowboy.zPosition = 100
        effects.zPosition = 1000
        addChild(clawd)
        addChild(cowboy)
        addChild(effects)
        wireEvents()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    private var stageBounds: CGRect { CGRect(origin: .zero, size: size) }

    private func wireEvents() {
        cowboy.onWindup = { [weak self] in
            guard let self else { return }
            onEvent?(.windup)
        }
        cowboy.onStrike = { [weak self] point in
            guard let self else { return }
            let cowboyX = cowboy.points[CowboyPoint.pelvis.rawValue].x
            clawd.whip(from: cowboyX)
            effects.crack(at: point, away: point.x >= cowboyX ? 1 : -1, bounds: stageBounds)
            // The taunt lands a beat after the crack, once the sign has had its moment.
            effects.say(
                taunts.next(),
                anchor: { [weak self] in
                    guard let self else { return .zero }
                    return cowboy.headTop + CGPoint(x: cowboy.facing.sign * 8, y: 4)
                },
                facing: cowboy.facing, bounds: stageBounds, delay: 0.3
            )
            onEvent?(.crack(at: point))
            onEvent?(.yelp)
        }
        cowboy.onLanding = { [weak self] point, speed in
            guard let self else { return }
            // One thud per landing, not one per bounce of every limb.
            guard clock - lastThud > 0.25 else { return }
            lastThud = clock
            let strength = clamp((speed - 500) / 1500, 0, 1)
            effects.dust(at: point, strength: strength)
            onEvent?(.thud(strength: strength))
        }
        clawd.onLanding = { [weak self] point in
            self?.effects.dust(at: point, strength: 0.15)
        }
        clawd.onSweat = { [weak self] point, direction in
            self?.effects.sweat(at: point, direction: direction)
        }
    }

    // MARK: - Layout

    /// Call when the screen changes size or the floor (the top of the Dock) moves.
    public func layout(size newSize: CGSize, floorY newFloor: CGFloat) {
        size = newSize
        floorY = newFloor
        clawd.layout(bounds: stageBounds, floorY: newFloor)
        cowboy.layout(bounds: stageBounds, floorY: newFloor)
    }

    // MARK: - Commands and queries

    /// Cracks the whip at Clawd. Queued if the cowboy is busy being thrown around.
    public func crackWhip() {
        cowboy.crack()
    }

    /// Height of the floor above the bottom of the stage.
    public var floorHeight: CGFloat { floorY }

    /// Centre of the cowboy's head, the natural place to grab him.
    public var cowboyHeadPosition: CGPoint { cowboy.points[CowboyPoint.head.rawValue] }

    /// Where Clawd is standing on the floor.
    public var clawdPosition: CGPoint { CGPoint(x: clawd.x, y: floorY) }

    /// True while the cowboy is on his feet (not being dragged, falling or getting up).
    public var isCowboyStanding: Bool { cowboy.isStanding }

    // MARK: - Pointer input

    /// Whether the pointer at `point` is over something that reacts to it. The host uses
    /// this to decide when its window should stop being click-through.
    public func wantsPointer(at point: CGPoint) -> Bool {
        press != nil || cowboy.isHit(at: point)
    }

    public func pointerDown(at point: CGPoint) {
        guard cowboy.isHit(at: point) else { return }
        press = Press(start: point, dragging: false)
    }

    public func pointerMoved(to point: CGPoint) {
        guard var current = press else { return }
        if !current.dragging, point.distance(to: current.start) > Self.clickSlop {
            current.dragging = true
            cowboy.beginDrag(at: current.start)
        }
        if current.dragging {
            cowboy.drag(to: point)
        }
        press = current
    }

    public func pointerUp(at point: CGPoint) {
        guard let current = press else { return }
        press = nil
        if current.dragging {
            cowboy.drag(to: point)
            cowboy.endDrag()
        } else {
            crackWhip()
        }
    }

    // MARK: - Time

    override public func update(_ currentTime: TimeInterval) {
        let elapsed = lastUpdate.map { currentTime - $0 } ?? 0
        lastUpdate = currentTime
        // After a stall (sleep, a long hitch) just resume rather than fast-forward.
        advance(by: CGFloat(clamp(elapsed, 0, 1.0 / 20.0)))
        onFrame?()
    }

    /// Steps the simulation by `dt` seconds.
    public func advance(by dt: CGFloat) {
        guard dt > 0 else { return }
        clock += dt
        let cowboyX = cowboy.points[CowboyPoint.pelvis.rawValue].x
        clawd.update(dt: dt, watchX: cowboyX)
        cowboy.update(dt: dt, aim: clawd.whipTarget)
        effects.update()
    }
}
