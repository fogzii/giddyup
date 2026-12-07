import AVFoundation
import Foundation
import Testing
@testable import GiddyupKit

@Suite struct SoundSynthTests {
    /// Index of the loudest sample.
    private func loudest(_ wave: Waveform) -> Int {
        wave.samples.indices.max { abs(wave.samples[$0]) < abs(wave.samples[$1]) } ?? 0
    }

    /// Rough pitch over a stretch of a waveform, from how often it crosses zero going up.
    private func pitch(of wave: Waveform, from start: Double, to end: Double) -> Double {
        let range = Int(start * wave.sampleRate)..<min(Int(end * wave.sampleRate), wave.samples.count)
        var crossings = 0
        for index in range.dropFirst() where wave.samples[index - 1] <= 0 && wave.samples[index] > 0 {
            crossings += 1
        }
        return Double(crossings) / (end - start)
    }

    @Test func everySoundIsAudibleAndNeverClips() {
        var sounds = [SoundSynth.whoosh(), SoundSynth.crack(), SoundSynth.thud()]
        sounds += AgentKind.allCases.map { SoundSynth.yelp(for: $0) }
        for sound in sounds {
            #expect(sound.duration > 0.1)
            #expect(sound.duration < 0.6)
            #expect(sound.peak > 0.3)
            #expect(sound.peak <= 1)
            #expect(sound.samples.allSatisfy { $0.isFinite })
        }
    }

    @Test func crackHitsInstantly() {
        // A whip crack is all attack: its loudest moment is in the first few milliseconds.
        let crack = SoundSynth.crack()
        #expect(Double(loudest(crack)) / crack.sampleRate < 0.01)
        // And it is over quickly: the last tenth of a second is a faint tail.
        let tail = crack.samples.suffix(Int(0.1 * crack.sampleRate))
        #expect(tail.reduce(0) { max($0, abs($1)) } < 0.1)
    }

    @Test func whooshBuildsUpToTheMomentOfImpact() {
        let whoosh = SoundSynth.whoosh()
        let peakTime = Double(loudest(whoosh)) / whoosh.sampleRate
        #expect(abs(peakTime - Double(CrackTiming.impact)) < 0.08)
        // It starts from silence.
        let opening = whoosh.samples.prefix(Int(0.05 * whoosh.sampleRate))
        #expect(opening.reduce(0) { max($0, abs($1)) } < 0.05)
    }

    @Test func claudeYelpShootsUpThenFalls() {
        let yelp = SoundSynth.yelp(for: .claude)
        let start = pitch(of: yelp, from: 0, to: 0.02)
        let top = pitch(of: yelp, from: 0.045, to: 0.075)
        let end = pitch(of: yelp, from: 0.2, to: 0.25)
        #expect(top > start * 1.3)
        #expect(end < top * 0.7)
    }

    @Test func eachAgentHasItsOwnVoice() {
        let yelps = AgentKind.allCases.map { SoundSynth.yelp(for: $0).samples }
        for first in yelps.indices {
            for second in yelps.indices where second > first {
                #expect(yelps[first] != yelps[second])
            }
        }
        // The robot is the deep one, the sparkle the high one.
        let grok = pitch(of: SoundSynth.yelp(for: .grok), from: 0.05, to: 0.15)
        let gemini = pitch(of: SoundSynth.yelp(for: .gemini), from: 0.05, to: 0.15)
        #expect(grok < 500)
        #expect(gemini > 1000)
    }

    @Test func yelpsAreCrushedToFourBits() {
        // 8-bit character: only a handful of distinct levels survive.
        let levels = Set(SoundSynth.yelp(for: .claude).samples)
        #expect(levels.count <= 16)
    }

    @Test func soundsAreDeterministic() {
        #expect(SoundSynth.crack().samples == SoundSynth.crack().samples)
        #expect(SoundSynth.whoosh().samples == SoundSynth.whoosh().samples)
    }

    @Test func wavDataIsARealAudioFile() throws {
        let crack = SoundSynth.crack()
        let player = try AVAudioPlayer(data: crack.wavData())
        #expect(abs(player.duration - crack.duration) < 0.01)
        #expect(player.numberOfChannels == 1)
        #expect(player.format.sampleRate == SoundSynth.sampleRate)
    }
}

@MainActor
@Suite struct SoundPlayerTests {
    @Test func customYelpAcceptsAudioAndRejectsEverythingElse() throws {
        let player = try SoundPlayer()
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("giddyup-tests-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }

        let audio = folder.appendingPathComponent("moo.wav")
        try SoundSynth.thud().wavData().write(to: audio)
        try player.setCustomYelp(audio, for: .claude)
        #expect(player.hasCustomYelp(for: .claude))
        #expect(!player.hasCustomYelp(for: .grok))

        let notAudio = folder.appendingPathComponent("notes.wav")
        try Data("this is not a sound".utf8).write(to: notAudio)
        #expect(throws: (any Error).self) {
            try player.setCustomYelp(notAudio, for: .grok)
        }
        #expect(!player.hasCustomYelp(for: .grok))

        try player.setCustomYelp(nil, for: .claude)
        #expect(!player.hasCustomYelp(for: .claude))
    }

    @Test func yelpsStackInsteadOfCuttingEachOtherOff() throws {
        // Silent, so the test makes no noise, but the players still run.
        let player = try SoundPlayer(masterVolume: 0)
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("giddyup-tests-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }

        // A two-second sound: long enough that whip cracks arrive while it is playing.
        let long = Waveform(samples: [Float](repeating: 0.1, count: Int(2 * SoundSynth.sampleRate)), sampleRate: SoundSynth.sampleRate)
        let file = folder.appendingPathComponent("long.wav")
        try long.wavData().write(to: file)
        try player.setCustomYelp(file, for: .claude)

        for expected in 1...5 {
            player.handle(.yelp(.claude))
            #expect(player.yelpsPlaying(for: .claude) == expected)
        }
        // Other agents' yelps are separate voices and are unaffected.
        #expect(player.yelpsPlaying(for: .grok) == 0)
        player.handle(.yelp(.grok))
        player.handle(.yelp(.grok))
        #expect(player.yelpsPlaying(for: .grok) == 2)
        #expect(player.yelpsPlaying(for: .claude) == 5)
    }
}
