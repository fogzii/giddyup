import SpriteKit

/// The cowboy: a cut-out puppet that stands and cracks his whip under animation, and
/// goes limp under physics when he is picked up.
///
/// Both modes produce the same thing, a world position for every skeleton point, and
/// the sprites are laid along those points. That keeps the hand-off between animation
/// and ragdoll seamless in either direction.
@MainActor
public final class CowboyNode: SKNode {
    // MARK: Tunables

    /// Points per art sheet unit. The cowboy stands about 168 points tall.
    static let unit: CGFloat = 0.72
    static let lashLength: CGFloat = 200
    static let lashParticles = 28
    /// How far past him the target must be before he bothers to turn around.
    private static let turnDeadZone: CGFloat = 26
    private static let getUpDuration: CGFloat = 0.62
    /// Closest he will stand to a screen edge: just enough to keep his hat brim on screen.
    private static let edgeMargin: CGFloat = 62
    /// How long he keeps yelling after a crack.
    private static let yellDuration: CGFloat = 1.5
    /// The most cracks he will owe at once. Asking again beyond this is ignored.
    static let maxQueuedCracks = 12

    // MARK: Events

    /// Called once per crack, the instant the whip lands, with the point it hit.
    public var onStrike: ((CGPoint) -> Void)?
    /// Called just before he starts a crack, before he has turned to face his target.
    public var onWindup: (() -> Void)?
    /// Called when the ragdoll slams into the floor, with the impact point and speed.
    public var onLanding: ((CGPoint, CGFloat) -> Void)?

    // MARK: State

    private enum State {
        case standing
        /// `startPose` and `lashStart` are how he and the lash were when it began.
        case cracking(elapsed: CGFloat, struck: Bool, startPose: CowboyPose, lashStart: [CGPoint])
        case ragdoll(calm: CGFloat, age: CGFloat)
        case gettingUp(elapsed: CGFloat, from: CowboyPose, fromPelvis: CGPoint)
    }

    private enum Mood { case neutral, yell, dizzy }

    private struct Grab {
        let particle: Int
        var target: CGPoint
        var lastTarget: CGPoint
        var velocity: CGPoint = .zero
    }

    public private(set) var facing: Facing = .right
    /// World position of every skeleton point, indexed by `CowboyPoint.rawValue`.
    public private(set) var points: [CGPoint]

    private let skeleton: CowboySkeleton
    private var state: State = .standing
    private var world: VerletWorld
    private var grab: Grab?
    private var rootX: CGFloat
    private var floorY: CGFloat
    private var clock: CGFloat = 0
    private var yellUntil: CGFloat = 0
    private var queuedCracks = 0
    private var lashLength: CGFloat = CowboyNode.lashLength
    /// A finely sampled lash to draw instead of the simulated one, while a crack steers it.
    private var steeredLash: [CGPoint]?

    // MARK: Nodes

    private var boneNodes: [SKNode] = []
    private var flipNodes: [SKNode] = []
    private var faces: [Mood: SKSpriteNode] = [:]
    private let whip = WhipNode()
    private let shadow = SKSpriteNode(texture: Textures.shadow)
    private let mouthRest: CGPoint

    private static let bodyCount = CowboyPoint.allCases.count
    private var lashRange: Range<Int> { Self.bodyCount..<(Self.bodyCount + Self.lashParticles) }

    public var isBeingDragged: Bool { grab != nil }

    /// True while he is on his feet and free to crack the whip.
    public var isStanding: Bool {
        if case .standing = state { return true }
        return false
    }

    // MARK: - Setup

