import Foundation
import Testing
@testable import StopTypingCore

/// Types `text` one character at a time, `interval` seconds apart, starting at `start`.
/// Returns every nudge with the time it fired, plus the time of the last keystroke.
private func type(
    _ text: String,
    into detector: inout TypingDetector,
    from start: Double = 0,
    interval: Double = 0.1
) -> (nudges: [(Nudge, Double)], prose: Int, end: Double) {
    var nudges: [(Nudge, Double)] = []
    var prose = 0
    var time = start
    for character in text {
        let outcome = detector.register(.text(KeyCounts(String(character))), at: time)
        if let nudge = outcome.nudge { nudges.append((nudge, time)) }
        prose += outcome.newProseCharacters
        time += interval
    }
    return (nudges, prose, time - interval)
}

private let sentence = "I think we should move the meeting to Thursday afternoon"
private let paragraph = String(repeating: "this is a long paragraph of ordinary words ", count: 4)

@Suite("TypingDetector")
struct TypingDetectorTests {
    @Test func nudgesGentlyOnceASentenceOfProseIsTyped() {
        var detector = TypingDetector()
        let result = type(sentence, into: &detector)

        #expect(result.nudges.map(\.0) == [.gentle])
        let nudgeIndex = Int((result.nudges[0].1 / 0.1).rounded())
        #expect(nudgeIndex + 1 == DetectorConfiguration().sentenceLength)
    }

    @Test func shortTextNeverNudges() {
        var detector = TypingDetector()
        #expect(type("thanks, sounds good", into: &detector).nudges.isEmpty)
    }

    @Test(arguments: [
        String(repeating: "j", count: 60),              // Vim motions / held key
        String(repeating: "jjkkhhll", count: 8),         // Vim navigation
        "jjjjjjkkkkwwwdd:w\rjjjjjkkkkkp:w\r",            // Vim navigation with saves
        "jjjjjjjjjjkkkkkkkkk jjjjjjjjjjjj kkkkkkkk",      // Vim navigation with the odd space
        "https://example.com/some/long/path/to/a/page",  // no word breaks
        "let x = foo(bar, 1); let y = baz(2, 3); z(4)",  // symbol- and digit-heavy code
    ])
    func nonProseNeverNudges(text: String) {
        var detector = TypingDetector()
        #expect(type(text, into: &detector).nudges.isEmpty)
    }

    @Test(arguments: [
        "Absolutely wonderful performance yesterday evening",
        "Die Geschwindigkeitsbegrenzung gilt auch nachts",
    ])
    func proseWithLongWordsStillNudges(text: String) {
        var detector = TypingDetector()
        #expect(type(text, into: &detector).nudges.map(\.0) == [.gentle])
    }

    @Test func wordBreaksMustKeepUpWithTheBurst() {
        let configuration = DetectorConfiguration()
        #expect(configuration.readsAsProse(length: 25, letters: 22, wordBreaks: 3))
        #expect(!configuration.readsAsProse(length: 25, letters: 23, wordBreaks: 2))
        #expect(configuration.readsAsProse(length: 36, letters: 33, wordBreaks: 3))
        #expect(!configuration.readsAsProse(length: 37, letters: 34, wordBreaks: 3))
    }

    @Test func shortcutsAreIgnoredAndDoNotBreakTheBurst() {
        var detector = TypingDetector()
        let first = type("I think we should move ", into: &detector)
        _ = detector.register(.shortcut, at: first.end + 0.1)
        let second = type("the meeting to Thursday", into: &detector, from: first.end + 0.2)

        #expect(first.nudges.isEmpty)
        #expect(second.nudges.map(\.0) == [.gentle])
    }

    @Test func escapeEndsTheBurst() {
        var detector = TypingDetector()
        let first = type("I think we should move ", into: &detector)
        _ = detector.register(.escape, at: first.end + 0.1)
        let second = type("the meeting to Thursday", into: &detector, from: first.end + 0.2)

        #expect((first.nudges + second.nudges).isEmpty)
    }

    @Test func aLongPauseEndsTheBurst() {
        var detector = TypingDetector()
        let first = type("I think we should move ", into: &detector)
        let second = type("the meeting to Thursday", into: &detector, from: first.end + 5)

        #expect((first.nudges + second.nudges).isEmpty)
    }

    @Test func aShortBurstEndsAfterAShorterPause() {
        var detector = TypingDetector()
        let first = type("I think ", into: &detector)
        // 23 characters: only a nudge if it still counted as one burst with the first 8.
        let second = type("we should move the meet", into: &detector, from: first.end + 2.5)

        #expect(second.nudges.isEmpty)
    }

    @Test func aMidLengthPauseKeepsALongerBurstGoing() {
        var detector = TypingDetector()
        let first = type("I think we should ", into: &detector)
        let second = type("move the meeting", into: &detector, from: first.end + 3)

        #expect(second.nudges.map(\.0) == [.gentle])
    }

