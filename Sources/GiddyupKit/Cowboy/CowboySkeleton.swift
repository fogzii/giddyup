import CoreGraphics

/// Which way a character faces. Art is authored facing right.
public enum Facing: Sendable {
    case right, left

    /// +1 facing right, -1 facing left.
    public var sign: CGFloat { self == .right ? 1 : -1 }

    public var flipped: Facing { self == .right ? .left : .right }
}

/// The points of the cowboy's skeleton. Raw values index point arrays.
public enum CowboyPoint: Int, CaseIterable, Sendable {
    case pelvis, chest, head
    case elbowF, handF, handleEnd
    case elbowB, handB
    case kneeF, footF
    case kneeB, footB

    /// Name of the matching joint marker in the art sheet's rig group.
    var markerName: String {
        switch self {
        case .pelvis: "pelvis"
        case .chest: "chest"
        case .head: "headCenter"
        case .elbowF: "elbowF"
        case .handF: "handF"
        case .handleEnd: "handleEnd"
        case .elbowB: "elbowB"
        case .handB: "handB"
        case .kneeF: "kneeF"
        case .footF: "footF"
        case .kneeB: "kneeB"
        case .footB: "footB"
        }
    }
}

/// The rotating joints of the cowboy. Each joint drives exactly one bone.
/// "F" is the near (front) side holding the whip, "B" the far side.
public enum CowboyJoint: Int, CaseIterable, Sendable {
    case torso, head
    case shoulderF, elbowF, wristF
    case shoulderB, elbowB
    case hipF, kneeF
    case hipB, kneeB
}

/// A pose: how far each joint is rotated away from the rest pose drawn in the art.
///
/// Angles are in radians, counterclockwise for a right-facing cowboy, and relative to
/// the parent bone, so swinging a shoulder carries the forearm with it. They are plain
/// numbers rather than wrapped angles on purpose: a windup of +225 degrees must
/// interpolate the long way round, over the top.
public struct CowboyPose: Sendable, Equatable {
    private var angles: [CGFloat]
    /// Whole-body rotation about the pelvis.
    public var tilt: CGFloat = 0
    /// Extra height of the pelvis above where the feet would put it (a hop).
    public var lift: CGFloat = 0

    public static let rest = CowboyPose(angles: [CGFloat](repeating: 0, count: CowboyJoint.allCases.count))

    private init(angles: [CGFloat]) { self.angles = angles }

    /// Builds a pose from joint angles in degrees; unlisted joints stay at rest.
    public init(degrees: [CowboyJoint: CGFloat], lift: CGFloat = 0) {
        self = .rest
        for (joint, value) in degrees { self[joint] = GiddyupKit.degrees(value) }
        self.lift = lift
    }

    public subscript(joint: CowboyJoint) -> CGFloat {
        get { angles[joint.rawValue] }
        set { angles[joint.rawValue] = newValue }
    }

    /// Linear blend towards `other`.
    public func blended(to other: CowboyPose, _ t: CGFloat) -> CowboyPose {
        var result = self
        for i in angles.indices { result.angles[i] = lerp(angles[i], other.angles[i], t) }
        result.tilt = lerp(tilt, other.tilt, t)
        result.lift = lerp(lift, other.lift, t)
        return result
    }

    /// Adds another pose's rotations on top of this one.
    public func adding(_ other: CowboyPose) -> CowboyPose {
        var result = self
        for i in angles.indices { result.angles[i] += other.angles[i] }
        result.tilt += other.tilt
        result.lift += other.lift
        return result
    }
}

/// The cowboy's skeleton: bone lengths and rest directions measured from the art sheet,
/// plus forward kinematics (pose to points) and its inverse (points back to a pose).
public struct CowboySkeleton: Sendable {
    public struct Bone: Sendable {
        public let joint: CowboyJoint
        public let from: CowboyPoint
        public let to: CowboyPoint
        /// The joint this bone hangs off. Nil for bones rooted at the pelvis.
        public let parent: CowboyJoint?
    }

