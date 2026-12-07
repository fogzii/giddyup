import Foundation

/// Listens to a growing transcript for one word said several times in quick succession:
/// "faster, faster, faster!".
///
/// A speech recogniser reports its best guess at everything said so far, over and over,
/// revising earlier words as it hears more. So this does not react to a transcript as
/// such; it tracks how many times the word appears, notices when that number goes up
/// (and takes it back when the recogniser changes its mind), and fires once enough
/// sayings have piled up inside the time window.
public struct RepeatedWordDetector: Sendable {
    public let word: String
    /// How many times the word must be said to count as the phrase.
    public let repetitions: Int
    /// How long, in seconds, those repetitions may be spread over.
    public let window: TimeInterval

    /// Occurrences already accounted for in the transcript currently being fed in.
    private var counted = 0
    /// When each not-yet-used saying of the word was heard.
    private var pending: [TimeInterval] = []

    public init(word: String = "faster", repetitions: Int = 3, window: TimeInterval = 4) {
        self.word = word.lowercased()
        self.repetitions = max(1, repetitions)
        self.window = window
    }

    /// Feeds in the recogniser's latest transcript of the current utterance.
    ///
    /// - Parameters:
    ///   - transcript: Everything recognised so far in this recognition session.
    ///   - time: When this update arrived, in seconds on any steadily increasing clock.
    /// - Returns: How many times the phrase was completed by this update (usually 0 or 1).
    public mutating func ingest(_ transcript: String, at time: TimeInterval) -> Int {
        let occurrences = Self.words(in: transcript).filter { $0 == word }.count

        if occurrences > counted {
            pending.append(contentsOf: repeatElement(time, count: occurrences - counted))
        } else if occurrences < counted {
            // The recogniser has revised some of them away; forget the most recent ones.
            pending.removeLast(min(counted - occurrences, pending.count))
        }
        counted = occurrences

        pending.removeAll { time - $0 > window }
        var completed = 0
        while pending.count >= repetitions {
            pending.removeFirst(repetitions)
            completed += 1
        }
        return completed
    }

    /// Call when the recogniser starts a fresh transcript. Sayings heard just before the
    /// restart still count towards the next phrase.
    public mutating func transcriptDidRestart() {
        counted = 0
    }

    /// Splits text into lowercase words, ignoring punctuation.
    static func words(in text: String) -> [String] {
        text.lowercased()
            .split(whereSeparator: { !$0.isLetter && $0 != "'" })
            .map(String.init)
    }
}
