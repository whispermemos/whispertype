/// Keep the same Silero state across listening, dictating and transcribing.
/// Return raw probabilities so opening, ending and block-splitting rules
/// can apply their own timing without stacking silence delays.
final class SpeechPauseDetector {
    private let model: SileroModel
    private var quietFrames = 0

    init() throws {
        model = try SileroModel()
    }

    func probability(of frame: [Float]) throws -> Float {
        precondition(frame.count == SileroModel.frameSize)
        let probability = try model.probability(of: frame)

        // Whisper Memos Recorder V2 found that the LSTM can stop recognizing
        // speech on long streams. Reset only its memory after 3s without
        // clear speech. Leave the caller's accumulated quiet time intact.
        quietFrames = probability < 0.5 ? quietFrames + 1 : 0
        if quietFrames >= 94 { // 94 × 32 ms
            try model.reset()
            quietFrames = 0
        }
        return probability
    }
}
