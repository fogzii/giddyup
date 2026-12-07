import AVFoundation

/// Plays the stage's sound effects: turns `StageScene.Event`s into noise.
///
/// The whip, the thud and each agent's 8-bit yelp are synthesised at launch. Any
/// agent's yelp can be swapped for a sound file of the user's choosing.
@MainActor
public final class SoundPlayer {
    /// Master switch. When off, stage events are silent (previews still play).
    public var isEnabled = true

    /// Longest a custom yelp is allowed to run. Someone will pick a whole song.
    public static let customYelpLimit: TimeInterval = 5

    private let whoosh: Voice
    private let crack: Voice
    private let thud: Voice
    private let builtInYelps: [AgentKind: Voice]
    private var customYelps: [AgentKind: Voice] = [:]

    public init() throws {
        whoosh = try Voice(data: SoundSynth.whoosh().wavData(), polyphony: 2)
        crack = try Voice(data: SoundSynth.crack().wavData(), polyphony: 3)
        thud = try Voice(data: SoundSynth.thud().wavData(), polyphony: 2)
        var yelps: [AgentKind: Voice] = [:]
        for kind in AgentKind.allCases {
            yelps[kind] = try Voice(data: SoundSynth.yelp(for: kind).wavData(), polyphony: 2)
        }
        builtInYelps = yelps
    }

    /// Reacts to something that happened on stage.
    public func handle(_ event: StageScene.Event) {
        guard isEnabled else { return }
        switch event {
        case .windup:
            whoosh.play(volume: 0.8)
        case .crack:
            crack.play(volume: 1)
        case .yelp(let kind):
            playYelp(for: kind)
        case .thud(let strength):
            thud.play(volume: Float(0.35 + 0.65 * strength))
        }
    }

    /// Plays an agent's yelp, custom if it has one. Also used to preview a choice.
    public func playYelp(for kind: AgentKind) {
        if let custom = customYelps[kind] {
            custom.play(volume: 1, limit: Self.customYelpLimit)
        } else {
            builtInYelps[kind]?.play(volume: 0.9)
        }
    }

    /// Replaces an agent's yelp with the sound file at `url`, or restores the built-in
    /// one when `url` is nil. Throws if the file is not audio this Mac can play.
    public func setCustomYelp(_ url: URL?, for kind: AgentKind) throws {
        guard let url else {
            customYelps[kind] = nil
            return
        }
        customYelps[kind] = try Voice(contentsOf: url)
    }

    public func hasCustomYelp(for kind: AgentKind) -> Bool {
        customYelps[kind] != nil
    }
}

/// One sound that may overlap itself: a few players over the same audio, used in turn.
@MainActor
private final class Voice {
    private let players: [AVAudioPlayer]
    private var next = 0
    private var cutoff: DispatchWorkItem?

    init(data: Data, polyphony: Int) throws {
        players = try (0..<polyphony).map { _ in
            let player = try AVAudioPlayer(data: data)
            player.prepareToPlay()
            return player
        }
    }

    /// A single player over a file on disk. Long files restart rather than overlap.
    init(contentsOf url: URL) throws {
        let player = try AVAudioPlayer(contentsOf: url)
        player.prepareToPlay()
        players = [player]
    }

    /// Plays the sound from the start. With a `limit`, it is faded out and stopped if it
    /// is still going after that long.
    func play(volume: Float, limit: TimeInterval? = nil) {
        let player = players[next]
        next = (next + 1) % players.count
        cutoff?.cancel()
        player.stop()
        player.currentTime = 0
        player.volume = volume
        player.play()

        guard let limit, player.duration > limit else { return }
        let fade = 0.3
        let work = DispatchWorkItem { [weak player] in
            MainActor.assumeIsolated {
                player?.setVolume(0, fadeDuration: fade)
                DispatchQueue.main.asyncAfter(deadline: .now() + fade) { [weak player] in
                    MainActor.assumeIsolated { player?.stop() }
                }
            }
        }
        cutoff = work
        DispatchQueue.main.asyncAfter(deadline: .now() + limit - fade, execute: work)
    }
}
