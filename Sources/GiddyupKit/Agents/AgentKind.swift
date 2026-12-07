import CoreGraphics

/// The agents the cowboy can keep in line. Raw values are stable identifiers: they
/// name art sheets and are what gets saved in preferences.
public enum AgentKind: String, CaseIterable, Codable, Sendable {
    case claude
    case grok
    case openai
    case gemini

    /// Name shown in menus.
    public var displayName: String {
        switch self {
        case .claude: "Claude Code"
        case .grok: "Grok Bot"
        case .openai: "OpenAI Dots"
        case .gemini: "Gemini"
        }
    }

    /// Name of the character sheet in `Resources/Art`.
    var sheetName: String {
        switch self {
        case .claude: "clawd"
        case .grok: "grok"
        case .openai: "openai"
        case .gemini: "gemini"
        }
    }
}

/// How an agent carries itself: the numbers behind its walk, its panic and its jump.
struct AgentTraits {
    /// Ambling speed, points per second.
    var walkSpeed: CGFloat = 38
    /// Top speed when fleeing the whip.
    var sprintSpeed: CGFloat = 185
    /// Floor covered by one full cycle of its walk.
    var stride: CGFloat = 26
    /// Upward speed of the yelp-jump when the whip lands.
    var jumpSpeed: CGFloat = 430
    /// How hard it comes back down.
    var gravity: CGFloat = 1900
}

/// The shapes an agent's eyes can take.
enum AgentEyes: CaseIterable {
    case open, blink, hurt, wide
}

/// Everything a rig needs to know to draw one frame of its agent.
struct AgentLook {
    /// Seconds since the agent appeared, for idle motion.
    var time: CGFloat = 0
    var dt: CGFloat = 0
    /// Advances by a full turn for every stride walked.
    var walkPhase: CGFloat = 0
    /// Which way it is looking: -1 left, +1 right.
    var gaze: CGFloat = 1
    /// Height above the floor.
    var hop: CGFloat = 0
    var isMoving = false
    /// 0 at a walk, 1 at a flat-out sprint.
    var effort: CGFloat = 0
    var eyes: AgentEyes = .open

    var isAirborne: Bool { hop > 0 }
}
