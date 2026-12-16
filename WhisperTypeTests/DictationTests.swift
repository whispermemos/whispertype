import Foundation
import Testing
@testable import WhisperType

@MainActor
struct DictationTests {
    @Test func confirmsOnlyMatchingSpeculation() async throws {
        let session = Dictation(voice: true) { samples in
            "Okay, so \(samples.count) thanks."
        }
        session.append([1, 2], probability: 1)
        session.prepareFinish(id: 1)
        session.append([0], probability: 0)
        session.finish(candidate: 1, ending: "thanks")
        let raw = try await session.transcript()
        #expect(raw == "Okay, so 2 thanks.")
        #expect(VoiceCommands.clean(raw, removeWake: true, ending: session.ending) == "2.")
    }

    @Test func resumedSpeechPreservesPendingAudio() async throws {
        let session = Dictation(voice: true) { samples in
            samples.map { String(Int($0)) }.joined(separator: " ")
        }
        session.append([1, 2], probability: 1)
        session.prepareFinish(id: 1)
        session.append([0, 3], probability: 1)
        session.invalidateCandidate()
        session.append([4], probability: 1)
        session.finish()
        let raw = try await session.transcript()
        #expect(raw == "1 2 0 3 4.")
    }

    @Test func joinsParagraphsInCaptureOrder() async throws {
        let session = Dictation(voice: false) { samples in
            if samples == [1] {
                try await Task.sleep(for: .milliseconds(50))
                return "first"
            }
            return "second"
        }
        session.append([1], probability: 1)
        session.paragraph()
        session.append([2], probability: 1)
        session.finish()
        let raw = try await session.transcript()
        #expect(raw == "First.\n\nSecond.")
    }

    @Test func naturalSplitLeavesRecentAudioPending() async throws {
        let session = Dictation(voice: true) { samples in
            samples.first == 1 ? "Okay so hello" : "hello over"
        }
        session.append([Float](repeating: 1, count: 16 * 16000), probability: 1)
        session.append([Float](repeating: 0, count: 8 * 512), probability: 0)
        #expect(session.blockCount == 0)
        session.append([Float](repeating: 2, count: 3 * 16000), probability: 1)
        #expect(session.blockCount == 1)
        session.finish()
        let raw = try await session.transcript()
        #expect(raw == "Okay so hello hello over.")
    }

    @Test func entireLastBlockMayOverlapAtAHardCut() async throws {
        let session = Dictation(voice: true) { samples in
            samples.count > 3 * 16000 ? "Okay, so send the draft, thanks." : "Thanks."
        }
        session.append([Float](repeating: 1, count: 34 * 16000), probability: 1)
        session.finish(ending: "thanks")
        let raw = try await session.transcript()
        #expect(raw == "Okay, so send the draft, thanks.")
        #expect(VoiceCommands.clean(raw, removeWake: true, ending: session.ending) == "Send the draft.")
    }

    @Test func retryOnlyDecodesFailedAudio() async throws {
        actor Decoder {
            var calls: [Int] = []
            func decode(_ audio: [Float]) throws -> String {
                calls.append(audio.count)
                if calls.filter({ $0 == 2 }).count == 1 && audio.count == 2 {
                    throw CocoaError(.fileReadUnknown)
                }
                return "part"
            }
        }
        let decoder = Decoder()
        let session = Dictation(voice: false) { try await decoder.decode($0) }
        session.append([1], probability: 1)
        session.paragraph()
        session.append([1, 2], probability: 1)
        session.finish()
        await #expect(throws: (any Error).self) { try await session.transcript() }
        let output = try await session.transcript(retry: true)
        #expect(output == "Part.\n\nPart.")
        let calls = await decoder.calls
        #expect(calls.sorted() == [1, 2, 2])
    }
}
