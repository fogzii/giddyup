import Foundation
import GiddyupKit

/// The user's choices, kept in `UserDefaults`.
@MainActor
final class Settings {
    private enum Key {
        static let soundEnabled = "soundEnabled"
        static let voiceActivationEnabled = "voiceActivationEnabled"
        static let agents = "agents"
        static let customYelps = "customYelps"
    }

    private let defaults: UserDefaults

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        defaults.register(defaults: [
            Key.soundEnabled: true,
            Key.voiceActivationEnabled: false,
        ])
    }

    var soundEnabled: Bool {
        get { defaults.bool(forKey: Key.soundEnabled) }
        set { defaults.set(newValue, forKey: Key.soundEnabled) }
    }

    /// Whether the app listens for "faster, faster, faster". Off until asked for.
    var voiceActivationEnabled: Bool {
        get { defaults.bool(forKey: Key.voiceActivationEnabled) }
        set { defaults.set(newValue, forKey: Key.voiceActivationEnabled) }
    }

    /// Who is on stage, in the order they were added. Never empty: the cowboy needs
    /// someone to whip, so with nothing sensible saved it is just Claude Code.
    var agents: [AgentKind] {
        get {
            let saved = (defaults.stringArray(forKey: Key.agents) ?? []).compactMap(AgentKind.init(rawValue:))
            return saved.isEmpty ? [.claude] : saved
        }
        set { defaults.set(newValue.map(\.rawValue), forKey: Key.agents) }
    }

    /// For agents given a yelp of the user's own: the original name of that sound file.
    var customYelpNames: [AgentKind: String] {
        get {
            let saved = defaults.dictionary(forKey: Key.customYelps) as? [String: String] ?? [:]
            var names: [AgentKind: String] = [:]
            for (key, name) in saved {
                if let kind = AgentKind(rawValue: key) { names[kind] = name }
            }
            return names
        }
        set {
            var saved: [String: String] = [:]
            for (kind, name) in newValue { saved[kind.rawValue] = name }
            defaults.set(saved, forKey: Key.customYelps)
        }
    }
}
