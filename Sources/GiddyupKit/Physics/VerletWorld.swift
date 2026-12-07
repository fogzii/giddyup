import CoreGraphics

/// A small position-based (Verlet) physics world: particles joined by rigid sticks,
/// optional joint angle limits, and a box to collide with.
///
/// It drives both the cowboy's ragdoll and his whip. Position-based dynamics are a good
/// fit here: they never blow up when a particle is yanked around by the mouse, and the
/// whole thing is a pure value type, so it steps deterministically in tests.
public struct VerletWorld: Sendable {
    public struct Particle: Sendable {
        public var position: CGPoint
        public var previous: CGPoint
        /// Collision radius against the bounds.
        public var radius: CGFloat
        /// 1 / mass. Heavier particles are moved less by the sticks attached to them.
        public var inverseMass: CGFloat
        /// Fraction of sliding speed lost per step while touching the floor (0...1).
        public var friction: CGFloat
        /// Fraction of velocity kept per step (air drag).
        public var drag: CGFloat
        /// Pinned particles are moved only by their owner; physics treats them as immovable.
        public var pinned: Bool
        /// Whether a hard landing of this particle counts towards `hardestImpact`.
        public var reportsImpact: Bool

        public init(
            at position: CGPoint, radius: CGFloat, mass: CGFloat = 1, friction: CGFloat = 0.3,
            drag: CGFloat = 0.999, pinned: Bool = false, reportsImpact: Bool = false
        ) {
            self.position = position
            self.previous = position
            self.radius = radius
            self.inverseMass = 1 / mass
            self.friction = friction
            self.drag = drag
            self.pinned = pinned
            self.reportsImpact = reportsImpact
        }
    }

    /// Ties two particles together. A rigid stick keeps them exactly `length` apart; a
    /// slack one behaves like a link of rope, which stops them getting any further apart
    /// but is free to fold up.
    public struct Stick: Sendable {
        public let a: Int
        public let b: Int
        public var length: CGFloat
        public var isSlack: Bool

        public init(_ a: Int, _ b: Int, length: CGFloat, isSlack: Bool = false) {
            self.a = a
            self.b = b
            self.length = length
            self.isSlack = isSlack
        }
    }

    /// Limits how far a chain of three particles may bend at its middle one.
    ///
    /// The bend is the angle of `joint -> child` measured counterclockwise from
    /// `parent -> joint`, so 0 is a straight line.
    public struct AngleLimit: Sendable {
        public let parent: Int
        public let joint: Int
        public let child: Int
        public var range: ClosedRange<CGFloat>

        public init(parent: Int, joint: Int, child: Int, range: ClosedRange<CGFloat>) {
            self.parent = parent
            self.joint = joint
            self.child = child
            self.range = range
        }
    }

    public var particles: [Particle] = []
    public var sticks: [Stick] = []
    public var angleLimits: [AngleLimit] = []

    /// Points per second squared. Heavier than life on purpose: cartoon bodies drop fast.
    public var gravity = CGPoint(x: 0, y: -2300)
    /// The box particles are kept inside. Its bottom edge is the floor.
    public var bounds: CGRect
    /// Fraction of impact speed returned as bounce.
    public var restitution: CGFloat = 0.28
    public var iterations = 12

    /// Speed (points per second) of the hardest floor hit by an impact-reporting particle
    /// during the most recent `advance`. Zero when nothing landed.
    public private(set) var hardestImpact: CGFloat = 0
    /// Where that hardest hit happened.
    public private(set) var hardestImpactPoint: CGPoint = .zero

    public static let fixedStep: CGFloat = 1.0 / 120.0
    /// Furthest a particle may travel in one step (4200 points per second).
    private static let maxStepDistance: CGFloat = 35
    private var accumulator: CGFloat = 0

    public init(bounds: CGRect) {
        self.bounds = bounds
    }

    /// Advances the simulation by `dt` seconds in fixed sub-steps.
    public mutating func advance(by dt: CGFloat) {
        hardestImpact = 0
        // Never try to catch up more than a few frames; after a stall just carry on.
        accumulator += min(dt, 0.05)
        while accumulator >= Self.fixedStep {
            step()
            accumulator -= Self.fixedStep
        }
    }

    /// Velocity of a particle in points per second.
    public func velocity(of index: Int) -> CGPoint {
        (particles[index].position - particles[index].previous) / Self.fixedStep
    }

    public mutating func setVelocity(_ velocity: CGPoint, of index: Int) {
        particles[index].previous = particles[index].position - velocity * Self.fixedStep
    }

    // MARK: - Stepping

