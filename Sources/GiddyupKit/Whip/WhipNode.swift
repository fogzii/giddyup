import SpriteKit

/// Draws the whip's lash as a tapered, outlined line through a list of points.
///
/// The line is built from sprites: a bar per segment with a disc at every joint, once
/// in the outline colour and once, slightly thinner, in leather. That gives clean
/// antialiased edges at any length and lets the lash taper, which a stroked path cannot.
@MainActor
final class WhipNode: SKNode {
    private static let segments = 72
    private static let outline: CGFloat = 1.5
    private static let baseWidth: CGFloat = 5.0
    private static let tipWidth: CGFloat = 1.5
    /// The last stretch of the lash is the pale "cracker".
    private static let crackerStart: CGFloat = 0.94

    private var outlineBars: [SKSpriteNode] = []
    private var outlineDiscs: [SKSpriteNode] = []
    private var fillBars: [SKSpriteNode] = []
    private var fillDiscs: [SKSpriteNode] = []

    override init() {
        super.init()
        let outlineColor = SKColor(hex: 0x2A1810)
        let leather = SKColor(hex: 0x7A4B27)
        let cracker = SKColor(hex: 0xEADBB8)

        func make(_ texture: SKTexture, color: SKColor, z: CGFloat) -> SKSpriteNode {
            let sprite = SKSpriteNode(texture: texture)
            sprite.color = color
            sprite.colorBlendFactor = 1
            sprite.zPosition = z
            addChild(sprite)
            return sprite
        }

        for index in 0...Self.segments {
            let fraction = CGFloat(index) / CGFloat(Self.segments)
            let color = fraction >= Self.crackerStart ? cracker : leather
            outlineDiscs.append(make(Textures.disc, color: outlineColor, z: 0))
            fillDiscs.append(make(Textures.disc, color: color, z: 1))
            if index < Self.segments {
                outlineBars.append(make(Textures.bar, color: outlineColor, z: 0))
                fillBars.append(make(Textures.bar, color: color, z: 1))
            }
        }
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    /// Lays the lash along `path`, a polyline from the handle to the tip in this node's
    /// parent coordinates. Any number of points works; sparse paths are smoothed first.
    func update(path: [CGPoint]) {
        guard path.count >= 2 else { return }
        let points = Self.resample(Self.smoothed(path), count: Self.segments + 1)

        for index in 0...Self.segments {
            let fraction = CGFloat(index) / CGFloat(Self.segments)
            let width = Self.width(at: fraction)
            place(disc: fillDiscs[index], at: points[index], diameter: width)
            place(disc: outlineDiscs[index], at: points[index], diameter: width + 2 * Self.outline)

            guard index < Self.segments else { continue }
            let nextWidth = Self.width(at: CGFloat(index + 1) / CGFloat(Self.segments))
            let barWidth = (width + nextWidth) / 2
            place(bar: fillBars[index], from: points[index], to: points[index + 1], width: barWidth)
            place(bar: outlineBars[index], from: points[index], to: points[index + 1], width: barWidth + 2 * Self.outline)
        }
    }

    private func place(disc: SKSpriteNode, at point: CGPoint, diameter: CGFloat) {
        disc.position = point
        let side = diameter * Textures.marginScale
        disc.size = CGSize(width: side, height: side)
    }

    private func place(bar: SKSpriteNode, from a: CGPoint, to b: CGPoint, width: CGFloat) {
        let delta = b - a
        bar.position = lerp(a, b, 0.5)
        bar.zRotation = delta.angle
        bar.size = CGSize(width: delta.length, height: width * Textures.marginScale)
    }

    private static func width(at fraction: CGFloat) -> CGFloat {
        lerp(baseWidth, tipWidth, pow(fraction, 0.75))
    }

    // MARK: - Path conditioning

    /// Rounds off a sparse polyline with a Catmull-Rom spline. Dense paths pass through.
    static func smoothed(_ path: [CGPoint]) -> [CGPoint] {
        guard path.count >= 3, path.count < 64 else { return path }
        let subdivisions = 4
        var result: [CGPoint] = []
        result.reserveCapacity((path.count - 1) * subdivisions + 1)
        for i in 0..<(path.count - 1) {
            let p0 = path[max(i - 1, 0)]
            let p1 = path[i]
            let p2 = path[i + 1]
            let p3 = path[min(i + 2, path.count - 1)]
            for step in 0..<subdivisions {
                let t = CGFloat(step) / CGFloat(subdivisions)
                let t2 = t * t
                let t3 = t2 * t
                let a = p1 * 2
                let b = (p2 - p0) * t
                let c = (p0 * 2 - p1 * 5 + p2 * 4 - p3) * t2
                let d = (p1 * 3 - p0 - p2 * 3 + p3) * t3
                result.append((a + b + c + d) * 0.5)
            }
        }
        result.append(path[path.count - 1])
        return result
    }

    /// Picks `count` points spaced evenly along a polyline.
    static func resample(_ path: [CGPoint], count: Int) -> [CGPoint] {
        var cumulative: [CGFloat] = [0]
        cumulative.reserveCapacity(path.count)
        for i in 1..<path.count {
            cumulative.append(cumulative[i - 1] + path[i].distance(to: path[i - 1]))
        }
        let total = cumulative[cumulative.count - 1]
        guard total > 1e-6 else { return [CGPoint](repeating: path[0], count: count) }

        var result: [CGPoint] = []
        result.reserveCapacity(count)
        var segment = 0
        for index in 0..<count {
            let distance = total * CGFloat(index) / CGFloat(count - 1)
            while segment < path.count - 2, cumulative[segment + 1] < distance { segment += 1 }
            let span = cumulative[segment + 1] - cumulative[segment]
            let t = span > 1e-9 ? (distance - cumulative[segment]) / span : 0
            result.append(lerp(path[segment], path[segment + 1], clamp(t, 0, 1)))
        }
        return result
    }
}
