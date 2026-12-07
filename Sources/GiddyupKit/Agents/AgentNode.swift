import SpriteKit

/// One agent on the floor: wanders about minding its own business, and bolts when the
/// whip lands.
///
/// This is the behaviour every agent shares. What the agent looks like while doing it
/// is up to its `AgentRig`.
@MainActor
public final class AgentNode: SKNode {
    private static let sprintDuration: CGFloat = 2.4
    private static let edgeMargin: CGFloat = 64
    /// How high repeated whipping can keep it in the air, in jump heights.
    private static let juggleCeiling: CGFloat = 1.6

    // MARK: Events

    /// Called while sprinting, each time a bead of sweat flies off: position and run direction.
    public var onSweat: ((CGPoint, CGFloat) -> Void)?
    /// Called when the agent lands after being whipped into the air.
    public var onLanding: ((CGPoint) -> Void)?

    // MARK: State

    private enum Activity {
        case walking(to: CGFloat)
        case pausing(remaining: CGFloat)
        case airborne(velocity: CGFloat, direction: CGFloat)
        case sprinting(remaining: CGFloat, direction: CGFloat)
    }

    public let kind: AgentKind
    public private(set) var x: CGFloat
    private let rig: AgentRig
    private var floorY: CGFloat
    private var range: ClosedRange<CGFloat>
    private var activity: Activity = .pausing(remaining: 0.6)
    private var random: SeededRandom
    private var look = AgentLook()

    private var blinkIn: CGFloat = 2
    private var blinkLeft: CGFloat = 0
    private var startledLeft: CGFloat = 0
    private var sweatIn: CGFloat = 0
    /// Vertical squash factor, 1 at rest, on a spring so it wobbles back.
    private var squash: CGFloat = 1
    private var squashVelocity: CGFloat = 0
    /// 0 when absent, 1 when fully on stage. Agents pop in and out through this.
    private var presence: CGFloat = 0
    public private(set) var isLeaving = false

    // MARK: Nodes

    private let mount = SKNode()
    private let stretch = SKNode()
    private let shadow = SKSpriteNode(texture: Textures.shadow)

    // MARK: - Setup

