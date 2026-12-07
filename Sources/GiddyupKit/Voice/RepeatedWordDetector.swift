import Foundation

/// Listens to a speech recogniser's output for one word said several times close
/// together: "faster, faster, faster!".
///
/// A recogniser describes each utterance twice over. While you are still speaking it
/// sends a running guess, many times a second, that it keeps revising: words appear,
/// change and vanish again. Then, a moment after you stop, it sends one settled
/// version. Neither is enough alone. The running guess is immediate but jumpy, and it
/// sprouts stray near-miss words ("fast") that would cause false alarms if they were
/// counted. The settled version is trustworthy, and often spells a hurried "faster" as
/// "fast", but it arrives a couple of seconds late.
///
/// So this listens to both. It fires straight away when the running guess contains the
/// phrase unmistakably, word for word. If an utterance gets to the end without that
/// happening, the settled version is read more generously, near-misses included, and
/// can still set it off, once. (Only once, because the settled version sometimes
/// writes a single spoken word twice over, as "fast faster", and counting generously
/// would then see two phrases where one was said.)
public struct RepeatedWordDetector: Sendable {
    public let word: String
    /// Words the recogniser tends to write when it half-hears the word. They count in
    /// a settled transcript, but not in a running guess.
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
        let words = Self.words(in: transcript)
        // A guess that has suddenly lost most of its words is not a revision: the
        // recogniser has moved on to a new utterance without saying so.
        if lastWordCount >= 2, words.count * 2 <= lastWordCount {
            fired = 0
        }
        lastWordCount = words.count
        let phrases = Self.phrases(in: words, accepting: [word], repetitions: repetitions, maxSpan: maxSpan)
        let new = max(0, phrases - fired)
        fired += new
        return new
    }

    /// Feeds in the recogniser's settled transcript of an utterance, which ends it.
    /// - Returns: How many more times the phrase is found to have been said.
    public mutating func hear(settled transcript: String) -> Int {
        let words = Self.words(in: transcript)
        var total = Self.phrases(in: words, accepting: [word], repetitions: repetitions, maxSpan: maxSpan)
        // Nothing clear enough to fire on, start to finish: let near-misses count, for
        // one phrase at most.
        if total == 0, fired == 0,
           Self.phrases(in: words, accepting: nearMisses.union([word]), repetitions: repetitions, maxSpan: maxSpan) > 0 {
            total = 1
        }
        let new = max(0, total - fired)
        utteranceEnded()
        return new
    }

    /// Call when an utterance is over without a settled transcript (the recogniser
    /// stopped), so the next thing heard starts from a clean slate.
    public mutating func utteranceEnded() {
        fired = 0
        lastWordCount = 0
    }

    /// How many separate times the phrase occurs: runs of `repetitions` accepted words,
    /// each run no more than `maxSpan` words from first to last.
    static func phrases(in words: [String], accepting accepted: Set<String>, repetitions: Int, maxSpan: Int) -> Int {
        let positions = words.indices.filter { accepted.contains(words[$0]) }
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