    @Test func aNewSentenceDuringTheCooldownIsNotNudged() {
        var detector = TypingDetector()
        let first = type(sentence, into: &detector)
        let second = type(sentence, into: &detector, from: first.end + 10)

        #expect(first.nudges.count == 1)
        #expect(second.nudges.isEmpty)
    }

    @Test func aNewSentenceAfterTheCooldownIsNudgedAgain() {
        var detector = TypingDetector()
        let first = type(sentence, into: &detector)
        let second = type(sentence, into: &detector, from: first.end + 120)

        #expect(first.nudges.map(\.0) == [.gentle])
        #expect(second.nudges.map(\.0) == [.gentle])
    }

    @Test func typingAParagraphAfterANudgeEscalates() {
        var detector = TypingDetector()
        // 0.4s per key: the burst passes 80 characters after the 30s escalation interval.
        let result = type(paragraph, into: &detector, interval: 0.4)

        #expect(result.nudges.map(\.0).prefix(2) == [.gentle, .firm])
        let gap = result.nudges[1].1 - result.nudges[0].1
        #expect(gap >= DetectorConfiguration().escalationInterval)
    }

    @Test func withoutTheStopWindowFirmNudgesRepeat() {
        var detector = TypingDetector()
        let long = String(repeating: paragraph, count: 4)
        let result = type(long, into: &detector, interval: 0.3)

        #expect(result.nudges.count > 2)
        #expect(result.nudges.map(\.0).dropFirst().allSatisfy { $0 == .firm })
        for (previous, next) in zip(result.nudges, result.nudges.dropFirst()) {
            #expect(next.1 - previous.1 >= DetectorConfiguration().escalationInterval)
        }
    }

    @Test func withTheStopWindowTypingThroughAGentleNudgeStops() {
        var detector = TypingDetector()
        detector.usesStopWindow = true
        let result = type(paragraph, into: &detector, interval: 0.4)

        #expect(result.nudges.map(\.0) == [.gentle, .stop])
        #expect(result.nudges[1].1 - result.nudges[0].1 >= DetectorConfiguration().stopDelay)
    }

    @Test func aFreshLongBurstAfterAShortPauseAlsoStops() {
        var detector = TypingDetector()
        detector.usesStopWindow = true
        let first = type(sentence, into: &detector)
        let second = type(paragraph, into: &detector, from: first.end + 25, interval: 0.2)

        #expect(first.nudges.map(\.0) == [.gentle])
        #expect(second.nudges.map(\.0) == [.stop])
    }

    @Test func aFreshBurstAfterTheCooldownStartsGentlyEvenIfAlreadyLong() {
        var detector = TypingDetector()
        detector.usesStopWindow = true
        let first = type(sentence, into: &detector)
        detector.isQuiet = true
        let quiet = type(paragraph, into: &detector, from: first.end + 120)
        detector.isQuiet = false
        let next = detector.register(.text(KeyCounts("a")), at: quiet.end + 0.1)

        #expect(first.nudges.map(\.0) == [.gentle])
        #expect(quiet.nudges.isEmpty)
        #expect(next.nudge == .gentle)
    }

    @Test func respectsAConfiguredStopDelay() {
        var detector = TypingDetector()
        detector.usesStopWindow = true
        detector.configuration.stopDelay = 15
        let result = type(paragraph, into: &detector, interval: 0.25)

        #expect(result.nudges.map(\.0) == [.gentle, .stop])
        let gap = result.nudges[1].1 - result.nudges[0].1
        #expect(gap >= 15 && gap < 30)
    }

    @Test func afterAcknowledgingTheStopItWaitsACooldownThenStartsOver() {
        var detector = TypingDetector()
        detector.usesStopWindow = true
        let first = type(paragraph, into: &detector, interval: 0.4)
        detector.acknowledgeStop(at: first.end + 10)

        let soon = type(paragraph, into: &detector, from: first.end + 11, interval: 0.2)
        let later = type(paragraph, into: &detector, from: first.end + 10 + 120, interval: 0.4)

        #expect(first.nudges.map(\.0) == [.gentle, .stop])
        #expect(soon.nudges.isEmpty)
        #expect(later.nudges.map(\.0) == [.gentle, .stop])
    }

    @Test func quietModeCountsProseButNeverNudgesOrEscalates() {
        var detector = TypingDetector()
        detector.usesStopWindow = true
        detector.isQuiet = true
        let quiet = type(paragraph, into: &detector, interval: 0.4)
        detector.isQuiet = false
        let after = type(sentence, into: &detector, from: quiet.end + 10)

        #expect(quiet.nudges.isEmpty)
        #expect(quiet.prose > 0)
        #expect(after.nudges.map(\.0) == [.gentle])
    }

