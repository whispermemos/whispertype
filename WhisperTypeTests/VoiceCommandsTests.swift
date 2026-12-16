import XCTest
@testable import WhisperType

final class VoiceCommandsTests: XCTestCase {
    private typealias Event = VoiceCommands.Event
    private var commands = VoiceCommands()
    private var frame = 0

    // Number each frame so a dropped, duplicated or leaked sample is visible.
    @discardableResult
    private func push(_ count: Int, _ probability: Float) -> [Event] {
        var events = [Event]()
        for _ in 0..<count {
            let samples = [Float](repeating: Float(frame), count: 512)
            events += commands.push(samples, probability: probability)
            frame += 1
        }
        return events
    }

    private func check(_ events: [Event]) throws -> (id: Int, samples: [Float]) {
        XCTAssertEqual(events.count, 1)
        guard case .check(let id, let samples) = try XCTUnwrap(events.first) else {
            XCTFail("Expected a check")
            return (0, [])
        }
        return (id, samples)
    }

    private func wake() throws {
        push(16, 0)
        let opening = try check(push(25, 1))
        let events = commands.resolve(opening.id, transcript: "Okay, so start")
        XCTAssertEqual(events, [.wake(samples: opening.samples)])
    }

    func testShortcutSkipsWakeAndChecksTheFirstUtteranceForEitherEnding() throws {
        for word in ["over", "thanks"] {
            commands.startShortcut(detectEndings: true)
            let firstFrame = frame
            XCTAssertTrue(push(30, 1).isEmpty)
            let tail = try check(push(6, 0))
            XCTAssertEqual(tail.samples.first, Float(firstFrame))
            XCTAssertEqual(commands.resolve(tail.id, transcript: "Send it, \(word)."), [.candidate(id: tail.id)])
            XCTAssertTrue(push(9, 0).isEmpty)
            XCTAssertEqual(push(1, 0), [.finish(id: tail.id)])
            XCTAssertEqual(commands.ending, word)
        }
    }

    func testShortcutIgnoresIdleAudioAndOutstandingWake() throws {
        push(16, 0)
        let opening = try check(push(25, 1))
        commands.startShortcut(detectEndings: true)
        XCTAssertTrue(push(8, 1).isEmpty)
        let tail = try check(push(16, 0))
        XCTAssertNotEqual(opening.id, tail.id)
        XCTAssertEqual(tail.samples.first, 41)
        XCTAssertTrue(commands.resolve(opening.id, transcript: "Okay, so start").isEmpty)
        XCTAssertEqual(commands.resolve(tail.id, transcript: "Done, over."),
                       [.candidate(id: tail.id), .finish(id: tail.id)])
    }

    func testShortcutKeepsRecordingOnResumedSpeechOrSpokenCancel() throws {
        commands.startShortcut(detectEndings: true)
        push(12, 1)
        let first = try check(push(15, 0))
        XCTAssertEqual(commands.resolve(first.id, transcript: "Talk it over"), [.candidate(id: first.id)])
        XCTAssertEqual(push(10, 1), [.resume])
        let second = try check(push(16, 0))
        XCTAssertTrue(commands.resolve(second.id, transcript: "Over lunch.").isEmpty)
        push(12, 1)
        let cancel = try check(push(16, 0))
        XCTAssertTrue(commands.resolve(cancel.id, transcript: "Cancel dictation.").isEmpty)
        push(10, 1)
        let final = try check(push(16, 0))
        XCTAssertEqual(commands.resolve(final.id, transcript: "Thanks."),
                       [.candidate(id: final.id), .finish(id: final.id)])
    }

