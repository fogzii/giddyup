import SpriteKit

/// The OpenAI Dots: four little blobs that go everywhere as a pack. They travel as a
/// wave, whoever is in front hopping first and the rest following one after another.
@MainActor
final class DotsRig: AgentRig {
    private static let unit: CGFloat = 1

    let node: SKNode
    let topHeight: CGFloat
    let halfWidth: CGFloat
    // Bouncy and quick.
    let traits = AgentTraits(walkSpeed: 42, sprintSpeed: 200, stride: 40, jumpSpeed: 460, gravity: 1900)

    /// One of the four: a mount standing on its own spot of floor, and its eye shapes.
    private struct Blob {
        let mount: SKNode
        let home: CGPoint
        /// Every eye shape maps to a sprite; a blob with fewer drawings reuses some.
        let eyes: [AgentEyes: SKSpriteNode]
    }

    /// Left to right.
    private let blobs: [Blob]
    private let shades: SKSpriteNode
    private let shadesHome: CGPoint
    private var shadesTilt: CGFloat = 0

    init(pixelsPerPoint: CGFloat) throws {
        let parts = try RigParts(kind: .openai, unit: Self.unit, pixelsPerPoint: pixelsPerPoint)
        let root = SKNode()

        func blob(_ name: String, eyes eyeParts: [AgentEyes: String]) -> Blob {
            let marker = name.lowercased() + "Ground"
            let mount = SKNode()
            mount.position = parts.point(marker)
            root.addChild(mount)
            _ = parts.add("blob" + name, to: mount, pivot: marker)
            var sprites: [String: SKSpriteNode] = [:]
            for part in Set(eyeParts.values) {
                sprites[part] = parts.add(part, to: mount, pivot: marker)
            }
            return Blob(mount: mount, home: mount.position, eyes: eyeParts.compactMapValues { sprites[$0] })
        }

        let blue = blob("Blue", eyes: [
            .open: "blueEyesOpen", .blink: "blueEyesBlink", .hurt: "blueEyesHurt", .wide: "blueEyesWide",
        ])
        let green = blob("Green", eyes: [
            .open: "greenEyesOpen", .blink: "greenEyesBlink", .hurt: "greenEyesHurt", .wide: "greenEyesWide",
        ])
        // Yellow's eyes are happily shut behind its glasses, so a blink changes nothing.
        let yellow = blob("Yellow", eyes: [
            .open: "yellowEyesOpen", .blink: "yellowEyesOpen", .hurt: "yellowEyesHurt", .wide: "yellowEyesWide",
        ])
        // Pink never takes its shades off.
        let pink = blob("Pink", eyes: [:])
        let shades = parts.add("pinkShades", to: pink.mount, pivot: "pinkGround")

        blobs = [blue, green, yellow, pink]
        self.shades = shades
        shadesHome = shades.position
        topHeight = parts.point("top").y
        halfWidth = parts.width / 2 - 4
        node = root
    }

    func apply(_ look: AgentLook) {
        for (index, blob) in blobs.enumerated() {
            // How many places behind the leader this blob is. Whoever is at the front
            // of the direction of travel leads.
            let lag = look.gaze > 0 ? CGFloat(blobs.count - 1 - index) : CGFloat(index)
            var lift: CGFloat = 0
            var squash: CGFloat = 1
            var sway: CGFloat = 0

            if look.isAirborne {
                // Yanked into the air leader first, the others dragged up after it like a chain.
                lift = -min(look.hop, lag * 9)
            } else if look.isMoving {
                let phase = look.walkPhase - lag * 0.8
                let wave = abs(sin(phase))
                lift = wave * lerp(8, 13, look.effort)
                // Each blob flattens as it lands and rounds out as it leaves the floor.
                squash = lerp(0.84, 1.06, min(wave * 2.2, 1))
                sway = sin(phase) * 0.08 * -look.gaze
            } else {
                // Standing about, they fidget: a lazy ripple down the row.
                let wave = max(0, sin(look.time * 4.6 - lag * 1.1))
                lift = wave * wave * 4
                squash = 1 + sin(look.time * 2.6 + lag) * 0.025
            }

            blob.mount.position = CGPoint(x: blob.home.x, y: blob.home.y + lift)
            blob.mount.yScale = squash
            blob.mount.xScale = 1 / sqrt(squash)
            blob.mount.zRotation = sway

            let shown = blob.eyes[look.eyes]
            for sprite in Set(blob.eyes.values) {
                sprite.isHidden = sprite !== shown
            }
        }

        // A crack of the whip knocks the shades askew.
        let knocked: CGFloat = look.isAirborne ? 0.4 : 0
        shadesTilt += (knocked - shadesTilt) * (1 - exp(-look.dt * 14))
        shades.zRotation = shadesTilt
        shades.position = CGPoint(x: shadesHome.x, y: shadesHome.y + shadesTilt * 9)
    }
}
