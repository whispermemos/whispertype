import AVFoundation
import Combine

/// RecordingEngine delivers visualization buffers on the main actor. Only
/// the bars subscribe to these updates, so the rest of the window stays idle.
@MainActor
final class SpectrumData {
    private var analyzer = AudioSpectrumAnalyzer()
    @Published private(set) var magnitudes: [Float]?

    func process(_ buffer: AVAudioPCMBuffer) {
        guard let analyzer, let channel = buffer.floatChannelData?[0] else { return }
        let samples = Array(UnsafeBufferPointer(start: channel, count: Int(buffer.frameLength)))
        magnitudes = analyzer.analyze(samples: samples, sampleRate: buffer.format.sampleRate)
    }

    /// Clear the previous recording's levels and adaptive noise floor.
    func reset() {
        analyzer = AudioSpectrumAnalyzer()
        magnitudes = nil
    }
}