    public init(kind: AgentKind, pixelsPerPoint: CGFloat, x: CGFloat, floorY: CGFloat, bounds: CGRect, seed: UInt64) throws {
        self.kind = kind
        rig = try AgentRigs.make(kind, pixelsPerPoint: pixelsPerPoint)
        self.x = x
        self.floorY = floorY
        range = Self.walkRange(in: bounds)
        random = SeededRandom(seed: seed)
        super.init()

        shadow.zPosition = -1
        addChild(shadow)
        addChild(mount)
        mount.addChild(stretch)
        stretch.addChild(rig.node)
        look.gaze = CGFloat.random(in: 0...1, using: &random) < 0.5 ? -1 : 1
        blinkIn = CGFloat.random(in: 0.8...4, using: &random)
        syncSprites()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    private static func walkRange(in bounds: CGRect) -> ClosedRange<CGFloat> {
        let low = bounds.minX + edgeMargin
        return low...max(low, bounds.maxX - edgeMargin)
    }

    /// Call when the screen or the floor moves.
    public func layout(bounds: CGRect, floorY: CGFloat) {
        self.floorY = floorY
        range = Self.walkRange(in: bounds)
        x = clamp(x, range.lowerBound, range.upperBound)
    }

    // MARK: - Queries

    /// Where the whip should land: the middle of the agent's back.
    public var whipTarget: CGPoint {
        CGPoint(x: x, y: floorY + look.hop + rig.topHeight - 4)
    }

    public func isHit(at point: CGPoint) -> Bool {
        abs(point.x - x) <= rig.halfWidth && point.y >= floorY && point.y <= floorY + look.hop + rig.topHeight
    }

    /// True once a dismissed agent has finished shrinking away and can be removed.
    public var isGone: Bool { isLeaving && presence < 0.03 }

    // MARK: - Commands

    /// The whip has landed. The agent yelps into the air, then runs from wherever it came from.
    public func whip(from sourceX: CGFloat) {
        var direction: CGFloat = sourceX <= x ? 1 : -1
        // Cornered against a screen edge, the only way out is back past the cowboy.
        if direction > 0, x >= range.upperBound - 4 { direction = -1 }
        if direction < 0, x <= range.lowerBound + 4 { direction = 1 }
        activity = .airborne(velocity: launchSpeed, direction: direction)
        look.gaze = direction
        squash = 0.7
        squashVelocity = 0
    }

    /// How hard the whip sends it upward. From the floor that is a full jump. Caught
    /// again in mid-air it is popped back up, but only to a ceiling a little above a
    /// single jump, so a flurry juggles it rather than sending it into orbit.
    private var launchSpeed: CGFloat {
        let traits = rig.traits
        let jumpHeight = traits.jumpSpeed * traits.jumpSpeed / (2 * traits.gravity)
        let headroom = max(jumpHeight * Self.juggleCeiling - look.hop, 0)
        return min(traits.jumpSpeed, sqrt(2 * traits.gravity * headroom))
    }

    /// Sends the agent off stage. It shrinks away; remove it once `isGone`.
    public func dismiss() {
        isLeaving = true
    }

    // MARK: - Frame update

    /// Advances the agent by `dt` seconds. `watchX` is where the cowboy is, to glance at.
    public func update(dt: CGFloat, watchX: CGFloat) {
        let traits = rig.traits
        look.time += dt
        look.dt = dt
        look.effort = 0
        look.isMoving = false

        switch activity {
        case .walking(let destination):
            let direction: CGFloat = destination >= x ? 1 : -1
            look.gaze = direction
            look.isMoving = true
            travel(direction * traits.walkSpeed * dt)
            if (destination - x) * direction <= 0 {
                activity = .pausing(remaining: CGFloat.random(in: 0.7...2.6, using: &random))
            }

        case .pausing(var remaining):
            remaining -= dt
            // Standing still, keep a nervous eye on the cowboy, and come to rest with
            // every foot on the floor rather than frozen mid-step.
            look.gaze = watchX >= x ? 1 : -1
            let planted = (look.walkPhase / .pi).rounded() * .pi
            look.walkPhase += (planted - look.walkPhase) * (1 - exp(-dt * 14))
            if remaining <= 0 {
                activity = .walking(to: pickDestination())
            } else {
                activity = .pausing(remaining: remaining)
            }

        case .airborne(var velocity, let direction):
            look.hop += velocity * dt
            velocity -= traits.gravity * dt
            travel(direction * traits.sprintSpeed * 0.45 * dt)
            if look.hop <= 0 {
                look.hop = 0
                squash = 0.74
                squashVelocity = 0
                startledLeft = 0.3
                onLanding?(CGPoint(x: x, y: floorY))
                activity = .sprinting(remaining: Self.sprintDuration, direction: direction)
            } else {
                activity = .airborne(velocity: velocity, direction: direction)
            }

        case .sprinting(var remaining, var direction):
            remaining -= dt
            if (direction > 0 && x >= range.upperBound) || (direction < 0 && x <= range.lowerBound) {
                direction = -direction
            }
            look.gaze = direction
            look.isMoving = true
            // Run flat out, then ease back down to a walk.
            look.effort = Ease.smooth(remaining / 0.5)
            travel(direction * lerp(traits.walkSpeed, traits.sprintSpeed, look.effort) * dt)

            sweatIn -= dt
            if sweatIn <= 0, look.effort > 0.5 {
                sweatIn = CGFloat.random(in: 0.09...0.16, using: &random)
                onSweat?(CGPoint(x: x - direction * rig.halfWidth * 0.45, y: floorY + rig.topHeight * 0.9), direction)
            }
            if remaining <= 0 {
                activity = .walking(to: pickDestination())
            } else {
                activity = .sprinting(remaining: remaining, direction: direction)
            }
        }

        presence += ((isLeaving ? 0 : 1) - presence) * (1 - exp(-dt * 13))
        updateSquash(dt)
        updateEyes(dt)
        syncSprites()
    }

    private func travel(_ distance: CGFloat) {
        let before = x
        x = clamp(x + distance, range.lowerBound, range.upperBound)
        look.walkPhase += abs(x - before) / rig.traits.stride * 2 * .pi
    }

    private func pickDestination() -> CGFloat {
        // Wander somewhere new, far enough away to be worth the walk.
        for _ in 0..<8 {
            let candidate = CGFloat.random(in: range, using: &random)
            if abs(candidate - x) > 90 { return candidate }
        }
        return x < (range.lowerBound + range.upperBound) / 2 ? range.upperBound : range.lowerBound
    }

    private func updateSquash(_ dt: CGFloat) {
        // In the air it stretches tall; on the ground a springy wobble back to shape.
        let target: CGFloat = look.isAirborne ? 1.12 : 1
        squashVelocity += ((target - squash) * 520 - squashVelocity * 17) * dt
        squash = clamp(squash + squashVelocity * dt, 0.6, 1.3)
    }

    private func updateEyes(_ dt: CGFloat) {
        startledLeft = max(0, startledLeft - dt)
        blinkLeft = max(0, blinkLeft - dt)
        blinkIn -= dt
        if blinkIn <= 0 {
            blinkLeft = 0.13
            blinkIn = CGFloat.random(in: 1.8...5.2, using: &random)
        }

        switch activity {
        case .airborne:
            look.eyes = .hurt
        case .sprinting:
            look.eyes = .wide
        case .walking, .pausing:
            look.eyes = startledLeft > 0 ? .wide : (blinkLeft > 0 ? .blink : .open)
        }
    }

    // MARK: - Drawing

    private func syncSprites() {
        mount.position = CGPoint(x: x, y: floorY + look.hop)
        mount.setScale(presence)
        stretch.yScale = squash
        stretch.xScale = 1 / sqrt(squash)
        rig.apply(look)

        let grounded = 1 / (1 + look.hop / 90)
        shadow.position = CGPoint(x: x, y: floorY + 1)
        shadow.size = CGSize(width: rig.halfWidth * 2.1 * grounded * presence, height: 13 * grounded * presence)
        shadow.alpha = grounded * presence
    }
}
