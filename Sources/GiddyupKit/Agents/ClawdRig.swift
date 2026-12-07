import SpriteKit

/// Clawd, the Claude Code mascot: a pixel crab that scuttles on four legs.
///
/// Limb motion snaps to the half-pixel grid of the art so it moves like the sprite it
/// is, while its travel across the floor stays smooth.
@MainActor
final class ClawdRig: AgentRig {
    /// Points per art pixel. Clawd's body is 12x8 pixels.
    private static let unit: CGFloat = 6

    let node: SKNode
    let topHeight: CGFloat
    let halfWidth: CGFloat
    let traits = AgentTraits()

    private let parts: RigParts
    private let body: SKSpriteNode
    private let legs: [SKSpriteNode]
    private let arms: [SKSpriteNode]
    private let eyes: EyeSet

    init(pixelsPerPoint: CGFloat) throws {
        // Pixel art: keep texels crisp instead of smearing them.
        let parts = try RigParts(kind: .claude, unit: Self.unit, pixelsPerPoint: pixelsPerPoint, filtering: .nearest)
        let root = SKNode()
        legs = ["leg1", "leg2", "leg3", "leg4"].map { parts.add($0, to: root) }
        arms = ["armL", "armR"].map { parts.add($0, to: root) }
        body = parts.add("body", to: root)
        eyes = EyeSet(parts: parts, parent: root)
        topHeight = parts.point("top").y
        halfWidth = parts.width / 2
        node = root
        self.parts = parts
    }

    /// Snaps an offset to the half-pixel grid of the art.
    private func snapped(_ value: CGFloat) -> CGFloat {
        let step = Self.unit / 2
        return (value / step).rounded() * step
    }

    func apply(_ look: AgentLook) {
        let unit = Self.unit
        let grounded = !look.isAirborne

        // Legs step in diagonal pairs: 1 and 4 together, then 2 and 3.
        let offsets: [CGFloat] = [0, .pi, .pi, 0]
        for (index, leg) in legs.enumerated() {
            let phase = look.walkPhase + offsets[index]
            let home = parts.home(of: leg)
            if grounded {
                leg.position = CGPoint(
                    x: home.x + snapped(cos(phase) * look.gaze * unit * 0.5),
                    y: home.y + snapped(max(0, sin(phase)) * unit)
                )
            } else {
                // Mid-air the legs dangle, splayed.
                let splay: CGFloat = index < 2 ? -1 : 1
                leg.position = CGPoint(x: home.x + splay * unit * 0.5, y: home.y - unit * 0.5)
            }
        }

        let bob = grounded ? snapped(abs(sin(look.walkPhase)) * unit * 0.5) : 0
        body.position = parts.home(of: body) + CGPoint(x: 0, y: bob)

        for (index, arm) in arms.enumerated() {
            let side: CGFloat = index == 0 ? 1 : -1
            let home = parts.home(of: arm)
            // Arms pump as it walks, and fly up when it is in the air.
            let swing = grounded ? snapped(sin(look.walkPhase) * side * unit * 0.5) : unit * 1.5
            arm.position = CGPoint(x: home.x, y: home.y + bob + swing)
        }

        eyes.show(look.eyes)
        for sprite in eyes.all {
            let home = parts.home(of: sprite)
            sprite.position = CGPoint(x: home.x + look.gaze * unit * 0.5, y: home.y + bob)
        }
    }
}
