import SpriteKit

/// Clawd, the Claude Code mascot: scuttles along the floor minding its own business,
/// and bolts when the whip lands.
///
/// Limb motion snaps to the half-pixel grid of the art so it moves like the sprite it is,
/// while travel across the floor stays smooth.
@MainActor
public final class ClawdNode: SKNode {
    // MARK: Tunables

    /// Points per art pixel. Clawd's body is 12x8 pixels.
    static let unit: CGFloat = 6
    private static let walkSpeed: CGFloat = 38
    private static let sprintSpeed: CGFloat = 185
    private static let sprintDuration: CGFloat = 2.4
    /// Floor distance covered by one full leg cycle.
    private static let stride: CGFloat = 26
    private static let jumpSpeed: CGFloat = 430
    private static let fallGravity: CGFloat = 1900
    private static let edgeMargin: CGFloat = 64

    // MARK: Events

    /// Called while sprinting, each time a bead of sweat flies off: position and run direction.
    public var onSweat: ((CGPoint, CGFloat) -> Void)?
    /// Called when Clawd lands after being whipped into the air.
    public var onLanding: ((CGPoint) -> Void)?

    // MARK: State

    private enum Activity {
        case walking(to: CGFloat)
        case pausing(remaining: CGFloat)
        case airborne(velocity: CGFloat, direction: CGFloat)
        case sprinting(remaining: CGFloat, direction: CGFloat)
    }

    private enum Eyes: CaseIterable { case open, blink, hurt, wide }

    public private(set) var x: CGFloat
    private var floorY: CGFloat
    private var range: ClosedRange<CGFloat>
    private var activity: Activity = .pausing(remaining: 0.6)
    private var random: SeededRandom

    /// Height above the floor while jumping.
    private var hop: CGFloat = 0
    private var walkPhase: CGFloat = 0
    /// Direction the eyes look: -1 left, +1 right.
    private var gaze: CGFloat = 1
    private var blinkIn: CGFloat = 2
    private var blinkLeft: CGFloat = 0
    private var startledLeft: CGFloat = 0
    private var sweatIn: CGFloat = 0
    /// Vertical squash factor, 1 at rest, on a spring so it wobbles back.
    private var squash: CGFloat = 1
    private var squashVelocity: CGFloat = 0

    // MARK: Nodes

    private let rig = SKNode()
    private let stretch = SKNode()
    private let shadow = SKSpriteNode(texture: Textures.shadow)
    private var body = SKSpriteNode()
    private var legs: [SKSpriteNode] = []
    private var arms: [SKSpriteNode] = []
    private var eyes: [Eyes: SKSpriteNode] = [:]
    private var rest: [SKSpriteNode: CGPoint] = [:]
    private let topHeight: CGFloat
    private let halfWidth: CGFloat

    // MARK: - Setup

