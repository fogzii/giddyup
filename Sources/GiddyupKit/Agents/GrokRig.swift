import SpriteKit

/// Grok Bot: a glossy black ball that gets about by bouncing. Its two white glints are
/// its eyes, and they swing round to whichever side it is heading.
@MainActor
final class GrokRig: AgentRig {
    private static let unit: CGFloat = 0.95

    let node: SKNode
    let topHeight: CGFloat
    let halfWidth: CGFloat
    // A rubber ball: long bounding strides.
    let traits = AgentTraits(walkSpeed: 40, sprintSpeed: 190, stride: 46, jumpSpeed: 430, gravity: 1900)

    /// Lifts and squashes the ball about the point where it touches the floor.
    private let bounce: SKNode
    /// Carries the eyes. Flipped to look left; passing through zero on the way makes
    /// the ball seem to turn on the spot.
    private let face: SKNode
    private let eyes: EyeSet
    private var turn: CGFloat = 1

    init(pixelsPerPoint: CGFloat) throws {
        let parts = try RigParts(kind: .grok, unit: Self.unit, pixelsPerPoint: pixelsPerPoint)
        let root = SKNode()
        let bounce = SKNode()
        let face = SKNode()
        root.addChild(bounce)
        _ = parts.add("ball", to: bounce)
        face.position = parts.point("center")
        bounce.addChild(face)
        eyes = EyeSet(parts: parts, parent: face, pivot: "center")

        topHeight = parts.point("top").y
        halfWidth = parts.point("center").y
        node = root
        self.bounce = bounce
        self.face = face
    }

    func apply(_ look: AgentLook) {
        var lift: CGFloat = 0
        var squash: CGFloat = 1
        if look.isAirborne {
            // Sent flying: `AgentNode` is already carrying it up and stretching it.
        } else if look.isMoving {
            // Two bounces to a stride, flattening against the floor on each landing.
            let wave = abs(sin(look.walkPhase))
            lift = wave * lerp(9, 15, look.effort)
            squash = lerp(0.82, 1.06, min(wave * 2.4, 1))
        } else {
            // At rest it just breathes.
            squash = 1 + sin(look.time * 2.4) * 0.02
        }
        bounce.position = CGPoint(x: 0, y: lift)
        bounce.yScale = squash
        bounce.xScale = 1 / sqrt(squash)

        turn += (look.gaze - turn) * (1 - exp(-look.dt * 12))
        face.xScale = turn
        // Leaning into a sprint tips the eyes forward.
        face.zRotation = -look.gaze * look.effort * 0.28

        eyes.show(look.eyes)
    }
}