    func testPausingHandsFreeDuringShortcutInvalidatesChecksAndPreventsNewOnes() throws {
        commands.startShortcut(detectEndings: true)
        push(10, 1)
        let tail = try check(push(6, 0))
        commands.startShortcut(detectEndings: false)
        XCTAssertTrue(commands.resolve(tail.id, transcript: "Over.").isEmpty)
        XCTAssertTrue(push(16, 0).isEmpty)
        XCTAssertTrue(push(40, 1).isEmpty)
        XCTAssertTrue(push(16, 0).isEmpty)
        XCTAssertNil(commands.ending)
    }

    func testWakeRequiresQuietThenBothWordsAtTheStart() throws {
        XCTAssertTrue(push(40, 1).isEmpty)
        push(15, 0)
        push(1, 0.35)
        push(15, 0)
        XCTAssertTrue(push(40, 1).isEmpty)
        for miss in ["That sounds okay", "Um, okay, so", "Okayish so", "OK2 so", "Okay, something else",
                     "Okay, soon enough", "Okay, send it", "okay-ish so", "Okay’s so", "okay so-so results", "So", ""] {
            push(16, 0)
            XCTAssertTrue(push(24, 0.5).isEmpty)
            let opening = try check(push(1, 0.5))
            XCTAssertTrue(commands.resolve(opening.id, transcript: miss).isEmpty)
            XCTAssertTrue(push(100, 1).isEmpty)
        }
    }

    func testOkayAloneCannotWakeOrCombineWithSoAfterAFullPause() throws {
        push(16, 0)
        let opening = try check(push(25, 1))
        XCTAssertTrue(commands.resolve(opening.id, transcript: "Okay.").isEmpty)
        let paused = try check(push(16, 0))
        XCTAssertTrue(commands.resolve(paused.id, transcript: "OK!").isEmpty)
        let next = try check(push(25, 1))
        XCTAssertTrue(commands.resolve(next.id, transcript: "So send it, thanks").isEmpty)
    }

    func testSlowWakeGetsOneLongerCheckWithoutLosingAudio() throws {
        push(16, 0)
        let first = try check(push(25, 1))
        push(4, 1)
        XCTAssertTrue(commands.resolve(first.id, transcript: "Okay,").isEmpty)
        XCTAssertTrue(push(17, 1).isEmpty)
        let extended = try check(push(1, 1))
        XCTAssertEqual(extended.samples.count, 53 * 512)
        XCTAssertEqual(extended.samples.prefix(first.samples.count), first.samples[...])
        XCTAssertTrue(commands.resolve(first.id, transcript: "Okay so stale").isEmpty)
        let wake = commands.resolve(extended.id, transcript: "OK. So,")
        XCTAssertEqual(wake, [.wake(samples: extended.samples)])
    }

    func testTruncatedSecondWordDoesNotWake() throws {
        push(16, 0)
        let first = try check(push(25, 1))
        XCTAssertTrue(commands.resolve(first.id, transcript: "Okay, so...").isEmpty)
        let extended = try check(push(22, 1))
        XCTAssertTrue(commands.resolve(extended.id, transcript: "Okay, something").isEmpty)
        XCTAssertTrue(push(100, 1).isEmpty)
    }

    func testRetainsExactAudioDuringRecognition() throws {
        push(150, 0)
        let opening = try check(push(25, 1))
        XCTAssertEqual(opening.samples.count, 31 * 512)
        XCTAssertTrue(commands.hasPendingCheck)
        push(5, 1)
        let events = commands.resolve(opening.id, transcript: "OK, SO start here")
        let expected = (144..<180).flatMap { [Float](repeating: Float($0), count: 512) }
        XCTAssertEqual(events, [.wake(samples: expected)])
        XCTAssertFalse(commands.hasPendingCheck)
        XCTAssertTrue(push(100, 1).isEmpty)
    }

    func testShortOpeningAndNewUtteranceWhileChecking() throws {
        push(16, 0)
        push(2, 1)
        let first = try check(push(16, 0))
        XCTAssertEqual(first.samples.count, 24 * 512)
        XCTAssertTrue(push(30, 1).isEmpty)
        let next = try check(commands.resolve(first.id, transcript: "No"))
        XCTAssertEqual(next.samples.count, 31 * 512)
        XCTAssertEqual(next.samples.first, 28)
        XCTAssertEqual(next.samples.last, 58)
        XCTAssertTrue(commands.resolve(first.id, transcript: "Okay, so start").isEmpty)
    }