    private mutating func step() {
        let dt = Self.fixedStep
        let acceleration = gravity * (dt * dt)

        for i in particles.indices where !particles[i].pinned {
            var velocity = (particles[i].position - particles[i].previous) * particles[i].drag
            // A hard speed limit keeps one bad frame from turning into an explosion.
            let speed = velocity.length
            if speed > Self.maxStepDistance { velocity = velocity * (Self.maxStepDistance / speed) }
            particles[i].previous = particles[i].position
            particles[i].position += velocity + acceleration
        }

        for _ in 0..<iterations {
            for stick in sticks { solve(stick) }
            for limit in angleLimits { solve(limit) }
            for i in particles.indices where !particles[i].pinned {
                particles[i].position = clampedToBounds(particles[i].position, radius: particles[i].radius)
            }
        }

        for i in particles.indices where !particles[i].pinned {
            resolveContact(i, dt: dt)
        }
    }

    private mutating func solve(_ stick: Stick) {
        let wa = particles[stick.a].pinned ? 0 : particles[stick.a].inverseMass
        let wb = particles[stick.b].pinned ? 0 : particles[stick.b].inverseMass
        let total = wa + wb
        guard total > 0 else { return }

        let delta = particles[stick.b].position - particles[stick.a].position
        let distance = delta.length
        guard distance > 1e-6 else { return }
        if stick.isSlack, distance <= stick.length { return }
        let correction = delta * ((distance - stick.length) / distance)
        particles[stick.a].position += correction * (wa / total)
        particles[stick.b].position -= correction * (wb / total)
    }

    /// Pushes an over-bent joint back into its range.
    ///
    /// All three particles move, each along the gradient of the bend angle and in
    /// proportion to how light it is. Because the angle does not change when the three
    /// are moved or rotated together, those corrections cancel out: the joint stop is a
    /// purely internal force, and cannot push the body along or spin it up. (Moving the
    /// child alone would, and a ragdoll lying against a wall would pump itself full of
    /// energy and take off.)
    private mutating func solve(_ limit: AngleLimit) {
        let parent = particles[limit.parent].position
        let joint = particles[limit.joint].position
        let child = particles[limit.child].position
        let upper = joint - parent
        let lower = child - joint
        let upperLength2 = upper.dot(upper)
        let lowerLength2 = lower.dot(lower)
        guard upperLength2 > 1e-9, lowerLength2 > 1e-9 else { return }

        let bend = wrapAngle(lower.angle - upper.angle)
        let excess = bend - clamp(bend, limit.range.lowerBound, limit.range.upperBound)
        guard excess != 0 else { return }

        let parentGradient = upper.perpendicular / upperLength2
        let childGradient = lower.perpendicular / lowerLength2
        let jointGradient = -(parentGradient + childGradient)

        let parentWeight = particles[limit.parent].pinned ? 0 : particles[limit.parent].inverseMass
        let jointWeight = particles[limit.joint].pinned ? 0 : particles[limit.joint].inverseMass
        let childWeight = particles[limit.child].pinned ? 0 : particles[limit.child].inverseMass
        let denominator = parentWeight * parentGradient.dot(parentGradient)
            + jointWeight * jointGradient.dot(jointGradient)
            + childWeight * childGradient.dot(childGradient)
        guard denominator > 1e-12 else { return }

        // Slightly soft, so a limb eases into its stop instead of pinging off it.
        let scale = -excess / denominator * 0.5
        particles[limit.parent].position += parentGradient * (scale * parentWeight)
        particles[limit.joint].position += jointGradient * (scale * jointWeight)
        particles[limit.child].position += childGradient * (scale * childWeight)
    }

    private func clampedToBounds(_ point: CGPoint, radius: CGFloat) -> CGPoint {
        CGPoint(
            x: clamp(point.x, bounds.minX + radius, max(bounds.minX + radius, bounds.maxX - radius)),
            y: clamp(point.y, bounds.minY + radius, max(bounds.minY + radius, bounds.maxY - radius))
        )
    }

    /// Applies bounce and friction to a particle resting against the bounds.
    private mutating func resolveContact(_ i: Int, dt: CGFloat) {
        var particle = particles[i]
        let velocity = particle.position - particle.previous
        let epsilon: CGFloat = 0.01

        let onFloor = particle.position.y <= bounds.minY + particle.radius + epsilon
        let onCeiling = particle.position.y >= bounds.maxY - particle.radius - epsilon
        if onFloor, velocity.y < 0 {
            if particle.reportsImpact {
                let speed = -velocity.y / dt
                if speed > hardestImpact {
                    hardestImpact = speed
                    hardestImpactPoint = CGPoint(x: particle.position.x, y: bounds.minY)
                }
            }
            particle.previous.y = particle.position.y + velocity.y * restitution
        } else if onCeiling, velocity.y > 0 {
            particle.previous.y = particle.position.y + velocity.y * restitution
        }
        if onFloor {
            particle.previous.x = particle.position.x - velocity.x * (1 - particle.friction)
        }

        let onLeftWall = particle.position.x <= bounds.minX + particle.radius + epsilon
        let onRightWall = particle.position.x >= bounds.maxX - particle.radius - epsilon
        if (onLeftWall && velocity.x < 0) || (onRightWall && velocity.x > 0) {
            particle.previous.x = particle.position.x + velocity.x * restitution
        }

        particles[i] = particle
    }
}
