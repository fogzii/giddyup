import Foundation

/// A mono sound as raw samples in -1...1.
public struct Waveform: Sendable {
    public var samples: [Float]
    public let sampleRate: Double

    public init(samples: [Float], sampleRate: Double) {
        self.samples = samples
        self.sampleRate = sampleRate
    }

    public var duration: Double { Double(samples.count) / sampleRate }

    public var peak: Float { samples.reduce(0) { max($0, abs($1)) } }

    /// The sound as a 16-bit PCM WAV file.
    public func wavData() -> Data {
        var data = Data()
        func append<T: FixedWidthInteger>(_ value: T) {
            withUnsafeBytes(of: value.littleEndian) { data.append(contentsOf: $0) }
        }
        let byteCount = UInt32(samples.count * 2)
        data.append(contentsOf: Array("RIFF".utf8))
        append(36 + byteCount)
        data.append(contentsOf: Array("WAVEfmt ".utf8))
        append(UInt32(16))                    // size of the format chunk
        append(UInt16(1))                     // PCM
        append(UInt16(1))                     // mono
        append(UInt32(sampleRate))
        append(UInt32(sampleRate) * 2)        // bytes per second
        append(UInt16(2))                     // bytes per frame
        append(UInt16(16))                    // bits per sample
        data.append(contentsOf: Array("data".utf8))
        append(byteCount)
        for sample in samples {
            append(Int16((max(-1, min(1, sample)) * 32767).rounded()))
        }
        return data
    }
}

/// Every built-in sound, made from scratch: no audio files ship with the app.
///
/// The whip is shaped noise, because that is what a whip crack is. The agents' yelps
/// are deliberately 8-bit: pulse waves with fast pitch bends, then crushed down to a
/// low sample rate and a handful of amplitude levels like an old console would.
public enum SoundSynth {
    public static let sampleRate = 44_100.0

    // MARK: - The whip

    /// The lash cutting through the air on its way round: a rising rush of noise that
    /// peaks just as the crack lands (`CrackTiming.impact` after the windup starts).
    public static func whoosh() -> Waveform {
        let peakAt = Double(CrackTiming.impact) - 0.02
        var noise = SeededRandom(seed: 11)
        var filter = BandPass()
        let samples = render(seconds: peakAt + 0.06) { t in
            let rise = pow(max(0, t / peakAt), 2.6)
            let fall = t < peakAt ? 1 : max(0, 1 - (t - peakAt) / 0.06)
            // The pitch of the rush climbs as the tip speeds up.
            let cutoff = 350 + 2600 * pow(min(t / peakAt, 1), 2)
            return filter.process(white(&noise), cutoff: cutoff, resonance: 0.9) * Float(rise * fall)
        }
        return Waveform(samples: normalized(samples, peak: 0.42), sampleRate: sampleRate)
    }

    /// The crack itself: a hard click, a burst of bright noise, a low thump under it and
    /// a short ring-out.
    public static func crack() -> Waveform {
        var noise = SeededRandom(seed: 23)
        var bright = HighPass(cutoff: 1800)
        var air = HighPass(cutoff: 600)
        var phase = 0.0
        let samples = render(seconds: 0.42) { t in
            let source = white(&noise)
            let click = source * Float(exp(-t / 0.0035))
            let snap = bright.process(source) * Float(exp(-t / 0.038)) * 0.75
            let ring = air.process(source) * Float(exp(-t / 0.13)) * 0.16
            // The thump drops from 230 Hz to 70 Hz in a few hundredths of a second.
            phase += 2 * .pi * (70 + 160 * exp(-t / 0.025)) / sampleRate
            let thump = Float(sin(phase) * exp(-t / 0.035)) * 0.6
            return click + snap + ring + thump
        }
        return Waveform(samples: normalized(samples, peak: 0.95), sampleRate: sampleRate)
    }

    /// The cowboy hitting the floor: a low knock.
    public static func thud() -> Waveform {
        var noise = SeededRandom(seed: 37)
        var muffle = LowPass(cutoff: 420)
        var phase = 0.0
        let samples = render(seconds: 0.3) { t in
            phase += 2 * .pi * (48 + 70 * exp(-t / 0.04)) / sampleRate
            let body = Float(sin(phase) * exp(-t / 0.075))
            let knock = muffle.process(white(&noise)) * Float(exp(-t / 0.02)) * 1.4
            return body + knock
        }
        return Waveform(samples: normalized(samples, peak: 0.9), sampleRate: sampleRate)
    }

    // MARK: - Yelps