    func testOverrunAndResetInvalidateDelayedChecks() throws {
        push(16, 0)
        let old = try check(push(25, 1))
        push(125, 1)
        XCTAssertTrue(commands.resolve(old.id, transcript: "Okay, so start").isEmpty)
        push(16, 0)
        let second = try check(push(25, 1))
        commands.reset()
        XCTAssertTrue(push(25, 1).isEmpty)
        commands.reset(quietFrames: 16)
        let third = try check(push(25, 1))
        XCTAssertNotEqual(second.id, third.id)
        XCTAssertTrue(commands.resolve(second.id, transcript: "Okay, so start").isEmpty)
        XCTAssertEqual(third.samples.count, 25 * 512)
    }

    func testLateWakeImmediatelyChecksTrailingPause() throws {
        push(16, 0)
        let opening = try check(push(25, 1))
        push(4, 1)
        push(16, 0)
        let events = commands.resolve(opening.id, transcript: "Okay so yes")
        guard case .wake(let samples) = events.first else { return XCTFail("Expected a wake") }
        let tail = try check(Array(events.dropFirst()))
        XCTAssertEqual(samples.count, 51 * 512)
        XCTAssertEqual(tail.samples.count, 41 * 512)
        let finish = commands.resolve(tail.id, transcript: "Yes, thanks.")
        XCTAssertEqual(finish, [.candidate(id: tail.id), .finish(id: tail.id)])
        XCTAssertEqual(commands.ending, "thanks")
        XCTAssertTrue(commands.resolve(tail.id, transcript: "thanks").isEmpty)
        XCTAssertTrue(push(64, 0).isEmpty)
        commands.reset(quietFrames: 16)
        XCTAssertNil(commands.ending)
    }

    func testPauseCanSpanTheEndOfTranscriptionWithoutReusingOldAudio() throws {
        try wake()
        commands.reset(quietFrames: 15)
        push(1, 0)
        let opening = try check(push(25, 1))
        XCTAssertEqual(opening.samples.count, 26 * 512)
        XCTAssertEqual(opening.samples.first, 41)
    }

    func testCheckOnSixthFrameFinishOnSixteenth() throws {
        try wake()
        push(100, 1)
        XCTAssertTrue(push(5, 0).isEmpty)
        let tail = try check(push(1, 0))
        XCTAssertEqual(tail.samples.count, 40_000)
        XCTAssertEqual(commands.resolve(tail.id, transcript: "Coffee, OVER!"), [.candidate(id: tail.id)])
        XCTAssertTrue(commands.hasPendingCheck)
        XCTAssertTrue(push(9, 0).isEmpty)
        XCTAssertEqual(commands.quietFrames, 15)
        XCTAssertEqual(push(1, 0), [.finish(id: tail.id)])
        XCTAssertEqual(commands.ending, "over")
        XCTAssertFalse(commands.hasPendingCheck)
    }

    func testResumedSpeechInvalidatesChecksAndSpeculation() throws {
        try wake()
        let first = try check(push(6, 0))
        push(1, 1)
        let second = try check(push(6, 0))
        XCTAssertTrue(commands.resolve(first.id, transcript: "over").isEmpty)
        XCTAssertEqual(commands.resolve(second.id, transcript: "Thanks"), [.candidate(id: second.id)])
        push(9, 0)
        XCTAssertEqual(push(1, 0.35), [.resume])
        XCTAssertTrue(push(25, 0).isEmpty)
        XCTAssertFalse(commands.hasPendingCheck)
        XCTAssertNil(commands.ending)
    }

