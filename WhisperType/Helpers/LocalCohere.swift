import Foundation
import HuggingFace
import MLXAudioCore
import MLXAudioSTT

/*
 * Runs Cohere Transcribe 2 Nano on this Mac, for the "on this Mac" transcription backend.
 * Uses mlx-audio-swift on the GPU. The first use downloads the 4-bit model (about 365 MB) from
 * Hugging Face into the app's cache; after that it loads from disk. LocalCohereStatus tells the
 * Settings screen and the onboarding download step whether the model is downloading (and how far
 * along), ready or failed, and where its folder is.
 */

private let localCohereModelRepo = "nativ-community/cohere-transcribe-2.0-nano-4bit"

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

actor LocalCohere {
    static let shared = LocalCohere()

    private var loadTask: Task<CohereTranscribe2Model, Error>?

    /// Starts the download early, so the first dictation doesn't wait for it.
    nonisolated func preload() {
        Task { _ = try? await LocalCohere.shared.model() }
    }

    func transcribe(audioURL: URL, language: String) async throws -> String {
        let model = try await model()
        let (_, audio) = try loadAudioArray(from: audioURL, sampleRate: 16000)
        let cohereLanguage = CohereTranscribe2Model.languages.contains(language) ? language : "auto"
        let parameters = STTGenerateParameters(maxTokens: 1024, temperature: 0, language: cohereLanguage)
        let output = try model.generate(audio: audio, generationParameters: parameters, options: .init(transcriptMode: .clean))
        return output.text.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private func model() async throws -> CohereTranscribe2Model {
        if let loadTask {
            return try await loadTask.value
        }

        let task = Task {
            let folder = try await ModelUtils.resolveOrDownloadModel(
                client: HubClient(cache: .default),
                repoID: Repo.ID(rawValue: localCohereModelRepo)!,
                requiredExtension: "safetensors",
                progressHandler: { progress in LocalCohereStatus.shared.downloadProgress = progress.fractionCompleted })
            await MainActor.run { LocalCohereStatus.shared.modelFolder = folder }
            return try await CohereTranscribe2Model.fromModelDirectory(folder)
        }
        loadTask = task
        await setStatus(.loading)

        do {
            let model = try await task.value
            await setStatus(.ready)
            return model
        } catch {
            loadTask = nil
            await setStatus(.failed(error.localizedDescription))
            throw TranscriptionError.error("Couldn't load the local Cohere model: \(error.localizedDescription)")
        }
    }

    private func setStatus(_ state: LocalCohereStatus.State) async {
        await MainActor.run { LocalCohereStatus.shared.state = state }
    }
}
