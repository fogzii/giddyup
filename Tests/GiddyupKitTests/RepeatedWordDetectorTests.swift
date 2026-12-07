import Testing
@testable import GiddyupKit

@Suite struct RepeatedWordDetectorTests {
    @Test func threeFastersFireOnce() {
        var detector = RepeatedWordDetector()
        #expect(detector.ingest("faster faster faster", at: 0) == 1)
    }

    @Test func growingTranscriptFiresExactlyOnce() {
        // A recogniser reports the same utterance again and again as it grows.
        var detector = RepeatedWordDetector()
        var fired = 0
        let updates = ["fast", "faster", "faster faster", "faster faster", "faster faster faster", "faster faster faster"]
        for (index, text) in updates.enumerated() {
            fired += detector.ingest(text, at: Double(index) * 0.2)
        }
        #expect(fired == 1)
    }

    @Test func twoIsNotEnough() {
        var detector = RepeatedWordDetector()
        #expect(detector.ingest("faster faster", at: 0) == 0)
        #expect(detector.ingest("faster faster please", at: 1) == 0)
    }

    @Test func sixFastersFireTwice() {
        var detector = RepeatedWordDetector()
        var fired = detector.ingest("faster faster faster", at: 0)
        fired += detector.ingest("faster faster faster faster faster faster", at: 1)
        #expect(fired == 2)
    }

    @Test func punctuationCaseAndOtherWordsAreIgnored() {
        var detector = RepeatedWordDetector()
        #expect(detector.ingest("Come on, FASTER! Faster... I said faster.", at: 0) == 1)
    }

    @Test func similarWordsDoNotCount() {
        var detector = RepeatedWordDetector()
        #expect(detector.ingest("fast fastest master faster's", at: 0) == 0)
    }

    @Test func sayingsTooFarApartDoNotAddUp() {
        var detector = RepeatedWordDetector(window: 4)
        #expect(detector.ingest("faster", at: 0) == 0)
        #expect(detector.ingest("faster faster", at: 3) == 0)
        // The first one is more than four seconds old by the time the third arrives.
        #expect(detector.ingest("faster faster faster", at: 5) == 0)
        // But two more in quick succession complete a phrase with the one from t=3.
        #expect(detector.ingest("faster faster faster faster", at: 5.5) == 1)
    }

    @Test func revisedTranscriptsTakeBackWhatWasMisheard() {
        var detector = RepeatedWordDetector()
        #expect(detector.ingest("faster faster", at: 0) == 0)
        // The recogniser changes its mind: that second word was "master" after all.
        #expect(detector.ingest("faster master", at: 0.3) == 0)
        #expect(detector.ingest("faster master faster", at: 0.6) == 0)
        #expect(detector.ingest("faster master faster faster", at: 0.9) == 1)
    }

    @Test func phraseCanSpanARecogniserRestart() {
        var detector = RepeatedWordDetector()
        #expect(detector.ingest("faster faster", at: 0) == 0)
        detector.transcriptDidRestart()
        #expect(detector.ingest("faster", at: 1) == 1)
    }

    @Test func restartDoesNotRecountOldWords() {
        var detector = RepeatedWordDetector()
        #expect(detector.ingest("faster faster faster", at: 0) == 1)
        detector.transcriptDidRestart()
        #expect(detector.ingest("", at: 1) == 0)
        #expect(detector.ingest("faster", at: 1.5) == 0)
    }

    @Test func customWordAndCount() {
        var detector = RepeatedWordDetector(word: "Yeehaw", repetitions: 2)
        #expect(detector.ingest("yeehaw", at: 0) == 0)
        #expect(detector.ingest("yeehaw yeehaw", at: 0.5) == 1)
    }
}
