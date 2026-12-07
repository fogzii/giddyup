import SpriteKit

/// The body of an agent: its sprites, and how they move for a given `AgentLook`.
///
/// `AgentNode` owns the behaviour every agent shares (wandering, getting whipped,
/// bolting). A rig only answers "what does that look like for this particular
/// creature?", so adding an agent means drawing a sheet and writing one small rig.
@MainActor
protocol AgentRig: AnyObject {
    /// Root of the rig's sprites. Its origin is on the floor under the agent's middle.
    var node: SKNode { get }
    /// Height of the agent's back above the floor: where the whip lands.
    var topHeight: CGFloat { get }
    /// Half the agent's width, for hit-testing and its shadow.
    var halfWidth: CGFloat { get }
    var traits: AgentTraits { get }
    /// Poses the sprites for this frame.
    func apply(_ look: AgentLook)
}

@MainActor
enum AgentRigs {
    static func make(_ kind: AgentKind, pixelsPerPoint: CGFloat) throws -> AgentRig {
        switch kind {
        case .claude: try ClawdRig(pixelsPerPoint: pixelsPerPoint)
        case .grok: try GrokRig(pixelsPerPoint: pixelsPerPoint)
        case .openai: try DotsRig(pixelsPerPoint: pixelsPerPoint)
        case .gemini: try SparkleRig(pixelsPerPoint: pixelsPerPoint)
        }
    }
}

/// Loads an agent's character sheet and hands out its parts as sprites laid out around
/// the sheet's `ground` marker, remembering where each one rests.
@MainActor
final class RigParts {
    let sheet: ArtSheet
    /// Points per sheet unit.
    let unit: CGFloat
    private let ground: CGPoint
    private let filtering: SKTextureFilteringMode
    private var rest: [SKSpriteNode: CGPoint] = [:]

    init(kind: AgentKind, unit: CGFloat, pixelsPerPoint: CGFloat, filtering: SKTextureFilteringMode = .linear) throws {
        sheet = try ArtSheet.load(named: kind.sheetName, pixelsPerUnit: unit * pixelsPerPoint)
        self.unit = unit
        self.filtering = filtering
        ground = sheet.joint("ground")
    }

    /// A sprite for the named part, added to `parent`. `pivot` names the marker the
    /// sprite's position is measured from; by default that is the ground marker.
    func add(_ name: String, to parent: SKNode, pivot: String? = nil) -> SKSpriteNode {
        let origin = pivot.map { sheet.joint($0) } ?? ground
        let sprite = Textures.sprite(for: sheet.part(name), pivot: origin, unit: unit)
        sprite.texture?.filteringMode = filtering
        sprite.zPosition = CGFloat(sheet.partOrder.firstIndex(of: name) ?? 0)
        rest[sprite] = sprite.position
        parent.addChild(sprite)
        return sprite
    }

    /// Where a sprite sits when the agent is at rest.
    func home(of sprite: SKSpriteNode) -> CGPoint {
        rest[sprite] ?? .zero
    }

    /// Position of a marker relative to the ground marker: y up, in points.
    func point(_ marker: String) -> CGPoint {
        let joint = sheet.joint(marker)
        return CGPoint(x: (joint.x - ground.x) * unit, y: (ground.y - joint.y) * unit)
    }

    var width: CGFloat { sheet.viewBox.width * unit }
}

/// The four eye shapes every agent sheet provides, one visible at a time.
@MainActor
struct EyeSet {
    private let sprites: [AgentEyes: SKSpriteNode]

    init(parts: RigParts, parent: SKNode, pivot: String? = nil) {
        sprites = [
            .open: parts.add("eyesOpen", to: parent, pivot: pivot),
            .blink: parts.add("eyesBlink", to: parent, pivot: pivot),
            .hurt: parts.add("eyesHurt", to: parent, pivot: pivot),
            .wide: parts.add("eyesWide", to: parent, pivot: pivot),
        ]
    }

    var all: [SKSpriteNode] { Array(sprites.values) }

    func show(_ shape: AgentEyes) {
        for (candidate, sprite) in sprites { sprite.isHidden = candidate != shape }
    }
}
