import Testing
@testable import GiddyupKit

@Suite struct RepeatedWordDetectorTests {
    /// The detector as the app sets it up.
    private func makeDetector() -> RepeatedWordDetector {
        RepeatedWordDetector(word: "faster", nearMisses: ["fast"])
    }

    /// Plays one utterance through the detector the way a recogniser reports it: a
    /// series of running guesses, then the settled transcript. Returns when it fired,
    /// as indices into the guesses (the settled transcript is index `partials.count`).
    private func play(_ partials: [String], settled: String?, into detector: inout RepeatedWordDetector) -> [Int] {
        var firedAt: [Int] = []
        for (index, guess) in partials.enumerated() {
            firedAt += Array(repeating: index, count: detector.hear(partial: guess))
        }
        if let settled {
            firedAt += Array(repeating: partials.count, count: detector.hear(settled: settled))
        }
        return firedAt
    }

    // MARK: Recordings of the real recogniser (on-device, en-AU)

    @Test func clearlySpokenPhraseFiresAtOnceAndOnlyOnce() {
        var detector = makeDetector()
        let fired = play(
            ["Faster", "Faster faster", "Faster faster", "Faster faster fast", "Faster faster faster"],
            settled: "Faster faster faster", into: &detector
        )
        // On the running guess that first contains it, without waiting for the settled one.
        #expect(fired == [4])
    }

    @Test func hurriedPhraseHeardAsFastFiresOnceItSettles() {
        // A person saying "faster, faster, faster" quickly. The word for word phrase
        // never appears; only the settled transcript, read generously, has it.
        var detector = makeDetector()
        let first = play(
            ["Faster", "Faster fast", "Fast fast", "Fast fast faster", "Fast fast faster fast", "Fast fast faster fast faster"],
            settled: "Fast fast faster fast faster", into: &detector
        )
        #expect(first == [6])

        let second = play(
            ["Fast", "Faster", "Faster fast", "Faster fast", "Faster fast fast", "Faster fast fast faster"],
            settled: "Faster fast faster", into: &detector
        )
        #expect(second == [6])
    }

    @Test func aWordWrittenTwiceInTheSettledTranscriptDoesNotFireAgain() {
        // Said once, clearly, and fired on at once. The settled transcript then spelt
        // each "faster" as "fast faster": six fast-ish words for three spoken ones.
        var detector = makeDetector()
        let fired = play(
            ["Faster", "Faster faster", "Faster faster faster"],
            settled: "Fast faster fast faster fast faster", into: &detector
        )
        #expect(fired == [2])
    }

    @Test func aGenerousReadingRescuesOnePhraseAtMost() {
        // Never clear enough to fire while spoken, and the settled transcript is all
        // near-misses with one word doubled. That is one phrase, not two.
        var detector = makeDetector()
        let fired = play(["Fast", "Fast fast"], settled: "Fast fast fast fast fast fast", into: &detector)
        #expect(fired == [2])
    }

    @Test func twoFastersNeverFireDespiteStrayWordsInTheGuesses() {
        // Said: "faster, faster". The running guesses briefly held four fast-ish words.
        var detector = makeDetector()
        let fired = play(
            ["Fast", "Faster", "Faster faster fast", "Fast faster fast", "Fast faster fast faster"],
            settled: "Faster faster", into: &detector
        )
        #expect(fired.isEmpty)
    }

    @Test func sixInOneBreathFireTwice() {
        var detector = makeDetector()
        let fired = play(
            [
                "Fast fast fast fast fast", "Faster fast fast fast fast", "Fast fast fast fast fast fast",
                "Faster faster faster faster faster fast",
            ],
            settled: "Faster faster faster faster faster faster", into: &detector
        )
        #expect(fired == [3, 4])
    }

    @Test func oneUtteranceStraightAfterAnotherIsCountedFromScratch() {
        // The regression that made it go deaf: each new utterance must not inherit the
        // word count of the one before.
        var detector = makeDetector()
        _ = play(["Faster", "Faster fast", "Faster fast fast faster"], settled: "Faster fast faster", into: &detector)
        let next = play(
            ["Faster", "Faster faster fast", "Faster faster fast", "Faster faster faster"],
            settled: "Faster faster faster", into: &detector
        )
        #expect(next == [3])
    }

    @Test func aNewUtteranceIsNoticedEvenWithoutASettledTranscript() {
        // If the recogniser moves on without settling, the guess simply starts over.
        var detector = makeDetector()
        #expect(play(["Faster", "Faster faster", "Faster faster faster"], settled: nil, into: &detector) == [2])
        #expect(play(["Faster", "Faster faster", "Faster faster faster"], settled: nil, into: &detector) == [2])
    }

    // MARK: The rule itself

    @Test func aRevisedGuessDoesNotFireTwice() {
        var detector = makeDetector()
        let fired = play(
            ["Faster faster faster", "Faster faster fast", "Faster faster faster", "Faster faster faster"],
            settled: "Faster faster faster", into: &detector
        )
        #expect(fired == [0])
    }

    @Test func nearMissesOnlyCountOnceSettled() {
        var detector = makeDetector()
        #expect(detector.hear(partial: "fast fast fast") == 0)
        #expect(detector.hear(settled: "fast fast fast") == 1)
    }

    @Test func otherSpeechIsIgnored() {
        var detector = makeDetector()
        let fired = play(
            ["Howdy", "Howdy partner", "Howdy partner the weather is mighty fine"],
            settled: "Howdy partner the weather is mighty fine today", into: &detector
        )
        #expect(fired.isEmpty)
    }

    @Test func punctuationAndCaseAreIgnored() {
        var detector = makeDetector()
        #expect(detector.hear(partial: "Come on, FASTER! Faster... I said faster.") == 1)
    }

    @Test func similarWordsDoNotCount() {
        var detector = makeDetector()
        #expect(detector.hear(settled: "fastest master faster's breakfast") == 0)
    }

    @Test func sayingsScatteredThroughALongSentenceAreNotThePhrase() {
        var detector = makeDetector()
        let rambling = "the new chip is faster and I think the disk is a lot faster and honestly it even boots faster"
        #expect(detector.hear(partial: rambling) == 0)
        #expect(detector.hear(settled: rambling) == 0)
    }

    @Test func customWordAndCount() {
        var detector = RepeatedWordDetector(word: "Yeehaw", repetitions: 2)
        #expect(detector.hear(partial: "yeehaw") == 0)
        #expect(detector.hear(partial: "yeehaw yeehaw") == 1)
    }

    @Test func phraseCounting() {
        func phrases(_ text: String) -> Int {
            RepeatedWordDetector.phrases(
                in: RepeatedWordDetector.words(in: text), accepting: ["x"], repetitions: 3, maxSpan: 4
            )
        }
        #expect(phrases("x x") == 0)
        #expect(phrases("x x x") == 1)
        #expect(phrases("x x x x x") == 1)
        #expect(phrases("x x x x x x") == 2)
        #expect(phrases("x a x a x") == 1)       // first to last is exactly four words
        #expect(phrases("x a a x a x") == 0)     // five: too spread out
        #expect(phrases("x a a a a x x x") == 1) // the stray first one is skipped
    }
}
