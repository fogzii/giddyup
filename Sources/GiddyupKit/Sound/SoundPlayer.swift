import AVFoundation

/// Plays the stage's sound effects: turns `StageScene.Event`s into noise.
///
/// The whip, the thud and each agent's 8-bit yelp are synthesised at launch. Any
/// agent's yelp can be swapped for a sound file of the user's choosing.
@MainActor
public final class SoundPlayer {
    /// Master switch. When off, stage events are silent (previews still play).
    public var isEnabled = true
    /// Scales the loudness of everything, 0 to 1.
    public var masterVolume: Float = 1

    /// Longest a custom yelp is allowed to run. Someone will pick a whole song.
    public static let customYelpLimit: TimeInterval = 5

    private let whoosh: Voice
    private let crack: Voice
    private let thud: Voice
    private let builtInYelps: [AgentKind: Voice]
    private var customYelps: [AgentKind: Voice] = [:]

    public init(masterVolume: Float = 1) throws {
        self.masterVolume = masterVolume
        whoosh = try Voice(data: SoundSynth.whoosh().wavData())
        crack = try Voice(data: SoundSynth.crack().wavData())
        thud = try Voice(data: SoundSynth.thud().wavData())
        var yelps: [AgentKind: Voice] = [:]
        for kind in AgentKind.allCases {
            yelps[kind] = try Voice(data: SoundSynth.yelp(for: kind).wavData())
        }
        builtInYelps = yelps
    }

    /// Reacts to something that happened on stage.
    public func handle(_ event: StageScene.Event) {
        guard isEnabled else { return }
        switch event {
        case .windup:
            whoosh.play(volume: 0.8 * masterVolume)
            // The crack is under half a second away: have it ready to go off on the beat.
            crack.prepare()
        case .crack:
            crack.play(volume: masterVolume)
        case .yelp(let kind):
            playYelp(for: kind)
        case .thud(let strength):
            thud.play(volume: Float(0.35 + 0.65 * strength) * masterVolume)
        }
    }

    /// Plays an agent's yelp, custom if it has one, on top of any already sounding.
    /// Also used to preview a choice.
    public func playYelp(for kind: AgentKind) {
        if let custom = customYelps[kind] {
            custom.play(volume: masterVolume, limit: Self.customYelpLimit)
        } else {
            builtInYelps[kind]?.play(volume: 0.9 * masterVolume)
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

    /// How many copies of an agent's yelp are sounding right now.
    public func yelpsPlaying(for kind: AgentKind) -> Int {
        (customYelps[kind] ?? builtInYelps[kind])?.playingCount ?? 0
    }
}

/// One sound that stacks on top of itself: every `play` starts a fresh copy while any
/// earlier ones carry on, so a flurry of whip cracks makes a pile-up of yelps rather
/// than one yelp that keeps restarting.
@MainActor
private final class Voice {
    private enum Source {
        case data(Data)
        case file(URL)
    }

    /// Most copies that may sound at once. Past this the copy nearest its end is reused.
    static let maxPolyphony = 12

    private let source: Source
    private var players: [AVAudioPlayer] = []
    private var cutoffs: [ObjectIdentifier: DispatchWorkItem] = [:]
    /// A player made ahead of time by `prepare`, waiting to be the next one played.
    private var primed: AVAudioPlayer?

    // Players are made as they are needed and not primed up front: a primed player
    // holds the audio hardware open, and the output device would never get to idle.
    // Sounds that must land on a beat are primed just before, with `prepare`.

    init(data: Data) throws {
        source = .data(data)
        // Make one now, so that bad audio is found out here rather than on first play.
        players = [try makePlayer()]
    }

    init(contentsOf url: URL) throws {
        source = .file(url)
        players = [try makePlayer()]
    }

    private func makePlayer() throws -> AVAudioPlayer {
        switch source {
        case .data(let data): try AVAudioPlayer(data: data)
        case .file(let url): try AVAudioPlayer(contentsOf: url)
        }
    }

    var playingCount: Int { players.filter(\.isPlaying).count }

    /// A player that is free to start: an idle one, a new one while there is room for
    /// more, or failing that whichever copy has the least left to play.
    private func freePlayer() -> AVAudioPlayer? {
        if let idle = players.first(where: { !$0.isPlaying }) { return idle }
        if players.count < Self.maxPolyphony, let fresh = try? makePlayer() {
            players.append(fresh)
            return fresh
        }
        return players.max { ($0.duration - $0.currentTime) > ($1.duration - $1.currentTime) }
    }

    /// Readies a player so that the next `play` starts without delay.
    func prepare() {
        guard primed == nil, let player = freePlayer() else { return }
        player.prepareToPlay()
        primed = player
    }

    /// Starts a new copy of the sound from the beginning. With a `limit`, that copy is
    /// faded out and stopped if it is still going after that long.
    func play(volume: Float, limit: TimeInterval? = nil) {
        let candidate = primed.flatMap { $0.isPlaying ? nil : $0 } ?? freePlayer()
        primed = nil
        guard let player = candidate else { return }

        let id = ObjectIdentifier(player)
        cutoffs[id]?.cancel()
        cutoffs[id] = nil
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
        cutoffs[id] = work
        DispatchQueue.main.asyncAfter(deadline: .now() + limit - fade, execute: work)
    }
}
