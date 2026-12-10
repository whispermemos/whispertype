import Foundation
import MLX
import MLXAudioVAD

/*
 * Tells RecordingManager when the speaker pauses, so it can cut the recording into blocks at natural breaks.
 * Runs the Silero VAD model (bundled in Models/silero-vad) with MLX on 512-sample frames at 16 kHz.
 * After at least 0.5 s of speech followed by 0.25 s of silence, it calls onFinishSpeaking once.
 */

class SpeechPauseDetector {
    private let model: SileroVAD
    private var state: SileroVADStreamingState

    private let speechThreshold: Float = 0.5
    private let silenceThreshold: Float = 0.35
    private let minSpeechFrames = 16  // 0.5 s of 32 ms frames
    private let minSilenceFrames = 8  // 0.25 s

    private var speechFrames = 0
    private var silenceFrames = 0
    private var isSpeaking = false

    var onFinishSpeaking: (() -> Void)?

    init() throws {
        let modelURL = Bundle.main.url(forResource: "silero-vad", withExtension: nil)!
        model = try SileroVAD.fromModelDirectory(modelURL)
        state = try model.initialState(sampleRate: 16000)
    }

    /// Clears the model's memory and counters between recordings.
    func finish() {
        state = try! model.initialState(sampleRate: 16000)
        speechFrames = 0
        silenceFrames = 0
        isSpeaking = false
    }

    func process(audioFrame: [Float]) {
        guard let probability = speechProbability(audioFrame) else { return }

        if probability >= speechThreshold {
            speechFrames += 1
            silenceFrames = 0
            if speechFrames >= minSpeechFrames {
                isSpeaking = true
            }
        } else if probability < silenceThreshold {
            silenceFrames += 1
            if silenceFrames >= minSilenceFrames {
                if isSpeaking {
                    onFinishSpeaking?()
                }
                isSpeaking = false
                speechFrames = 0
            }
        }
    }

    private func speechProbability(_ frame: [Float]) -> Float? {
        do {
            let (probability, newState) = try model.feed(chunk: MLXArray(frame), state: state, sampleRate: 16000)
            state = newState
            return probability.item(Float.self)
        } catch {
            print("VAD failed: \(error)")
            return nil
        }
    }
}
