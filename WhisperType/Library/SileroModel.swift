import CoreML

/*
 * Runs the Silero VAD v6.2.1 Core ML model (the 32 ms variant, MIT, from
 * huggingface.co/aufklarer/Silero-VAD-v6.2.1-CoreML). Takes 512 samples of
 * 16 kHz mono audio at a time and returns how likely they are speech, 0 to 1.
 *
 * The model keeps no memory of its own, so we carry it between calls:
 * - It returns its LSTM state (`h_out`, `c_out`), which goes back in as `h`
 *   and `c` with the next frame.
 * - The last 64 samples of each frame go in front of the next one, so every
 *   call sees 576 samples.
 * `reset()` clears both before a new stretch of audio.
 *
 * The compiled model sits inside SileroVAD.bundle because Xcode's synced
 * folders don't know `.mlmodelc` and would copy the files inside it one by one.
 * It runs on the CPU only, leaving the GPU available for transcription.
 */
final class SileroModel {
    static let frameSize = 512

    private static let contextSize = 64
    private static let stateShape: [NSNumber] = [1, 1, 128]

    private let model: MLModel
    private let audio: MLMultiArray
    private var h: MLMultiArray
    private var c: MLMultiArray
    private var context = [Float](repeating: 0, count: SileroModel.contextSize)

    // MARK: - Lifecycle

    init() throws {
        guard let url = Bundle(for: SileroModel.self).url(forResource: "silero_vad", withExtension: "mlmodelc", subdirectory: "SileroVAD.bundle") else {
            throw SileroError.modelMissing
        }

        let configuration = MLModelConfiguration()
        configuration.computeUnits = .cpuOnly

        model = try MLModel(contentsOf: url, configuration: configuration)
        audio = try MLMultiArray(shape: [1, 1, NSNumber(value: Self.contextSize + Self.frameSize)], dataType: .float16)
        h = try Self.zeroState()
        c = try Self.zeroState()
    }

    // MARK: - Detection

    /// `frame` must hold exactly `frameSize` samples.
    func probability(of frame: [Float]) throws -> Float {
        fillAudio(with: frame)

        let input = try MLDictionaryFeatureProvider(dictionary: ["audio": audio, "h": h, "c": c])
        let output = try model.prediction(from: input)

        guard
            let probability = output.featureValue(for: "probability")?.multiArrayValue,
            let hOut = output.featureValue(for: "h_out")?.multiArrayValue,
            let cOut = output.featureValue(for: "c_out")?.multiArrayValue
        else {
            throw SileroError.invalidModelOutput
        }

        h = hOut
        c = cOut
        context = Array(frame.suffix(Self.contextSize))
        return probability[0].floatValue
    }

    func reset() throws {
        h = try Self.zeroState()
        c = try Self.zeroState()
        context = [Float](repeating: 0, count: Self.contextSize)
    }

    // MARK: - Private

    /// Writes the previous frame's last 64 samples, then this frame, into the model's input.
    private func fillAudio(with frame: [Float]) {
        #if arch(arm64)
        // Float16's MLShapedArrayScalar conformance requires macOS 15.
        audio.withUnsafeMutableBytes { bytes, _ in
            let values = bytes.bindMemory(to: Float16.self)
            for i in context.indices { values[i] = Float16(context[i]) }
            for i in frame.indices { values[Self.contextSize + i] = Float16(frame[i]) }
        }
        #else
        // Swift's Float16 is unavailable in the Intel slice of a universal build.
        for (index, sample) in (context + frame).enumerated() {
            audio[index] = NSNumber(value: sample)
        }
        #endif
    }

    private static func zeroState() throws -> MLMultiArray {
        let state = try MLMultiArray(shape: stateShape, dataType: .float16)
        state.withUnsafeMutableBytes { bytes, _ in
            _ = bytes.initializeMemory(as: UInt8.self, repeating: 0)
        }
        return state
    }
}

private enum SileroError: LocalizedError {
    case modelMissing, invalidModelOutput

    var errorDescription: String? {
        switch self {
        case .modelMissing: "The bundled Silero voice detector is missing."
        case .invalidModelOutput: "Silero could not classify the microphone audio."
        }
    }
}