    /// Bones in dependency order (parents first).
    public static let bones: [Bone] = [
        Bone(joint: .torso, from: .pelvis, to: .chest, parent: nil),
        Bone(joint: .head, from: .chest, to: .head, parent: .torso),
        Bone(joint: .shoulderF, from: .chest, to: .elbowF, parent: .torso),
        Bone(joint: .elbowF, from: .elbowF, to: .handF, parent: .shoulderF),
        Bone(joint: .wristF, from: .handF, to: .handleEnd, parent: .elbowF),
        Bone(joint: .shoulderB, from: .chest, to: .elbowB, parent: .torso),
        Bone(joint: .elbowB, from: .elbowB, to: .handB, parent: .shoulderB),
        Bone(joint: .hipF, from: .pelvis, to: .kneeF, parent: nil),
        Bone(joint: .kneeF, from: .kneeF, to: .footF, parent: .hipF),
        Bone(joint: .hipB, from: .pelvis, to: .kneeB, parent: nil),
        Bone(joint: .kneeB, from: .kneeB, to: .footB, parent: .hipB),
    ]

    public static func bone(for joint: CowboyJoint) -> Bone {
        bones.first { $0.joint == joint }!
    }

    /// Points per art sheet unit.
    public let scale: CGFloat
    /// Rest position of every point relative to the pelvis: y up, in points, facing right.
    public let rest: [CGPoint]
    /// Distance from an ankle point down to the sole of the boot.
    public let footRadius: CGFloat

    public init(sheet: ArtSheet, scale: CGFloat) {
        self.scale = scale
        let pelvis = sheet.joint(CowboyPoint.pelvis.markerName)
        rest = CowboyPoint.allCases.map { point in
            let marker = sheet.joint(point.markerName)
            return CGPoint(x: (marker.x - pelvis.x) * scale, y: (pelvis.y - marker.y) * scale)
        }
        footRadius = (sheet.joint("ground").y - sheet.joint(CowboyPoint.footF.markerName).y) * scale
    }

    /// Rest direction and length of a bone, facing right.
    public func restVector(of bone: Bone) -> CGPoint {
        rest[bone.to.rawValue] - rest[bone.from.rawValue]
    }

    public func length(of joint: CowboyJoint) -> CGFloat {
        restVector(of: Self.bone(for: joint)).length
    }

    /// Forward kinematics: world positions of every point for a pose.
    public func solve(_ pose: CowboyPose, pelvis: CGPoint, facing: Facing) -> [CGPoint] {
        var local = [CGPoint](repeating: .zero, count: CowboyPoint.allCases.count)
        var rotation = [CGFloat](repeating: 0, count: CowboyJoint.allCases.count)
        for bone in Self.bones {
            let parentRotation = bone.parent.map { rotation[$0.rawValue] } ?? pose.tilt
            let total = parentRotation + pose[bone.joint]
            rotation[bone.joint.rawValue] = total
            local[bone.to.rawValue] = local[bone.from.rawValue] + restVector(of: bone).rotated(by: total)
        }
        return local.map { CGPoint(x: pelvis.x + $0.x * facing.sign, y: pelvis.y + $0.y + pose.lift) }
    }

    /// Forward kinematics for a cowboy standing on the floor: the pelvis is placed
    /// above `x` at whatever height puts his lowest boot on the ground.
    public func standing(_ pose: CowboyPose, x: CGFloat, floorY: CGFloat, facing: Facing) -> [CGPoint] {
        var grounded = pose
        grounded.lift = 0
        let points = solve(grounded, pelvis: .zero, facing: facing)
        let lowestSole = min(points[CowboyPoint.footF.rawValue].y, points[CowboyPoint.footB.rawValue].y) - footRadius
        let offset = CGPoint(x: x, y: floorY - lowestSole + pose.lift)
        return points.map { $0 + offset }
    }

    /// Inverse of `solve`: recovers the pose a set of points is in. Used to pick the
    /// cowboy up from wherever the ragdoll left him. Angles come back wrapped to
    /// (-pi, pi], and `tilt` is folded into the root bones.
    public func pose(from points: [CGPoint], facing: Facing) -> CowboyPose {
        var pose = CowboyPose.rest
        var rotation = [CGFloat](repeating: 0, count: CowboyJoint.allCases.count)
        for bone in Self.bones {
            var direction = points[bone.to.rawValue] - points[bone.from.rawValue]
            direction.x *= facing.sign
            let total = wrapAngle(direction.angle - restVector(of: bone).angle)
            rotation[bone.joint.rawValue] = total
            let parentRotation = bone.parent.map { rotation[$0.rawValue] } ?? 0
            pose[bone.joint] = wrapAngle(total - parentRotation)
        }
        return pose
    }
}