    /// The 8-bit yelp an agent lets out when the whip lands. Each agent has its own voice.
    public static func yelp(for kind: AgentKind) -> Waveform {
        let samples: [Float]
        switch kind {
        case .claude:
            // "Yip!": a pulse wave that shoots up an octave and tumbles back down, wobbling.
            var voice = Pulse(duty: 0.25)
            samples = render(seconds: 0.27) { t in
                let pitch = t < 0.055
                    ? 620 + 640 * easeOut(t / 0.055)
                    : 1260 - 760 * easeIn((t - 0.055) / 0.215)
                let wobble = t > 0.09 ? 1 + 0.045 * sin(2 * .pi * 27 * t) : 1
                return voice.next(frequency: pitch * wobble) * envelope(t, attack: 0.004, hold: 0.12, release: 0.146)
            }
        case .grok:
            // "Bzzt-ow": a low buzz with a rasp to it, sagging at the end.
            var voice = Pulse(duty: 0.5)
            samples = render(seconds: 0.3) { t in
                let pitch = t < 0.07
                    ? 170 + 190 * easeOut(t / 0.07)
                    : 360 - 230 * easeIn((t - 0.07) / 0.23)
                // A square-wave tremolo at 58 Hz gives it the rasp.
                let rasp: Float = sin(2 * .pi * 58 * t) >= 0 ? 1 : 0.1
                return voice.next(frequency: pitch) * rasp * envelope(t, attack: 0.003, hold: 0.16, release: 0.137)
            }
        case .openai:
            // "Pip-pip-pip-pip!": one blip per blob, each higher than the last.
            var voice = Pulse(duty: 0.5)
            let notes = [880.0, 1047.0, 1319.0, 1568.0]
            samples = render(seconds: 0.29) { t in
                let slot = 0.07
                let index = min(Int(t / slot), notes.count - 1)
                let local = t - Double(index) * slot
                let bend = 1 + 0.06 * easeOut(min(local / 0.03, 1))
                return voice.next(frequency: notes[index] * bend) * envelope(local, attack: 0.002, hold: 0.025, release: 0.035)
            }
        case .gemini:
            // A startled twinkle: a quick arpeggio up a major chord, ringing off at the top.
            var voice = Pulse(duty: 0.125)
            let notes = [1047.0, 1319.0, 1568.0, 2093.0]
            samples = render(seconds: 0.34) { t in
                let slot = 0.048
                let index = min(Int(t / slot), notes.count - 1)
                let local = t - Double(index) * slot
                let last = index == notes.count - 1
                let shimmer = last ? 1 + 0.02 * sin(2 * .pi * 19 * t) : 1
                let level = last
                    ? envelope(local, attack: 0.002, hold: 0.03, release: 0.16)
                    : envelope(local, attack: 0.002, hold: 0.03, release: 0.03)
                return voice.next(frequency: notes[index] * shimmer) * level
            }
        }
        return Waveform(samples: normalized(crushed(samples), peak: 0.6), sampleRate: sampleRate)
    }

    // MARK: - Building blocks

    private static func render(seconds: Double, _ sample: (Double) -> Float) -> [Float] {
        let count = Int(seconds * sampleRate)
        return (0..<count).map { sample(Double($0) / sampleRate) }
    }

    private static func white(_ generator: inout SeededRandom) -> Float {
        Float.random(in: -1...1, using: &generator)
    }

    private static func easeOut(_ t: Double) -> Double { 1 - (1 - min(max(t, 0), 1)) * (1 - min(max(t, 0), 1)) }
    private static func easeIn(_ t: Double) -> Double { min(max(t, 0), 1) * min(max(t, 0), 1) }

    /// Rises over `attack`, stays at 1 for `hold`, then falls to 0 over `release`.
    private static func envelope(_ t: Double, attack: Double, hold: Double, release: Double) -> Float {
        if t < 0 { return 0 }
        if t < attack { return Float(t / attack) }
        if t < attack + hold { return 1 }
        return Float(max(0, 1 - (t - attack - hold) / release))
    }

    private static func normalized(_ samples: [Float], peak: Float) -> [Float] {
        let loudest = samples.reduce(0) { max($0, abs($1)) }
        guard loudest > 0 else { return samples }
        return samples.map { $0 / loudest * peak }
    }

    /// The old-console treatment: hold each sample for four frames (an 11 kHz sample
    /// rate) and snap it to one of sixteen levels (4-bit).
    private static func crushed(_ samples: [Float]) -> [Float] {
        let hold = 4
        let levels: Float = 16
        var held: Float = 0
        return samples.enumerated().map { index, sample in
            if index % hold == 0 {
                let step = min(max(((sample + 1) / 2 * levels).rounded(.down), 0), levels - 1)
                held = (step + 0.5) / levels * 2 - 1
            }
            return held
        }
    }

    /// A pulse (rectangular) wave, the signature voice of 8-bit sound chips.
    private struct Pulse {
        let duty: Double
        private var phase = 0.0

        init(duty: Double) { self.duty = duty }

        mutating func next(frequency: Double) -> Float {
            phase += frequency / SoundSynth.sampleRate
            phase -= phase.rounded(.down)
            return phase < duty ? 1 : -1
        }
    }

    private struct LowPass {
        private let coefficient: Float
        private var state: Float = 0

        init(cutoff: Double) {
            coefficient = Float(1 - exp(-2 * .pi * cutoff / SoundSynth.sampleRate))
        }

        mutating func process(_ input: Float) -> Float {
            state += (input - state) * coefficient
            return state
        }
    }

    private struct HighPass {
        private var low: LowPass

        init(cutoff: Double) { low = LowPass(cutoff: cutoff) }

        mutating func process(_ input: Float) -> Float {
            input - low.process(input)
        }
    }

    /// A state-variable band-pass filter whose centre can be moved while it runs.
    private struct BandPass {
        private var low: Float = 0
        private var band: Float = 0

        mutating func process(_ input: Float, cutoff: Double, resonance: Float) -> Float {
            let f = Float(2 * sin(.pi * min(cutoff, SoundSynth.sampleRate / 6) / SoundSynth.sampleRate))
            low += f * band
            let high = input - low - resonance * band
            band += f * high
            return band
        }
    }
}
