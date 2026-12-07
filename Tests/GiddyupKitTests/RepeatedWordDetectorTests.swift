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

    /// "faster" written `count` times over.
    private func clean(_ count: Int) -> String {
        Array(repeating: "faster", count: count).joined(separator: " ")
    }

    /// "fast faster" written `count` times over: how the recogniser tends to write a
    /// run of "faster"s, each with its beginning written down separately.
    private func doubled(_ count: Int) -> String {
        Array(repeating: "fast faster", count: count).joined(separator: " ")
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

    @Test func nineInARowFireThreeTimesWhileStillBeingSpoken() {
        // Nine "faster"s at a brisk, steady pace, heard cleanly. Each new word shows up
        // first as "fast", then as "faster".
        var partials: [String] = []
        for count in 1...9 {
            if count > 1 { partials.append(clean(count - 1) + " fast") }
            partials.append(clean(count))
        }
        var detector = makeDetector()
        let fired = play(partials, settled: clean(9), into: &detector)
        // On the third, sixth and ninth word, the moment each is heard.
        #expect(fired == [4, 10, 16])
    }

    @Test func nineInARowStillCountAsNineWhenEveryWordIsWrittenTwice() {
        // Nine again, each said separately. This time the recogniser wrote the start of
        // nearly every word as a "fast" of its own, and kept changing its mind about
        // the earlier ones: eighteen fast-ish words in the last guess, for nine spoken.
        var partials = [
            "Fast", "Faster", "Faster faster fast", "Fast faster fast", "Fast faster faster",
            "Fast faster faster fast", "Fast faster faster faster",
            "Fast faster faster faster fast faster fast", "Fast faster fast faster fast faster fast",
            "Fast faster faster faster faster faster fast", "Fast faster faster faster faster",
            "Fast faster faster faster faster faster fast faster fast",
        ]
        for count in 4...8 {
            partials.append(doubled(count) + " fast")
            partials.append(doubled(count + 1))
        }
        var detector = makeDetector()
        let fired = play(
            partials,
            settled: "Faster faster faster faster fast faster fast faster fast faster fast faster fast faster",
            into: &detector
        )
        #expect(fired.count == 3)
        // All three while still speaking; the settled transcript agrees and adds nothing.
        #expect(fired.allSatisfy { $0 < partials.count })
    }

    @Test func hurriedPhraseHeardAsFastStillFiresAsItIsSpoken() {
        // A person saying "faster, faster, faster" quickly. The word for word phrase
        // never appears, but with the doubles taken out three sayings do.
        var detector = makeDetector()
        let first = play(
            ["Faster", "Faster fast", "Fast fast", "Fast fast faster", "Fast fast faster fast", "Fast fast faster fast faster"],
            settled: "Fast fast faster fast faster", into: &detector
        )
        #expect(first == [5])

        let second = play(
            ["Fast", "Faster", "Faster fast", "Faster fast", "Faster fast fast", "Faster fast fast faster"],
            settled: "Faster fast faster", into: &detector
        )
        #expect(second == [5])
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

    @Test func twoFastersNeverFireDespiteStrayWordsInTheGuesses() {
        // Said: "faster, faster". The running guesses briefly held four fast-ish words.
        var detector = makeDetector()
        let fired = play(
            ["Fast", "Faster", "Faster faster fast", "Fast faster fast", "Fast faster fast faster"],
            settled: "Faster faster", into: &detector
        )
        #expect(fired.isEmpty)
    }

    @Test func aPhraseTheRunningGuessesMissedIsCaughtOnceSettled() {
        // Six in one breath. The running guesses only ever got as far as five.
        var detector = makeDetector()
        let fired = play(
            [
                "Fast fast fast fast fast", "Faster fast fast fast fast", "Fast fast fast fast fast fast",
                "Faster faster faster faster faster fast",
            ],
            settled: "Faster faster faster faster faster faster", into: &detector
        )
        #expect(fired == [0, 4])
    }

    @Test func gabbledTooFastToFollowItCountsShortRatherThanOver() {
        // Nine, at about seven a second: faster than anyone can speak, and faster than
        // the recogniser can follow. It made out seven of them.
        var detector = makeDetector()
        let fired = play(
            [
                "Faster", "Faster fast faster fast faster", "Faster fast faster fast faster fast",
                "Fast fast faster fast faster fast faster", "Fast fast faster fast faster fast faster fast",
                "Fast fast faster fast faster fast faster fast faster",
                "Fast fast faster fast faster fast faster fast faster fast",
                "Fast fast faster fast faster fast faster fast faster fast faster",
                "Fast fast faster fast faster fast faster fast faster fast faster fast",
                "Fast fast faster fast faster fast faster fast faster faster faster fast",
                "Fast fast faster fast faster fast faster fast faster faster faster",
            ],
            settled: "Fast fast faster fast faster fast faster fast faster faster faster", into: &detector
        )
        #expect(fired.count == 2)
    }

    @Test func phraseInsideASentenceCounts() {
        // Said: "come on, faster! faster! I said faster!"
        var detector = makeDetector()
        #expect(detector.hear(settled: "Come on faster fast faster faster") == 1)
    }

    @Test func oneUtteranceStraightAfterAnotherIsCountedFromScratch() {
        // The regression that made it go deaf: each new utterance must not inherit the
        // count of the one before.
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

    @Test func aGuessRewrittenWithoutItsDoublesIsNotANewUtterance() {
        // Six written words become three, which must not be mistaken for the guess
        // starting over: it is the same three sayings, written more tidily.
        var detector = makeDetector()
        let fired = play([doubled(3), clean(3)], settled: clean(3), into: &detector)
        #expect(fired == [0])
    }

    @Test func theStartOfAWordWrittenAheadOfItIsNotASecondSaying() {
        let detector = makeDetector()
        #expect(detector.spokenWords(in: "fast faster", stillSpeaking: false) == [true])
        #expect(detector.spokenWords(in: "fast fast faster", stillSpeaking: false) == [true, true])
        #expect(detector.spokenWords(in: "go fast faster now", stillSpeaking: false) == [false, true, false])
    }

    @Test func aNearMissAtTheEndOfARunningGuessWaitsForWhatFollows() {
        var detector = makeDetector()
        #expect(detector.spokenWords(in: "faster fast", stillSpeaking: true) == [true])
        #expect(detector.spokenWords(in: "faster fast", stillSpeaking: false) == [true, true])

        // Two heard and a third begun: not yet. Once the guess moves on, it counts.
        #expect(detector.hear(partial: "fast fast fast") == 0)
        #expect(detector.hear(partial: "fast fast fast go") == 1)
    }

    @Test func nearMissesCountOnceSettled() {
        var detector = makeDetector()
        #expect(detector.hear(partial: "fast fast fast") == 0)
        #expect(detector.hear(settled: "fast fast fast") == 1)
    }

    @Test func onlyANearMissTheWordBeginsWithIsTakenForItsStart() {
        // "Pasta" is a mishearing of the whole word, not the start of it.
        var detector = RepeatedWordDetector(word: "faster", nearMisses: ["pasta"])
        #expect(detector.hear(settled: "pasta faster faster") == 1)
    }

    @Test func otherSpeechIsIgnored() {
        var detector = makeDetector()
        let fired = play(
            ["Howdy", "Howdy partner", "Howdy partner the weather is mighty fine"],
            settled: "Howdy partner the weather is mighty fine today", into: &detector
        )
        #expect(fired.isEmpty)
        #expect(detector.hear(settled: "This laptop is fast the build is slow") == 0)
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
            RepeatedWordDetector.phrases(in: text.split(separator: " ").map { $0 == "x" }, repetitions: 3, maxSpan: 4)
        }
        #expect(phrases("x x") == 0)
        #expect(phrases("x x x") == 1)
        #expect(phrases("x x x x x") == 1)
        #expect(phrases("x x x x x x") == 2)
        #expect(phrases("x x x x x x x x x") == 3)
        #expect(phrases("x a x a x") == 1)       // first to last is exactly four words
        #expect(phrases("x a a x a x") == 0)     // five: too spread out
        #expect(phrases("x a a a a x x x") == 1) // the stray first one is skipped
    }
}