    public init(pixelsPerPoint: CGFloat, x: CGFloat, floorY: CGFloat, bounds: CGRect) throws {
        let sheet = try ArtSheet.load(named: "cowboy", pixelsPerUnit: Self.unit * pixelsPerPoint)
        skeleton = CowboySkeleton(sheet: sheet, scale: Self.unit)
        rootX = x
        self.floorY = floorY
        points = skeleton.standing(.rest, x: x, floorY: floorY, facing: .right)
        world = VerletWorld(bounds: Self.worldBounds(bounds, floorY: floorY))

        let chest = sheet.joint(CowboyPoint.chest.markerName)
        let mouth = sheet.joint("mouth")
        mouthRest = CGPoint(x: (mouth.x - chest.x) * Self.unit, y: (chest.y - mouth.y) * Self.unit)

        super.init()
        buildSprites(from: sheet)
        buildWorld()
        setMood(.neutral)
        syncSprites()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    private func buildSprites(from sheet: ArtSheet) {
        shadow.zPosition = -1
        addChild(shadow)

        let partsByJoint: [CowboyJoint: [String]] = [
            .torso: ["torso"],
            .head: ["head", "faceNeutral", "faceYell", "faceDizzy", "hat"],
            .shoulderF: ["upperArmF"],
            .elbowF: ["forearmF"],
            .wristF: ["whipHandle"],
            .shoulderB: ["upperArmB"],
            .elbowB: ["forearmB"],
            .hipF: ["thighF"],
            .kneeF: ["shinF"],
            .hipB: ["thighB"],
            .kneeB: ["shinB"],
        ]
        let layer = Dictionary(uniqueKeysWithValues: sheet.partOrder.enumerated().map { ($1, CGFloat($0)) })

        for joint in CowboyJoint.allCases {
            let bone = CowboySkeleton.bone(for: joint)
            let boneNode = SKNode()
            let flipNode = SKNode()
            boneNode.addChild(flipNode)
            addChild(boneNode)
            boneNodes.append(boneNode)
            flipNodes.append(flipNode)

            let pivot = sheet.joint(bone.from.markerName)
            for name in partsByJoint[joint] ?? [] {
                let sprite = Textures.sprite(for: sheet.part(name), pivot: pivot, unit: Self.unit)
                sprite.zPosition = layer[name] ?? 0
                flipNode.addChild(sprite)
                switch name {
                case "faceNeutral": faces[.neutral] = sprite
                case "faceYell": faces[.yell] = sprite
                case "faceDizzy": faces[.dizzy] = sprite
                default: break
                }
            }
        }

        whip.zPosition = CGFloat(sheet.partOrder.count) + 1
        addChild(whip)
    }

    private func buildWorld() {
        func body(_ point: CowboyPoint, radius: CGFloat, mass: CGFloat) -> VerletWorld.Particle {
            VerletWorld.Particle(
                at: points[point.rawValue], radius: radius, mass: mass, friction: 0.35,
                drag: 0.9985, pinned: true, reportsImpact: true
            )
        }
        // Order must match CowboyPoint's raw values.
        world.particles = [
            body(.pelvis, radius: 17, mass: 3),
            body(.chest, radius: 17, mass: 3),
            body(.head, radius: 24, mass: 2.4),
            body(.elbowF, radius: 6.5, mass: 0.8),
            body(.handF, radius: 6.5, mass: 0.6),
            body(.handleEnd, radius: 2.5, mass: 0.25),
            body(.elbowB, radius: 6.5, mass: 0.8),
            body(.handB, radius: 6.5, mass: 0.6),
            body(.kneeF, radius: 8, mass: 1.2),
            body(.footF, radius: skeleton.footRadius, mass: 1),
            body(.kneeB, radius: 8, mass: 1.2),
            body(.footB, radius: skeleton.footRadius, mass: 1),
        ]
        world.particles[CowboyPoint.handleEnd.rawValue].reportsImpact = false

        for bone in CowboySkeleton.bones {
            world.sticks.append(.init(bone.from.rawValue, bone.to.rawValue, length: skeleton.restVector(of: bone).length))
        }

        // The lash hangs off the end of the handle: down to the floor, then trailing out
        // along it in front of him. Its links are slack, like rope, so it can fold and pile.
        let link = Self.lashLength / CGFloat(Self.lashParticles)
        let handleEnd = points[CowboyPoint.handleEnd.rawValue]
        let drop = handleEnd.y - (floorY + 2)
        var previous = CowboyPoint.handleEnd.rawValue
        for index in 0..<Self.lashParticles {
            let paidOut = link * CGFloat(index + 1)
            let start = paidOut <= drop
                ? CGPoint(x: handleEnd.x + 2, y: handleEnd.y - paidOut)
                : CGPoint(x: handleEnd.x + 2 + (paidOut - drop) * facing.sign, y: floorY + 2)
            world.particles.append(.init(at: start, radius: 2, mass: 0.07, friction: 0.3, drag: 0.992))
            world.sticks.append(.init(previous, world.particles.count - 1, length: link, isSlack: true))
            previous = world.particles.count - 1
        }
    }

    /// The box the ragdoll lives in: the screen, with the floor as its bottom edge.
    private static func worldBounds(_ bounds: CGRect, floorY: CGFloat) -> CGRect {
        CGRect(x: bounds.minX, y: floorY, width: bounds.width, height: max(bounds.maxY - floorY, 1))
    }

    /// Call when the screen or the floor moves.
    public func layout(bounds: CGRect, floorY: CGFloat) {
        self.floorY = floorY
        world.bounds = Self.worldBounds(bounds, floorY: floorY)
        rootX = clamp(rootX, bounds.minX + Self.edgeMargin, max(bounds.minX + Self.edgeMargin, bounds.maxX - Self.edgeMargin))
    }

    // MARK: - Commands

    /// Asks for a whip crack. Requests stack up: each one gets its own crack, one
    /// straight after another, and any made while he is off his feet wait until he is
    /// back on them.
    public func crack() {
        queuedCracks = min(queuedCracks + 1, Self.maxQueuedCracks)
    }

    /// Drops any cracks that have been asked for but not yet begun.
    public func forgetQueuedCracks() {
        queuedCracks = 0
    }

    /// Whether a point (in parent coordinates) is on the cowboy.
    public func isHit(at point: CGPoint) -> Bool {
        let chest = points[CowboyPoint.chest.rawValue]
        let head = points[CowboyPoint.head.rawValue]
        // The head, with the hat above it.
        if distanceToSegment(point, chest, head + (head - chest) * 1.15) < 36 { return true }
        for bone in CowboySkeleton.bones where bone.joint != .head {
            let reach: CGFloat = bone.joint == .torso ? 22 : 13
            if distanceToSegment(point, points[bone.from.rawValue], points[bone.to.rawValue]) < reach {
                return true
            }
        }
        return false
    }

    /// Picks the cowboy up by whatever part is nearest `point`. He goes limp.
    public func beginDrag(at point: CGPoint) {
        releaseLash()
        steeredLash = nil
        queuedCracks = 0

        for index in 0..<Self.bodyCount {
            world.particles[index].pinned = false
            world.particles[index].previous = world.particles[index].position
        }
        world.angleLimits = jointLimits(for: facing)

        let grabbable = CowboyPoint.allCases.filter { $0 != .handleEnd }
        let nearest = grabbable.min {
            points[$0.rawValue].distance(to: point) < points[$1.rawValue].distance(to: point)
        }!
        world.particles[nearest.rawValue].pinned = true
        grab = Grab(particle: nearest.rawValue, target: point, lastTarget: point)
        state = .ragdoll(calm: 0, age: 0)
        setMood(.dizzy)
    }

    public func drag(to point: CGPoint) {
        grab?.target = point
    }

    /// Lets go. He keeps the speed the pointer had, so he can be thrown.
    public func endDrag() {
        guard let grab else { return }
        world.particles[grab.particle].pinned = false
        let speed = grab.velocity.length
        let capped = speed > 2600 ? grab.velocity * (2600 / speed) : grab.velocity
        world.setVelocity(capped, of: grab.particle)
        self.grab = nil
        state = .ragdoll(calm: 0, age: 0)
    }

    // MARK: - Frame update

    /// Advances the cowboy by `dt` seconds.
    ///
    /// `aim` answers "where is the thing the whip should hit, right now?". It is asked
    /// rather than passed in because the answer can change mid-frame: `onWindup` fires
    /// just before a crack begins, which is the stage's cue to pick a new victim.
    public func update(dt: CGFloat, aim: () -> CGPoint) {
        clock += dt
        steeredLash = nil

        switch state {
        case .standing:
            if queuedCracks > 0 {
                beginCrack(from: idlePose, aim: aim)
            } else {
                turnToFace(aim(), deadZone: Self.turnDeadZone)
                pinBody(to: skeleton.standing(idlePose, x: rootX, floorY: floorY, facing: facing))
            }

        case .cracking(var elapsed, var struck, let startPose, let lashStart):
            elapsed += dt
            let target = aim()
            let pose = CowboyAnimation.crack(at: elapsed, from: startPose, idle: idlePose)
            pinBody(to: skeleton.standing(pose, x: rootX, floorY: floorY, facing: facing))
            if elapsed < CrackTiming.release {
                steerLash(elapsed: elapsed, aim: target, from: lashStart)
            } else {
                releaseLash()
            }
            if !struck, elapsed >= CrackTiming.impact {
                struck = true
                onStrike?(target)
            }
            if elapsed >= CrackTiming.release, queuedCracks > 0 {
                // Another is owed: no time to recover, straight back into the windup.
                beginCrack(from: pose, aim: aim)
            } else if elapsed >= CrackTiming.total {
                state = .standing
            } else {
                state = .cracking(elapsed: elapsed, struck: struck, startPose: startPose, lashStart: lashStart)
            }

        case .ragdoll:
            if var held = grab {
                let instant = (held.target - held.lastTarget) / max(dt, 1e-4)
                held.velocity = lerp(held.velocity, instant, 0.45)
                held.lastTarget = held.target
                world.particles[held.particle].position = held.target
                world.particles[held.particle].previous = held.target
                grab = held
            }

        case .gettingUp(var elapsed, let from, let fromPelvis):
            elapsed += dt
            let progress = clamp(elapsed / Self.getUpDuration, 0, 1)
            let eased = Ease.inOutCubic(progress)
            let target = skeleton.standing(idlePose, x: rootX, floorY: floorY, facing: facing)
            var pelvis = lerp(fromPelvis, target[CowboyPoint.pelvis.rawValue], eased)
            pelvis.y += sin(progress * .pi) * 30
            var rising = skeleton.solve(from.blended(to: idlePose, eased), pelvis: pelvis, facing: facing)
            liftAboveFloor(&rising)
            pinBody(to: rising)
            if progress >= 1 {
                state = .standing
                setMood(.neutral)
            } else {
                state = .gettingUp(elapsed: elapsed, from: from, fromPelvis: fromPelvis)
            }
        }

        // After a long-range crack the lash is reeled back in to its normal length.
        if steeredLash == nil {
            lashLength += (Self.lashLength - lashLength) * (1 - exp(-dt * 4))
            setLashLinkLength(lashLength / CGFloat(Self.lashParticles))
        }

        world.advance(by: dt)

        if case .ragdoll(let calm, let age) = state {
            points = (0..<Self.bodyCount).map { world.particles[$0].position }
            if world.hardestImpact > 520 {
                onLanding?(world.hardestImpactPoint, world.hardestImpact)
            }
            updateRagdoll(calm: calm, age: age, dt: dt)
        }

        if case .standing = state {
            setMood(clock < yellUntil ? .yell : .neutral)
        }
        syncSprites()
    }

    private var idlePose: CowboyPose { CowboyAnimation.idle(at: clock) }

    /// Faces the cowboy towards `aim`, unless it is within `deadZone` of straight ahead
    /// (so someone pacing about right under his nose does not make him flip-flop).
    private func turnToFace(_ aim: CGPoint, deadZone: CGFloat) {
        if aim.x > rootX + deadZone {
            facing = .right
        } else if aim.x < rootX - deadZone {
            facing = .left
        }
    }

    /// Starts on the next crack he owes, from whatever pose he is in.
    private func beginCrack(from pose: CowboyPose, aim: () -> CGPoint) {
        queuedCracks -= 1
        onWindup?()
        // Snap round to face whoever was just picked, however close they are.
        turnToFace(aim(), deadZone: 0)
        pinBody(to: skeleton.standing(pose, x: rootX, floorY: floorY, facing: facing))
        let lashStart = lashRange.map { world.particles[$0].position }
        state = .cracking(elapsed: 0, struck: false, startPose: pose, lashStart: lashStart)
        yellUntil = clock + CrackTiming.impact + Self.yellDuration
        setMood(.yell)
    }

    /// Moves the animated body to `newPoints`, as immovable anchors for the lash.
    private func pinBody(to newPoints: [CGPoint]) {
        points = newPoints
        for index in 0..<Self.bodyCount {
            world.particles[index].pinned = true
            world.particles[index].previous = world.particles[index].position
            world.particles[index].position = newPoints[index]
        }
    }

    private func liftAboveFloor(_ candidate: inout [CGPoint]) {
        var sink: CGFloat = 0
        for index in 0..<Self.bodyCount {
            sink = max(sink, floorY + world.particles[index].radius - candidate[index].y)
        }
        guard sink > 0 else { return }
        for index in candidate.indices { candidate[index].y += sink }
    }

    // MARK: - Lash

    /// While a crack is under way, places the lash on its windup and strike curves.
    private func steerLash(elapsed: CGFloat, aim: CGPoint, from start: [CGPoint]) {
        let base = points[CowboyPoint.handleEnd.rawValue]
        let handle = (base - points[CowboyPoint.handF.rawValue]).normalized()
        // Never aim at the handle itself; keep a sensible minimum reach in front of him.
        var target = CGPoint(x: aim.x, y: max(aim.y, floorY + 3))
        if base.distance(to: target) < 70 {
            target = base + (target - base).normalized(fallback: CGPoint(x: facing.sign, y: 0)) * 70
        }
        let reach = base.distance(to: target)

        let strike = clamp((elapsed - CrackTiming.windup) / CrackTiming.strike, 0, 1)
        let unroll = Ease.inQuad(strike)
        let length = lerp(Self.lashLength, reach, Ease.smooth(strike))
        let loopRadius = lerp(min(30, length * 0.16), 3, unroll)
        // Early in the strike the lash is still streaming back from the windup; it
        // morphs into the unrolling loop as the arm comes through.
        let morph = Ease.smooth(strike / 0.45)
        let settle = Ease.outCubic(clamp(elapsed / 0.2, 0, 1))

        func curve(count: Int) -> [CGPoint] {
            let trailing = WhipCurve.trailing(base: base, tangent: handle, target: target, length: length, count: count)
            guard morph > 0 else { return trailing }
            let unrolling = WhipCurve.unrolling(
                base: base, target: target, length: length, unroll: unroll, loopRadius: loopRadius, count: count
            )
            return zip(trailing, unrolling).map { lerp($0, $1, morph) }
        }

        let coarse = curve(count: Self.lashParticles + 1)
        for (offset, index) in lashRange.enumerated() {
            var position = lerp(start[offset], coarse[offset + 1], settle)
            position.y = max(position.y, floorY + 2)
            world.particles[index].pinned = true
            world.particles[index].position = position
            world.particles[index].previous = position
        }
        lashLength = length
        setLashLinkLength(length / CGFloat(Self.lashParticles))

        if settle >= 1 {
            steeredLash = curve(count: 121).map { CGPoint(x: $0.x, y: max($0.y, floorY + 2)) }
        }
    }

    /// Hands the lash back to the rope simulation.
    private func releaseLash() {
        for index in lashRange where world.particles[index].pinned {
            world.particles[index].pinned = false
            world.particles[index].previous = world.particles[index].position
        }
    }

    private func setLashLinkLength(_ length: CGFloat) {
        let firstLashStick = CowboySkeleton.bones.count
        for index in firstLashStick..<world.sticks.count {
            world.sticks[index].length = length
        }
    }

    // MARK: - Ragdoll

    private func updateRagdoll(calm: CGFloat, age: CGFloat, dt: CGFloat) {
        guard grab == nil else {
            state = .ragdoll(calm: 0, age: 0)
            return
        }
        let fastest = (0..<Self.bodyCount).map { world.velocity(of: $0).length }.max() ?? 0
        let pelvis = points[CowboyPoint.pelvis.rawValue]
        let resting = fastest < 70 && pelvis.y < floorY + 70
        let newCalm = resting ? calm + dt : 0
        let newAge = age + dt

        // Up he gets once he has lain still for a moment, or if he somehow never settles.
        if newCalm > 0.75 || newAge > 7 {
            rootX = clamp(
                pelvis.x, world.bounds.minX + Self.edgeMargin,
                max(world.bounds.minX + Self.edgeMargin, world.bounds.maxX - Self.edgeMargin)
            )
            state = .gettingUp(elapsed: 0, from: skeleton.pose(from: points, facing: facing), fromPelvis: pelvis)
        } else {
            state = .ragdoll(calm: newCalm, age: newAge)
        }
    }

    /// How far each joint may bend, in degrees, for a right-facing cowboy. Each bend is
    /// measured at the middle point of the three, 0 being a straight line.
    private func jointLimits(for facing: Facing) -> [VerletWorld.AngleLimit] {
        typealias P = CowboyPoint
        let limits: [(parent: P, joint: P, child: P, range: ClosedRange<CGFloat>)] = [
            (.pelvis, .chest, .head, -50...40),
            (.chest, .elbowF, .handF, 0...150),
            (.chest, .elbowB, .handB, 0...150),
            (.elbowF, .handF, .handleEnd, 0...95),
            (.chest, .pelvis, .kneeF, -50...125),
            (.chest, .pelvis, .kneeB, -50...125),
            (.pelvis, .kneeF, .footF, -150...6),
            (.pelvis, .kneeB, .footB, -150...6),
        ]
        return limits.map { limit in
            let low = degrees(limit.range.lowerBound)
            let high = degrees(limit.range.upperBound)
            // Facing left, every bend is mirrored.
            let range = facing == .right ? low...high : (-high)...(-low)
            return VerletWorld.AngleLimit(
                parent: limit.parent.rawValue, joint: limit.joint.rawValue, child: limit.child.rawValue, range: range
            )
        }
    }

    // MARK: - Drawing

    private func setMood(_ mood: Mood) {
        for (candidate, sprite) in faces {
            sprite.isHidden = candidate != mood
        }
    }

    private func syncSprites() {
        for bone in CowboySkeleton.bones {
            let from = points[bone.from.rawValue]
            let to = points[bone.to.rawValue]
            // Art is drawn facing right; facing left, each piece is mirrored in place.
            var restDirection = skeleton.restVector(of: bone)
            restDirection.x *= facing.sign
            let node = boneNodes[bone.joint.rawValue]
            node.position = from
            node.zRotation = (to - from).angle - restDirection.angle
            flipNodes[bone.joint.rawValue].xScale = facing.sign
        }

        var lash = [points[CowboyPoint.handleEnd.rawValue]]
        if let steeredLash {
            lash = steeredLash
        } else {
            lash.append(contentsOf: lashRange.map { world.particles[$0].position })
        }
        whip.update(path: lash)

        // The shadow shrinks and fades as he leaves the ground.
        let pelvis = points[CowboyPoint.pelvis.rawValue]
        let height = max(pelvis.y - floorY - 52, 0)
        let presence = 1 / (1 + height / 160)
        shadow.position = CGPoint(x: pelvis.x, y: floorY + 1)
        shadow.size = CGSize(width: 92 * presence, height: 15 * presence)
        shadow.alpha = presence
    }

    /// Where his mouth is, for hanging a speech bubble off.
    public var mouthPosition: CGPoint {
        flipNodes[CowboyJoint.head.rawValue].convert(mouthRest, to: self)
    }

    /// Top of his hat, roughly: the highest point a speech bubble should clear.
    public var headTop: CGPoint {
        let chest = points[CowboyPoint.chest.rawValue]
        let head = points[CowboyPoint.head.rawValue]
        return head + (head - chest).normalized() * 52
    }

    /// The end of the whip handle, where the lash begins.
    public var whipHand: CGPoint { points[CowboyPoint.handleEnd.rawValue] }
}
