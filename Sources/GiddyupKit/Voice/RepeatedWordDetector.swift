import Foundation

/// Listens to a speech recogniser's output for one word said several times close
/// together: "faster, faster, faster!". Keep going and it keeps counting: said nine
/// times, that is the phrase three times over.
///
/// A recogniser describes each utterance twice. While you are still speaking it sends
/// a running guess, many times a second, that it keeps revising: words appear, change
/// and vanish again. Then, a moment after you stop, it sends one settled version. This
/// listens to both. It fires on the running guess, so the reaction comes while you are
/// still talking, and then reads the settled version in case that found more.
///
/// Counting how often the word was said takes some care, because a recogniser does not
/// hear a hurried "faster" cleanly. It writes each one in one of three ways:
///
/// - "faster": heard right.
/// - "fast": the ending was swallowed. A near-miss, and it counts.
/// - "fast faster": it wrote down the start of the word as it heard it, and then the
///   whole word as well. That is the word said once, not twice, so a near-miss that
///   the word begins with is left out when the word itself comes straight after.
///
/// While you are still speaking, a near-miss at the very end of the guess is usually
/// the word you are halfway through. It is not counted until the recogniser has heard
/// what follows.
public struct RepeatedWordDetector: Sendable {
    public let word: String
    /// What the recogniser tends to write when it half-hears the word.
    public let nearMisses: Set<String>
    /// How many times the word must be said to make the phrase.
    public let repetitions: Int
    /// The furthest apart, in words, the first and last saying of a phrase may be.
    /// "Faster! Faster! I said faster!" is one phrase; three mentions scattered through
    /// a long sentence are not.
    public let maxSpan: Int

    /// Phrases already fired for the utterance in progress.
    private var fired = 0
    /// Length in words of the last running guess, to notice when a new one begins.
    private var lastWordCount = 0

    public init(word: String = "faster", nearMisses: Set<String> = [], repetitions: Int = 3, maxSpan: Int = 8) {
        self.word = word.lowercased()
        self.nearMisses = Set(nearMisses.map { $0.lowercased() })
        self.repetitions = max(1, repetitions)
        self.maxSpan = maxSpan
    }

    /// Feeds in the recogniser's running guess at the utterance in progress.
    /// - Returns: How many times the phrase was newly completed (usually 0 or 1).
    public mutating func hear(partial transcript: String) -> Int {
        let spoken = spokenWords(in: transcript, stillSpeaking: true)
        // A guess that has suddenly lost most of its words is not a revision: the
        // recogniser has moved on to a new utterance without saying so.
        if lastWordCount >= 2, spoken.count * 2 <= lastWordCount {
            fired = 0
        }
        lastWordCount = spoken.count
        return newPhrases(in: spoken)
    }

    /// Feeds in the recogniser's settled transcript of an utterance, which ends it.
    /// - Returns: How many more times the phrase is found to have been said, beyond
    ///   those already reported while it was being spoken.
    public mutating func hear(settled transcript: String) -> Int {
        let new = newPhrases(in: spokenWords(in: transcript, stillSpeaking: false))
        utteranceEnded()
        return new
    }

    /// Call when an utterance is over without a settled transcript (the recogniser
    /// stopped), so the next thing heard starts from a clean slate.
    public mutating func utteranceEnded() {
        fired = 0
        lastWordCount = 0
    }

    private mutating func newPhrases(in spoken: [Bool]) -> Int {
        let phrases = Self.phrases(in: spoken, repetitions: repetitions, maxSpan: maxSpan)
        let new = max(0, phrases - fired)
        fired += new
        return new
    }

    /// The words that were spoken, as far as the transcript lets us tell: one entry for
    /// each, true where it was the word being listened for.
    ///
    /// - Parameter stillSpeaking: Whether this is a running guess, whose last word may
    ///   only be half heard.
    func spokenWords(in transcript: String, stillSpeaking: Bool) -> [Bool] {
        let written = Self.words(in: transcript)
        var spoken: [Bool] = []
        for (index, current) in written.enumerated() {
            guard current != word else {
                spoken.append(true)
                continue
            }
            guard nearMisses.contains(current) else {
                spoken.append(false)
                continue
            }
            let next = index + 1 < written.count ? written[index + 1] : nil
            // The start of the word, written down ahead of the word itself.
            if next == word, word.hasPrefix(current) { continue }
            // Possibly the start of a word still being said. Wait and see.
            if next == nil, stillSpeaking { continue }
            spoken.append(true)
        }
        return spoken
    }

    /// How many separate times the phrase occurs: runs of `repetitions` sayings of the
    /// word, each run no more than `maxSpan` words from first to last.
    static func phrases(in spoken: [Bool], repetitions: Int, maxSpan: Int) -> Int {
        let positions = spoken.indices.filter { spoken[$0] }
        var count = 0
        var start = 0
        while start + repetitions <= positions.count {
            if positions[start + repetitions - 1] - positions[start] <= maxSpan {
                count += 1
                start += repetitions
            } else {
                start += 1
            }
        }
        return count
    }

    /// Splits text into lowercase words, ignoring punctuation.
    static func words(in text: String) -> [String] {
        text.lowercased()
            .split(whereSeparator: { !$0.isLetter && $0 != "'" })
            .map(String.init)
    }
}
