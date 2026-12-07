import CoreGraphics

/// The shapes a whip is steered through while it cracks.
///
/// A free-swinging rope simulation looks right when the whip dangles, but it cannot be
/// relied on to land its tip on a moving target on cue. So during a crack the whip
/// follows these closed-form curves instead, and is handed back to the simulation the
/// moment it has hit.
public enum WhipCurve {
    /// The whip at the top of the windup: an arc that leaves the handle along `tangent`
    /// and curls over until it hangs down behind the cowboy.
    ///
    /// - Parameters:
    ///   - base: Where the whip leaves the handle.
    ///   - tangent: Direction the handle points.
    ///   - target: What is about to be hit. Only used to tell front from back.
    ///   - count: Number of points returned, base and tip included.
    public static func trailing(
        base: CGPoint, tangent: CGPoint, target: CGPoint, length: CGFloat, count: Int
    ) -> [CGPoint] {
        let (forward, up) = frame(from: base, to: target)
        // Angles are measured in the strike frame: 0 is towards the target, 90 is up.
        var start = atan2(tangent.dot(up), tangent.dot(forward))
        if start < -.pi / 2 { start += 2 * .pi }
        let end = degrees(235)
        let curvature = (end - start) / length

        return (0..<count).map { index in
            let distance = length * CGFloat(index) / CGFloat(count - 1)
            guard abs(curvature) > 1e-6 else {
                return base + (forward * cos(start) + up * sin(start)) * distance
            }
            let angle = start + curvature * distance
            let along = (sin(angle) - sin(start)) / curvature
            let across = -(cos(angle) - cos(start)) / curvature
            return base + forward * along + up * across
        }
    }

    /// The whip mid-strike: laid out straight from `base` towards `target` as far as a
    /// travelling loop, where it doubles back over the top. As `unroll` goes from 0 to 1
    /// the loop runs down the whip and the tip flicks over onto the target.
    ///
    /// - Parameters:
    ///   - length: Current length of the whip. The tip reaches the target when
    ///     `unroll` is 1 and `length` equals the distance to it.
    ///   - loopRadius: Radius of the travelling loop.
    ///   - count: Number of points returned, base and tip included.
    public static func unrolling(
        base: CGPoint, target: CGPoint, length: CGFloat, unroll: CGFloat, loopRadius: CGFloat, count: Int
    ) -> [CGPoint] {
        let (forward, up) = frame(from: base, to: target)
        let fold = length * clamp(unroll, 0, 1)
        let radius = max(loopRadius, 0.5)
        let halfTurn = .pi * radius
        let center = base + forward * fold + up * radius

        return (0..<count).map { index in
            let distance = length * CGFloat(index) / CGFloat(count - 1)
            guard distance > fold else { return base + forward * distance }

            let beyond = distance - fold
            if beyond <= halfTurn {
                let angle = beyond / radius
                return center + forward * (radius * sin(angle)) - up * (radius * cos(angle))
            }
            // Past the loop the whip streams back the way it came, drifting upward.
            let back = beyond - halfTurn
            return center + up * (radius + back * 0.14) - forward * back
        }
    }

    /// Unit vector towards the target, and the perpendicular that points more up than down.
    static func frame(from base: CGPoint, to target: CGPoint) -> (forward: CGPoint, up: CGPoint) {
        let forward = (target - base).normalized()
        var up = forward.perpendicular
        if up.y < 0 { up = -up }
        return (forward, up)
    }
}

/// Timing of one whip crack, in seconds from the moment it is triggered.
public enum CrackTiming {
    /// Arm goes up and back, whip trails behind.
    public static let windup: CGFloat = 0.30
    /// Arm snaps forward, the loop runs down the whip.
    public static let strike: CGFloat = 0.13
    /// The whip stays at full stretch for a beat so the hit reads.
    public static let hold: CGFloat = 0.07
    /// Arm comes back down, whip is reeled in.
    public static let recover: CGFloat = 0.55

    /// When the tip lands and the crack sounds.
    public static var impact: CGFloat { windup + strike }
    /// When the whip is handed back to the rope simulation.
    public static var release: CGFloat { windup + strike + hold }
    public static var total: CGFloat { windup + strike + hold + recover }
}
