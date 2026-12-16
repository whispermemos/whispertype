import AVFoundation
import XCTest
@testable import WhisperType

final class AudioCaptureTests: XCTestCase {
    func testStartupNotificationKeepsAnUnchangedRunningMicrophone() {
        let route = AudioInputConfiguration(device: 97, sampleRate: 48_000, channels: 1)
        XCTAssertTrue(route.canContinue(running: true, current: route))
        XCTAssertFalse(route.canContinue(running: false, current: route))
    }

    func testRunningEngineCannotKeepAChangedOrUnavailableInput() {
        let route = AudioInputConfiguration(device: 97, sampleRate: 48_000, channels: 1)
        for current in [
            AudioInputConfiguration(device: 98, sampleRate: 48_000, channels: 1),
            AudioInputConfiguration(device: 97, sampleRate: 44_100, channels: 1),
            AudioInputConfiguration(device: 97, sampleRate: 48_000, channels: 2),
            AudioInputConfiguration(device: nil, sampleRate: 48_000, channels: 1)
        ] {
            XCTAssertFalse(route.canContinue(running: true, current: current))
        }
    }

    func testFramesRemainContinuousAcrossIrregularTapBuffers() {
        var chunker = SampleChunker(chunkSize: 512)
        let samples = (0..<2_048).map(Float.init)
        var frames: [[Float]] = []
        for range in [0..<37, 37..<510, 510..<1_607, 1_607..<2_048] {
            frames += chunker.process(samples: Array(samples[range]))
        }
        XCTAssertEqual(frames.map(\.count), [512, 512, 512, 512])
        XCTAssertEqual(frames.flatMap { $0 }, samples)
    }

    func testResamplingInChunksMatchesOnePass() throws {
        for rate in [16_000.0, 44_100, 48_000] {
            let format = try XCTUnwrap(AVAudioFormat(standardFormatWithSampleRate: rate, channels: 1))
            let samples = (0..<Int(rate)).map { Float(sin(2 * Double.pi * 440 * Double($0) / rate)) }

            func resample(chunkSize: Int) throws -> [Float] {
                let converter = try AudioResampler(input: format, sampleRate: 16_000)
                var result: [Float] = []
                for i in stride(from: 0, to: samples.count, by: chunkSize) {
                    let chunk = Array(samples[i..<min(i + chunkSize, samples.count)])
                    let buffer = try XCTUnwrap(AVAudioPCMBuffer(
                        pcmFormat: format, frameCapacity: AVAudioFrameCount(chunk.count)
                    ))
                    buffer.frameLength = buffer.frameCapacity
                    buffer.floatChannelData![0].update(from: chunk, count: chunk.count)
                    result += try converter.convert(buffer)
                }
                return result
            }

            let continuous = try resample(chunkSize: samples.count)
            let fragmented = try resample(chunkSize: 1_337)
            // Core Audio retains a few filter samples for the next input.
            XCTAssertEqual(continuous.count, 16_000, accuracy: 32)
            XCTAssertEqual(fragmented.count, continuous.count)
            let difference = zip(fragmented, continuous).map { abs($0 - $1) }.max() ?? 0
            XCTAssertLessThan(difference, 0.0001)
        }
    }

    func testFormatChangeInvalidatesStream() throws {
        let first = try XCTUnwrap(AVAudioFormat(standardFormatWithSampleRate: 48_000, channels: 1))
        let second = try XCTUnwrap(AVAudioFormat(standardFormatWithSampleRate: 44_100, channels: 1))
        let converter = try AudioResampler(input: first, sampleRate: 16_000)
        let buffer = try XCTUnwrap(AVAudioPCMBuffer(pcmFormat: second, frameCapacity: 512))
        XCTAssertThrowsError(try converter.convert(buffer)) { error in
            XCTAssertEqual(error as? AudioCaptureError, .deviceChanged)
        }
    }

    func testBundledSileroResetsItsStateAfterThreeSecondsWithoutSpeech() throws {
        let vad = try SpeechPauseDetector()
        let silence = [Float](repeating: 0, count: 512)
        let probabilities = try (0...188).map { _ in try vad.probability(of: silence) }
        XCTAssertTrue(probabilities.allSatisfy { $0 < 0.35 })
        XCTAssertEqual(probabilities[94], probabilities[0], accuracy: 0.0001)
        XCTAssertEqual(probabilities[188], probabilities[0], accuracy: 0.0001)
    }
}
