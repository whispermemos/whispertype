import Foundation
import HuggingFace
import MLX
import MLXAudioCore
import MLXAudioSTT

@MainActor @Observable
final class LocalCohereStatus {
    static let shared = LocalCohereStatus()

    enum State: Equatable {
        case notLoaded
        case loading
        case ready
        case failed(String)
    }

    var state = State.notLoaded
    var downloadProgress = 0.0
    var modelFolder: URL?
}

/// A single GPU model shared by dictation, voice commands and local retries.
/// Generation is synchronous and serialized on this actor, away from audio capture.
actor LocalCohere {
    static let shared = LocalCohere()
    static let languages = CohereTranscribe2Model.languages
    private static let repository = "nativ-community/cohere-transcribe-2.0-nano-4bit"

    private var loaded: CohereTranscribe2Model?
    private var loadTask: Task<Void, Error>?
    private var isWarm = false

    static func supportedLanguage(_ language: String) -> String {
        languages.contains(language) ? language : "auto"
    }

    nonisolated func preload() {
        Task { _ = try? await self.model() }
    }

    /// The first Metal inference can take several seconds. Pay that cost before arming.
    func warmUp() async throws {
        let model = try await model()
        guard !isWarm else { return }
        // 192 ms of pre-roll plus 640 ms from speech onset, at 16 kHz.
        _ = try recognize([Float](repeating: 0, count: 13_312), with: model)
        isWarm = true
    }

    func recognize(_ samples: [Float]) async throws -> String {
        let model = try await model()
        return try recognize(samples, with: model)
    }

    private func recognize(_ samples: [Float], with model: CohereTranscribe2Model) throws -> String {
        // Keep fillers. Dropping “um” in “um, okay” would turn it into a wake word.
        let result = try model.generate(
            audio: MLXArray(samples),
            generationParameters: STTGenerateParameters(maxTokens: 48, temperature: 0, language: "en"),
            options: .init(transcriptMode: .verbatim)
        )
        return result.text.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    func transcribe(samples: [Float], language: String) async throws -> String {
        let model = try await model()
        return try transcribe(MLXArray(samples), language: language, with: model)
    }

    /// Retry audio saved by earlier versions.
    func transcribe(audioURL: URL, language: String) async throws -> String {
        let model = try await model()
        let (_, audio) = try loadAudioArray(from: audioURL, sampleRate: 16_000)
        return try transcribe(audio, language: language, with: model)
    }

    private func transcribe(_ audio: MLXArray, language: String, with model: CohereTranscribe2Model) throws -> String {
        let result = try model.generate(
            audio: audio,
            generationParameters: STTGenerateParameters(
                maxTokens: 1024, temperature: 0, language: Self.supportedLanguage(language)
            ),
            options: .init(transcriptMode: .clean)
        )
        return result.text.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private func model() async throws -> CohereTranscribe2Model {
        try Task.checkCancellation()
        if let loaded { return loaded }
        // Canceling a session should never cancel an in-progress download for other sessions.
        let task = loadTask ?? Task { try await self.loadModel() }
        loadTask = task
        try await task.value
        try Task.checkCancellation()
        guard let loaded else { throw STTError.modelNotInitialized("Cohere Transcribe 2 Nano") }
        return loaded
    }

    private func loadModel() async throws {
        await MainActor.run {
            LocalCohereStatus.shared.state = .loading
            LocalCohereStatus.shared.downloadProgress = 0
            LocalCohereStatus.shared.modelFolder = nil
        }
        do {
            #if arch(arm64)
            // ModelUtils returns the existing complete WhisperType cache without contacting the Hub.
            let folder = try await ModelUtils.resolveOrDownloadModel(
                client: HubClient(cache: .default),
                repoID: Repo.ID(rawValue: Self.repository)!,
                requiredExtension: "safetensors",
                progressHandler: { progress in
                    LocalCohereStatus.shared.downloadProgress = progress.fractionCompleted
                }
            )
            await MainActor.run {
                LocalCohereStatus.shared.downloadProgress = 1
                LocalCohereStatus.shared.modelFolder = folder
            }
            loaded = try await CohereTranscribe2Model.fromModelDirectory(folder)
            loadTask = nil
            await MainActor.run { LocalCohereStatus.shared.state = .ready }
            #else
            throw STTError.modelNotInitialized("Local dictation requires a Mac with Apple silicon.")
            #endif
        } catch {
            // Clear the failed task before making Retry available.
            loadTask = nil
            await MainActor.run { LocalCohereStatus.shared.state = .failed(error.localizedDescription) }
            throw error
        }
    }
}