    func testOnlyLastWholeWordCanFinish() throws {
        try wake()
        for miss in ["Over and out", "Look over this", "Thanks for that", "leftover", "Thanksgiving",
                     "thanks2", "We need a do-over.", "no_thanks", "Please cancel dictation", ""] {
            push(12, 1)
            let tail = try check(push(6, 0))
            XCTAssertTrue(commands.resolve(tail.id, transcript: miss).isEmpty, miss)
            XCTAssertTrue(push(40, 0).isEmpty)
        }
    }

    func testBothEndingsAlsoWorkOnTheirOwn() throws {
        for word in ["over", "thanks"] {
            commands.reset()
            try wake()
            let first = try check(push(16, 0))
            XCTAssertTrue(commands.resolve(first.id, transcript: "Okay, so send it.").isEmpty)
            push(4, 1)
            let isolated = try check(push(6, 0))
            XCTAssertEqual(isolated.samples.count, 16 * 512)
            XCTAssertEqual(commands.resolve(isolated.id, transcript: word.uppercased() + "."), [.candidate(id: isolated.id)])
            XCTAssertEqual(push(10, 0), [.finish(id: isolated.id)])
            XCTAssertEqual(commands.ending, word)
        }
    }

    func testCancelRequiresItsOwnUtteranceAndConfirmation() throws {
        try wake()
        let inSentence = try check(push(6, 0))
        XCTAssertTrue(commands.resolve(inSentence.id, transcript: "Cancel dictation.").isEmpty)
        XCTAssertTrue(push(10, 0).isEmpty)
        push(90, 1)
        let truncated = try check(push(6, 0))
        XCTAssertTrue(commands.resolve(truncated.id, transcript: "Cancel dictation.").isEmpty)
        XCTAssertTrue(push(10, 0).isEmpty)
        push(14, 1)
        let isolated = try check(push(6, 0))
        XCTAssertTrue(commands.resolve(isolated.id, transcript: "Cancel dictation.").isEmpty)
        XCTAssertTrue(push(9, 0).isEmpty)
        XCTAssertEqual(push(1, 0), [.cancel])
    }

    func testStripsOnlyConfirmedBoundaryWords() {
        func clean(_ text: String, ending: String = "over") -> String? {
            VoiceCommands.clean(text, removeWake: true, ending: ending)
        }
        XCTAssertEqual(clean("Okay, so remind me, OVER."), "Remind me.")
        XCTAssertEqual(clean("OK. So, okay, so I said thanks, over."), "Okay, so I said thanks.")
        XCTAssertEqual(clean("Okay, so can we do it, over?"), "Can we do it?")
        XCTAssertEqual(clean("Okay, so fine!\n\nReally? Thanks.", ending: "thanks"), "Fine!\n\nReally?")
        XCTAssertEqual(clean("Okay, so look over this, thanks, THANKS.", ending: "thanks"), "Look over this, thanks.")
        XCTAssertEqual(clean("Okay so. Over."), "")
        XCTAssertEqual(clean("Okay, so. Thanks.", ending: "thanks"), "")
        XCTAssertEqual(VoiceCommands.clean("OK, SO!", removeWake: true, ending: nil), "")
        XCTAssertEqual(VoiceCommands.clean("We agreed. Over.", removeWake: false, ending: "over"), "We agreed.")
        XCTAssertNil(clean("Let me check. Over."))
        XCTAssertNil(clean("Okay, send the draft, over."))
        XCTAssertNil(clean("Okay, something else, over."))
        XCTAssertEqual(VoiceCommands.clean("Okay, so yes, over.", removeWake: false, ending: nil), "Okay, so yes, over.")
        XCTAssertNil(clean("Okay, so we should talk this over.", ending: "thanks"))
        XCTAssertNil(clean("Okay, so over, tomorrow."))
        XCTAssertEqual(clean("Okay, so “over”."), "")
        XCTAssertNil(clean("Okay, so we need a do-over."))
    }
}
