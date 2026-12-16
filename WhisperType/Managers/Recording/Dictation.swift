import Foundation

/// One session on the recording manager's main queue. A sealed block owns its
/// inference task. Once it succeeds the audio can go away, even on a long call.
@MainActor
final class Dictation {
    typealias Decode = @Sendable ([Float]) async throws -> String
    typealias Job = Task<String, Error>

    private struct Block {
        let job: Job
        let overlap: Bool
        let paragraph: Bool
    }

    let id = UUID().uuidString
    /// How capture started determines the wake prefix and Return preference.
    let voice: Bool
    private let decode: Decode
    private var blocks: [Block] = []
    private var samples: [Float] = []
    private var split: Int?
    private var overlapsPrevious = false
    private var quiet = 0
    private var sampleCount = 0
    private var speculative: (id: Int, job: Job)?
    private(set) var ending: String?

    var usesVoiceCommands: Bool { voice || ending != nil }
    var duration: TimeInterval { Double(sampleCount) / SAMPLE_RATE }
    var blockCount: Int { blocks.count }
    var isOpening: Bool { blocks.isEmpty }

    init(voice: Bool, decode: @escaping Decode) {
        self.voice = voice
        self.decode = decode
    }

    func append(_ frame: [Float], probability: Float) {
        sampleCount += frame.count
        samples += frame
        quiet = probability < 0.35 ? quiet + frame.count : 0
        guard speculative == nil else { return }

        // Wait until a pause is outside the command window before sealing it.
        // Keep the entire ending in the tail even across a split.
        let rate = Int(SAMPLE_RATE)
        let target = (voice ? 16 : 30) * rate
        if split == nil, samples.count >= target, quiet >= 8 * VAD_FRAME_SIZE {
            split = samples.count
        }
        if let split, samples.count - split >= 3 * rate {
            seal(at: split)
        } else if samples.count >= 34 * rate {
            // No usable pause. Carry three seconds across the hard cut.
            seal(at: samples.count, overlap: 3 * rate)
        }
    }

    func paragraph() {
        invalidateCandidate()
        if !samples.isEmpty { seal(at: samples.count, paragraph: true) }
    }

    func prepareFinish(id: Int) {
        invalidateCandidate()
        speculative = (id, transcribe(samples))
    }

    func invalidateCandidate() {
        speculative?.job.cancel()
        speculative = nil
    }

    func finish(candidate: Int? = nil, ending: String? = nil) {
        self.ending = ending
        if let speculative, speculative.id == candidate {
            blocks.append(Block(job: speculative.job, overlap: overlapsPrevious, paragraph: false))
            self.speculative = nil
        } else {
            invalidateCandidate()
            if !samples.isEmpty { seal(at: samples.count) }
        }
        samples = []
    }

    func cancel() {
        invalidateCandidate()
        for block in blocks { block.job.cancel() }
        blocks = []
        samples = []
    }

    /// Check for an empty wake without committing anything. The caller must
    /// verify the same uninterrupted pause still exists when this returns.
    func isEmptyWake() async -> Bool {
        guard isOpening, let text = try? await decode(samples) else { return false }
        return text.isEmpty || VoiceCommands.clean(text, removeWake: true, ending: nil) == ""
    }

    private func seal(at end: Int, overlap: Int = 0, paragraph: Bool = false) {
        blocks.append(Block(job: transcribe(Array(samples.prefix(end))),
                            overlap: overlapsPrevious, paragraph: paragraph))
        samples = Array(samples.dropFirst(end - overlap))
        split = nil
        overlapsPrevious = overlap > 0
        quiet = 0
    }

    private struct FailedBlock: LocalizedError {
        let samples: [Float]
        let errorDescription: String?
    }

    private func transcribe(_ audio: [Float]) -> Job {
        Task(priority: .userInitiated) { [decode] in
            try Task.checkCancellation()
            do {
                return try await decode(audio)
            } catch {
                throw FailedBlock(samples: audio, errorDescription: error.localizedDescription)
            }
        }
    }

    /// The caller seals the final block first. Await each result exactly once
    /// in capture order, even if the last block completes before an earlier one.
    func transcript(retry: Bool = false) async throws -> String {
        let store = TranscriptStore()
        for (index, block) in blocks.enumerated() {
            try Task.checkCancellation()
            let text: String
            do {
                text = try await block.job.value
            } catch let error as FailedBlock where retry {
                try Task.checkCancellation()
                let job = transcribe(error.samples)
                blocks[index] = Block(job: job, overlap: block.overlap, paragraph: block.paragraph)
                text = try await job.value
            }
            store.addTranscript(number: index, transcript: text, overlap: block.overlap)
            if block.paragraph { store.addParagraphAt(index) }
        }
        try Task.checkCancellation()
        return store.getText()
    }
}