    @Test func countsProseCharactersOnlyOnceTheBurstReadsLikeProse() {
        var detector = TypingDetector()
        let prose = type(sentence, into: &detector)
        let code = type(String(repeating: "j", count: 40), into: &detector, from: prose.end + 10)

        #expect(prose.prose == sentence.count)
        #expect(code.prose == 0)
    }

    @Test func summarizesTheCurrentBurst() throws {
        var detector = TypingDetector()
        #expect(detector.currentBurst == nil)
        let result = type("I think we should move the meeting", into: &detector)

        let burst = try #require(detector.currentBurst)
        #expect(burst.length == 34 && burst.letters == 28 && burst.wordBreaks == 6)
        #expect(burst.start == 0 && burst.lastKey == result.end)
        #expect(burst.endsAfterPause == DetectorConfiguration().burstGap)
        #expect(burst.readsAsProse && burst.wasNudged)
        #expect(detector.lastNudge?.kind == .gentle)

        _ = detector.register(.escape, at: result.end + 1)
        #expect(detector.currentBurst == nil)
    }

    @Test func aShortBurstReportsTheShorterPause() {
        var detector = TypingDetector()
        _ = type("I think", into: &detector)
        #expect(detector.currentBurst?.endsAfterPause == DetectorConfiguration().shortBurstGap)
    }

    @Test func startingOverForgetsTheCooldown() {
        var detector = TypingDetector()
        let first = type(sentence, into: &detector)
        detector.startOver()
        let second = type(sentence, into: &detector, from: first.end + 10)

        #expect(first.nudges.map(\.0) == [.gentle])
        #expect(second.nudges.map(\.0) == [.gentle])
        #expect(detector.lastNudge?.time == second.nudges[0].1)
    }

    @Test func respectsAConfiguredSentenceLength() {
        var configuration = DetectorConfiguration()
        configuration.sentenceLength = 40
        var detector = TypingDetector(configuration: configuration)
        let result = type(sentence, into: &detector)

        let nudgeIndex = Int((result.nudges[0].1 / 0.1).rounded())
        #expect(nudgeIndex + 1 == 40)
    }

    @Test func multiCharacterKeysAndNonLatinTextCount() {
        var detector = TypingDetector()
        let words = ["Ça ", "fait ", "très ", "longtemps ", "que ", "je ", "n'écris ", "pas"]
        var nudges: [Nudge] = []
        for (index, word) in words.enumerated() {
            if let nudge = detector.register(.text(KeyCounts(word)), at: Double(index)).nudge { nudges.append(nudge) }
        }
        #expect(nudges == [.gentle])
    }

    @Test func keyCountsCantTellLettersApart() {
        // Every letter, in any script or case, reduces to the same counts.
        let letters = ["a", "q", "Z", "é", "ж", "字"].map(KeyCounts.init)
        #expect(Set(letters.map(\.letters)) == [1])
        #expect(letters.allSatisfy { $0 == KeyCounts("x") })
        #expect(KeyCounts("hello") == KeyCounts("world"))
    }

    @Test func keyCountsClassifyWithoutKeepingText() {
        let counts = KeyCounts("Hi, 2 you!")
        #expect(counts.letters == 5)
        #expect(counts.wordBreaks == 2)
        #expect(counts.others == 3)
        // Symbol keys are code's signature characters, so they dilute a burst like punctuation does.
        #expect(KeyCounts("=+|<>$`~^").others == 9)
        #expect(KeyCounts("\u{F700}\u{7F}\u{8}").total == 0) // an arrow, Delete and Backspace don't count
    }

    @Test func savedSettingsFromOlderVersionsStillDecode() throws {
        // 1.0.0 saved a `minimumDistinctLetters` key that no longer exists, and nothing before 1.0.5
        // saved `charactersPerWordBreak`. Unknown keys are ignored and missing ones take their default;
        // neither makes the whole configuration fall back to defaults.
        let saved = #"{"sentenceLength":30,"paragraphLength":90,"sustainedTyping":60,"burstGap":5,"shortBurstGap":2.5,"shortBurstLength":10,"cooldown":60,"escalationInterval":30,"stopDelay":30,"minimumWordBreaks":2,"minimumDistinctLetters":5,"minimumLetterRatio":0.6}"#
        let configuration = try JSONDecoder().decode(DetectorConfiguration.self, from: Data(saved.utf8))
        #expect(configuration.sentenceLength == 30)
        #expect(configuration.cooldown == 60)
        #expect(configuration.charactersPerWordBreak == DetectorConfiguration().charactersPerWordBreak)
    }

    @Test func settingsSurviveARoundTrip() throws {
        var configuration = DetectorConfiguration()
        configuration.charactersPerWordBreak = 9
        configuration.minimumLetterRatio = 0.7
        let data = try JSONEncoder().encode(configuration)
        #expect(try JSONDecoder().decode(DetectorConfiguration.self, from: data) == configuration)
    }
}
