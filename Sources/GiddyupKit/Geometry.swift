import CoreGraphics
import Foundation

// Small 2D math toolkit. CGPoint doubles as a vector throughout the kit.

public extension CGPoint {
    static func + (l: CGPoint, r: CGPoint) -> CGPoint { CGPoint(x: l.x + r.x, y: l.y + r.y) }
    static func - (l: CGPoint, r: CGPoint) -> CGPoint { CGPoint(x: l.x - r.x, y: l.y - r.y) }
    static func * (l: CGPoint, r: CGFloat) -> CGPoint { CGPoint(x: l.x * r, y: l.y * r) }
    static func / (l: CGPoint, r: CGFloat) -> CGPoint { CGPoint(x: l.x / r, y: l.y / r) }
    static prefix func - (p: CGPoint) -> CGPoint { CGPoint(x: -p.x, y: -p.y) }
    static func += (l: inout CGPoint, r: CGPoint) { l = l + r }
    static func -= (l: inout CGPoint, r: CGPoint) { l = l - r }

    var length: CGFloat { hypot(x, y) }

    /// Unit vector, or `fallback` when the vector is too short to have a direction.
    func normalized(fallback: CGPoint = CGPoint(x: 1, y: 0)) -> CGPoint {
        let l = length
        return l > 1e-6 ? self / l : fallback
    }

    /// Direction of the vector, counterclockwise from +x, in radians.
    var angle: CGFloat { atan2(y, x) }

    /// Rotated counterclockwise by `radians`.
    func rotated(by radians: CGFloat) -> CGPoint {
        let c = cos(radians), s = sin(radians)
        return CGPoint(x: x * c - y * s, y: x * s + y * c)
    }

    /// The vector rotated a quarter turn counterclockwise.
    var perpendicular: CGPoint { CGPoint(x: -y, y: x) }

    func dot(_ o: CGPoint) -> CGFloat { x * o.x + y * o.y }
    func cross(_ o: CGPoint) -> CGFloat { x * o.y - y * o.x }
    func distance(to o: CGPoint) -> CGFloat { (self - o).length }

    /// Mirrored across the vertical line at `axisX`.
    func mirrored(aroundX axisX: CGFloat) -> CGPoint { CGPoint(x: 2 * axisX - x, y: y) }

    init(angle: CGFloat, length: CGFloat = 1) {
        self.init(x: cos(angle) * length, y: sin(angle) * length)
    }
}

public func lerp(_ a: CGFloat, _ b: CGFloat, _ t: CGFloat) -> CGFloat { a + (b - a) * t }
public func lerp(_ a: CGPoint, _ b: CGPoint, _ t: CGFloat) -> CGPoint { a + (b - a) * t }

public func clamp<T: Comparable>(_ v: T, _ lo: T, _ hi: T) -> T { min(max(v, lo), hi) }

/// Wraps an angle into (-pi, pi].
public func wrapAngle(_ a: CGFloat) -> CGFloat {
    var r = a.truncatingRemainder(dividingBy: 2 * .pi)
    if r > .pi { r -= 2 * .pi }
    if r <= -.pi { r += 2 * .pi }
    return r
}

/// Interpolates between two angles along the shorter arc.
public func lerpAngle(_ a: CGFloat, _ b: CGFloat, _ t: CGFloat) -> CGFloat {
    a + wrapAngle(b - a) * t
}

public func degrees(_ d: CGFloat) -> CGFloat { d * .pi / 180 }

/// Distance from `p` to the segment `a`-`b`.
public func distanceToSegment(_ p: CGPoint, _ a: CGPoint, _ b: CGPoint) -> CGFloat {
    let ab = b - a
    let len2 = ab.dot(ab)
    guard len2 > 1e-9 else { return p.distance(to: a) }
    let t = clamp((p - a).dot(ab) / len2, 0, 1)
    return p.distance(to: a + ab * t)
}

/// Easing curves. All map 0...1 to 0...1 (some overshoot on purpose).
public enum Ease {
    public static func smooth(_ t: CGFloat) -> CGFloat {
        let x = clamp(t, 0, 1)
        return x * x * (3 - 2 * x)
    }
    public static func inQuad(_ t: CGFloat) -> CGFloat { t * t }
    public static func outQuad(_ t: CGFloat) -> CGFloat { 1 - (1 - t) * (1 - t) }
    public static func inCubic(_ t: CGFloat) -> CGFloat { t * t * t }
    public static func outCubic(_ t: CGFloat) -> CGFloat { 1 - pow(1 - t, 3) }
    public static func inOutCubic(_ t: CGFloat) -> CGFloat {
        t < 0.5 ? 4 * t * t * t : 1 - pow(-2 * t + 2, 3) / 2
    }
    /// Overshoots past 1 and settles back, for snappy pop-ins.
    public static func outBack(_ t: CGFloat, overshoot s: CGFloat = 1.70158) -> CGFloat {
        let x = t - 1
        return 1 + (s + 1) * x * x * x + s * x * x
    }
}

/// Deterministic random source (SplitMix64) so storyboards and tests are repeatable.
public struct SeededRandom: RandomNumberGenerator, Sendable {
    private var state: UInt64

    public init(seed: UInt64) { state = seed }

    public mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return z ^ (z >> 31)
    }
}