    public init(pixelsPerPoint: CGFloat, x: CGFloat, floorY: CGFloat, bounds: CGRect, seed: UInt64) throws {
        let sheet = try ArtSheet.load(named: "clawd", pixelsPerUnit: Self.unit * pixelsPerPoint)
        self.x = x
        self.floorY = floorY
        range = Self.walkRange(in: bounds)
        random = SeededRandom(seed: seed)
        let ground = sheet.joint("ground")
        topHeight = (ground.y - sheet.joint("top").y) * Self.unit
        halfWidth = sheet.viewBox.width * Self.unit / 2

        super.init()

        shadow.zPosition = -1
        addChild(shadow)
        addChild(rig)
        rig.addChild(stretch)

        func add(_ name: String) -> SKSpriteNode {
            let sprite = Textures.sprite(for: sheet.part(name), pivot: ground, unit: Self.unit)
            // Pixel art: keep texels crisp instead of smearing them.
            sprite.texture?.filteringMode = .nearest
            sprite.zPosition = CGFloat(sheet.partOrder.firstIndex(of: name) ?? 0)
            rest[sprite] = sprite.position
            stretch.addChild(sprite)
            return sprite
        }
        legs = ["leg1", "leg2", "leg3", "leg4"].map(add)
        arms = ["armL", "armR"].map(add)
        body = add("body")
        eyes = [.open: add("eyesOpen"), .blink: add("eyesBlink"), .hurt: add("eyesHurt"), .wide: add("eyesWide")]
        show(.open)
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

    /// Where the whip should land: the middle of Clawd's back.
    public var whipTarget: CGPoint {
        CGPoint(x: x, y: floorY + hop + topHeight - 4)
    }

    /// A point just above Clawd, for effects that pop up over its head.
    public var overhead: CGPoint {
        CGPoint(x: x, y: floorY + hop + topHeight)
    }

    public func isHit(at point: CGPoint) -> Bool {
        abs(point.x - x) <= halfWidth && point.y >= floorY && point.y <= floorY + hop + topHeight
    }

    // MARK: - Commands

    /// The whip has landed. Clawd yelps into the air, then runs from wherever it came from.
    public func whip(from sourceX: CGFloat) {
        var direction: CGFloat = sourceX <= x ? 1 : -1
        // Cornered against a screen edge, the only way out is back past the cowboy.
        if direction > 0, x >= range.upperBound - 4 { direction = -1 }
        if direction < 0, x <= range.lowerBound + 4 { direction = 1 }
        activity = .airborne(velocity: Self.jumpSpeed, direction: direction)
        gaze = direction
        squash = 0.7
        squashVelocity = 0
    }

    // MARK: - Frame update

    /// Advances Clawd by `dt` seconds. `watchX` is where the cowboy is, to glance at.
    public func update(dt: CGFloat, watchX: CGFloat) {
        switch activity {
        case .walking(let destination):
            let direction: CGFloat = destination >= x ? 1 : -1
            gaze = direction
            travel(direction * Self.walkSpeed * dt)
            if (destination - x) * direction <= 0 {
                activity = .pausing(remaining: CGFloat.random(in: 0.7...2.6, using: &random))
            }

        case .pausing(var remaining):
            remaining -= dt
            // Standing still, keep a nervous eye on the cowboy.
            gaze = watchX >= x ? 1 : -1
            if remaining <= 0 {
                activity = .walking(to: pickDestination())
            } else {
                activity = .pausing(remaining: remaining)
            }

        case .airborne(var velocity, let direction):
            hop += velocity * dt
            velocity -= Self.fallGravity * dt
            travel(direction * Self.sprintSpeed * 0.45 * dt)
            if hop <= 0 {
                hop = 0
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
            gaze = direction
            // Run flat out, then ease back down to a walk.
            let effort = Ease.smooth(remaining / 0.5)
            travel(direction * lerp(Self.walkSpeed, Self.sprintSpeed, effort) * dt)

            sweatIn -= dt
            if sweatIn <= 0, effort > 0.5 {
                sweatIn = CGFloat.random(in: 0.09...0.16, using: &random)
                onSweat?(CGPoint(x: x - direction * 20, y: floorY + topHeight * 0.9), direction)
            }
            if remaining <= 0 {
                activity = .walking(to: pickDestination())
            } else {
                activity = .sprinting(remaining: remaining, direction: direction)
            }
        }

        updateSquash(dt)
        updateEyes(dt)
        syncSprites()
    }

    private func travel(_ distance: CGFloat) {
        let before = x
        x = clamp(x + distance, range.lowerBound, range.upperBound)
        walkPhase += abs(x - before) / Self.stride * 2 * .pi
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
        // In the air Clawd stretches tall; on the ground a springy wobble back to square.
        let target: CGFloat = hop > 0 ? 1.12 : 1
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
            show(.hurt)
        case .sprinting:
            show(.wide)
        case .walking, .pausing:
            show(startledLeft > 0 ? .wide : (blinkLeft > 0 ? .blink : .open))
        }
    }

    private func show(_ shape: Eyes) {
        for (candidate, sprite) in eyes { sprite.isHidden = candidate != shape }
    }

    // MARK: - Drawing

    /// Snaps an offset to the half-pixel grid of the art.
    private func snapped(_ value: CGFloat) -> CGFloat {
        let step = Self.unit / 2
        return (value / step).rounded() * step
    }

    private func syncSprites() {
        rig.position = CGPoint(x: x, y: floorY + hop)
        stretch.yScale = squash
        stretch.xScale = 1 / sqrt(squash)

        let grounded = hop == 0
        // Legs step in diagonal pairs: 1 and 4 together, then 2 and 3.
        let offsets: [CGFloat] = [0, .pi, .pi, 0]
        for (index, leg) in legs.enumerated() {
            let phase = walkPhase + offsets[index]
            let home = rest[leg] ?? .zero
            if grounded {
                leg.position = CGPoint(
                    x: home.x + snapped(cos(phase) * gaze * Self.unit * 0.5),
                    y: home.y + snapped(max(0, sin(phase)) * Self.unit)
                )
            } else {
                // Mid-air the legs dangle, splayed.
                let splay: CGFloat = index < 2 ? -1 : 1
                leg.position = CGPoint(x: home.x + splay * Self.unit * 0.5, y: home.y - Self.unit * 0.5)
            }
        }

        let bob = grounded ? snapped(abs(sin(walkPhase)) * Self.unit * 0.5) : 0
        body.position = (rest[body] ?? .zero) + CGPoint(x: 0, y: bob)

        for (index, arm) in arms.enumerated() {
            let side: CGFloat = index == 0 ? 1 : -1
            let home = rest[arm] ?? .zero
            // Arms pump as it walks, and fly up when it is in the air.
            let swing = grounded ? snapped(sin(walkPhase) * side * Self.unit * 0.5) : Self.unit * 1.5
            arm.position = CGPoint(x: home.x, y: home.y + bob + swing)
        }

        for sprite in eyes.values {
            let home = rest[sprite] ?? .zero
            sprite.position = CGPoint(x: home.x + gaze * Self.unit * 0.5, y: home.y + bob)
        }

        let presence = 1 / (1 + hop / 90)
        shadow.position = CGPoint(x: x, y: floorY + 1)
        shadow.size = CGSize(width: 96 * presence, height: 13 * presence)
        shadow.alpha = presence
    }
}
