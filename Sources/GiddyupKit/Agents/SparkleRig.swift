import SpriteKit

/// The Gemini star: tiptoes about on its bottom point, rocking from side to side, and
/// somersaults when it is sent flying.
@MainActor
final class SparkleRig: AgentRig {
    private static let unit: CGFloat = 0.92

    let node = SKNode()
    let topHeight: CGFloat
    let halfWidth: CGFloat
    // Light as air: a long stride and a high, floaty jump.
    let traits = AgentTraits(walkSpeed: 34, sprintSpeed: 175, stride: 42, jumpSpeed: 520, gravity: 1500)

    private let parts: RigParts
    /// Bounces the star off the floor.
    private let lift = SKNode()
    /// Turns the star about its centre.
    private let spin = SKNode()
    private let eyes: EyeSet
    /// Somersault angle built up in the air.
    private var roll: CGFloat = 0

    init(pixelsPerPoint: CGFloat) throws {
        parts = try RigParts(kind: .gemini, unit: Self.unit, pixelsPerPoint: pixelsPerPoint)
        topHeight = parts.point("top").y
        halfWidth = parts.point("edge").x

        node.addChild(lift)
        spin.position = parts.point("center")
        lift.addChild(spin)
        _ = parts.add("star", to: spin, pivot: "center")
        eyes = EyeSet(parts: parts, parent: spin, pivot: "center")
    }

    func apply(_ look: AgentLook) {
        var bounce: CGFloat = 0
        var tilt: CGFloat = 0

        if look.isAirborne {
            // Head over heels in the direction of travel.
            roll -= look.gaze * look.dt * 2 * .pi * 2.4
        } else {
            // Back on the ground, finish whichever turn it was in.
            let upright = (roll / (2 * .pi)).rounded() * 2 * .pi
            roll += (upright - roll) * (1 - exp(-look.dt * 16))
            if look.isMoving {
                bounce = abs(sin(look.walkPhase)) * lerp(7, 11, look.effort)
                tilt = sin(look.walkPhase) * degrees(9) - look.gaze * look.effort * degrees(12)
            } else {
                bounce = (sin(look.time * 2.3) + 1) * 1.6
                tilt = sin(look.time * 1.5) * degrees(3)
            }
        }
        lift.position = CGPoint(x: 0, y: bounce)
        spin.zRotation = roll + tilt

        eyes.show(look.eyes)
        for sprite in eyes.all {
            let home = parts.home(of: sprite)
            sprite.position = CGPoint(x: home.x + look.gaze * 1.6, y: home.y)
        }
    }
}
