//
//  Audio.swift
//  WhisperType
//
//  Created by Vojtech Rinik on 01/01/2025.
//

import AVFoundation

/// Core Audio can announce a configuration change when a selected input
/// finishes starting. Only invalidate the tap if its route actually changed.
struct AudioInputConfiguration: Equatable {
    let device: AudioDeviceID?
    let sampleRate: Double
    let channels: AVAudioChannelCount

    func canContinue(running: Bool, current: Self) -> Bool {
        running && device != nil && self == current
    }
}

/// A single converter carries its filter state across the entire microphone
/// stream. Like Whisper Memos Recorder V2, hand over each buffer once and
/// drain any remaining output before advancing to the next buffer.
final class AudioResampler {
    private let converter: AVAudioConverter

    init(input: AVAudioFormat, sampleRate: Double) throws {
        guard let output = AVAudioFormat(standardFormatWithSampleRate: sampleRate, channels: 1),
              let converter = AVAudioConverter(from: input, to: output)
        else { throw AudioCaptureError.conversion }
        self.converter = converter
    }

    func convert(_ buffer: AVAudioPCMBuffer) throws -> [Float] {
        guard buffer.format == converter.inputFormat else { throw AudioCaptureError.deviceChanged }
        guard buffer.frameLength > 0 else { return [] }
        let ratio = converter.outputFormat.sampleRate / buffer.format.sampleRate
        let capacity = AVAudioFrameCount(ceil(Double(buffer.frameLength) * ratio))
        guard let output = AVAudioPCMBuffer(pcmFormat: converter.outputFormat, frameCapacity: capacity),
              let channel = output.floatChannelData?[0]
        else { throw AudioCaptureError.conversion }

        var samples: [Float] = []
        var consumed = false
        var status = AVAudioConverterOutputStatus.haveData
        while status == .haveData {
            var error: NSError?
            status = converter.convert(to: output, error: &error) { _, flag in
                guard !consumed else {
                    flag.pointee = .noDataNow
                    return nil
                }
                consumed = true
                flag.pointee = .haveData
                return buffer
            }
            guard status != .error else { throw error ?? AudioCaptureError.conversion }
            samples += UnsafeBufferPointer(start: channel, count: Int(output.frameLength))
        }
        return samples
    }
}

enum AudioCaptureError: LocalizedError {
    case unavailable, deviceChanged, conversion, backlog

    var errorDescription: String? {
        switch self {
        case .unavailable: return "The selected microphone is unavailable. Check your audio input."
        case .deviceChanged: return "The microphone input changed."
        case .conversion: return "Couldn’t convert the microphone input to 16 kHz."
        case .backlog: return "Microphone processing fell behind."
        }
    }
}

func createAudioURL(_ basename: String, _ counter: Int, compressed: Bool = true) -> URL {
    let documentsPath = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[
        0]
    let ext = compressed ? "m4a" : "wav"
    return documentsPath.appendingPathComponent(
        "\(basename)_\(counter).\(ext)")
}
