import AVFoundation

/// One input tap per microphone stream, independent of the lifetime of a
/// dictation. Start, stop and all callbacks run on the main thread.
@MainActor
final class RecordingEngine {
    private let engine = AVAudioEngine()
    private let inputDevices: InputDeviceManager
    private var deviceID: AudioDeviceID?
    var usesPreferredDevice: Bool { deviceID == inputDevices.getPreferredDevice()?.id }
    private let sampleRate: Double
    private let bufferSize: Int
    private var observer: NSObjectProtocol?
    private var worker: Task<Void, Never>?
    private var generation = 0

    var onFrame: (([Float], Float) -> Void)?
    var onInterruption: ((String) -> Void)?
    var onVolumeBuffer: ((AVAudioPCMBuffer) -> Void)?
    var onSpectrumBuffer: ((AVAudioPCMBuffer) -> Void)?
    var visualizing = false {
        didSet { if !visualizing { visualizationSamples.removeAll() } }
    }
    private var visualizationSamples: [Float] = []

    init(inputDevices: InputDeviceManager, sampleRate: Double, bufferSize: Int) {
        self.inputDevices = inputDevices
        self.sampleRate = sampleRate
        self.bufferSize = bufferSize
    }

    isolated deinit { stop() }

    func start() throws {
        guard worker == nil else { return }
        let input = engine.inputNode
        try selectMicrophone(on: input)
        let format = input.outputFormat(forBus: 0)
        guard format.sampleRate > 0, format.channelCount > 0 else {
            throw AudioCaptureError.unavailable
        }
        // During Bluetooth route changes the node can still report the old
        // format. Installing a tap with that sample rate can raise an exception.
        guard format.sampleRate == input.inputFormat(forBus: 0).sampleRate else {
            throw AudioCaptureError.deviceChanged
        }

        generation += 1
        let stream = generation
        let (buffers, output) = AsyncStream<TapBuffer>.makeStream(bufferingPolicy: .bufferingOldest(12))
        let interrupt: @Sendable (Error) -> Void = { [weak self] error in
            output.finish()
            DispatchQueue.main.async { [weak self] in
                guard let self, self.generation == stream, self.worker != nil else { return }
                self.stop()
                self.onInterruption?(error.localizedDescription)
            }
        }
        let enqueue: @Sendable (AVAudioPCMBuffer) -> Void = { copy in
            if case .dropped = output.yield(TapBuffer(buffer: copy)) {
                // A missing chunk invalidates all pending voice commands.
                interrupt(AudioCaptureError.backlog)
            }
        }

        let size = AVAudioFrameCount(ceil(Double(bufferSize) * format.sampleRate / sampleRate))
        try installTap(on: input, format: format, size: size, enqueue: enqueue)
        do {
            try engine.start()
        } catch {
            input.removeTap(onBus: 0)
            throw error
        }

        observer = NotificationCenter.default.addObserver(
            forName: .AVAudioEngineConfigurationChange, object: engine, queue: nil
        ) { _ in
            interrupt(AudioCaptureError.deviceChanged)
        }

        worker = Task.detached(priority: .userInitiated) { [weak self, sampleRate, bufferSize] in
            do {
                let converter = try AudioResampler(input: format, sampleRate: sampleRate)
                let detector = try SpeechPauseDetector()
                var chunker = SampleChunker(chunkSize: bufferSize)
                for await input in buffers {
                    guard !Task.isCancelled else { return }
                    let frames = try autoreleasepool {
                        let samples = try converter.convert(input.buffer)
                        return try chunker.process(samples: samples).map {
                            ($0, try detector.probability(of: $0))
                        }
                    }
                    // Await delivery so a slow main thread can't accumulate
                    // unbounded audio in the dispatch queue.
                    await self?.receive(frames)
                }
            } catch {
                if !Task.isCancelled { interrupt(error) }
            }
        }
    }

    func stop() {
        guard let worker else { return }
        self.worker = nil
        worker.cancel()
        if let observer { NotificationCenter.default.removeObserver(observer) }
        observer = nil
        engine.inputNode.removeTap(onBus: 0)
        engine.stop()
        visualizationSamples.removeAll()
    }

    private func receive(_ frames: [([Float], Float)]) {
        for (frame, probability) in frames {
            guard !Task.isCancelled else { return }
            onFrame?(frame, probability)
            guard visualizing, !Task.isCancelled else { continue }
            visualizationSamples += frame
            // The waveform FFT reads exactly 1024 samples. A single VAD
            // frame contains only 512, so feed both meters two at a time.
            guard visualizationSamples.count >= SoundwaveData.bufferSize else { continue }
            if let format = AVAudioFormat(standardFormatWithSampleRate: sampleRate, channels: 1),
               let buffer = AVAudioPCMBuffer(
                   pcmFormat: format, frameCapacity: AVAudioFrameCount(visualizationSamples.count)
               ) {
                buffer.frameLength = buffer.frameCapacity
                buffer.floatChannelData?[0].update(from: visualizationSamples, count: visualizationSamples.count)
                onVolumeBuffer?(buffer)
                onSpectrumBuffer?(buffer)
            }
            visualizationSamples.removeAll(keepingCapacity: true)
        }
    }

    private func selectMicrophone(on input: AVAudioInputNode) throws {
        guard var id = inputDevices.getPreferredDevice()?.id else { return }
        guard let unit = input.audioUnit,
              AudioUnitSetProperty(
                  unit, kAudioOutputUnitProperty_CurrentDevice, kAudioUnitScope_Global, 0,
                  &id, UInt32(MemoryLayout<AudioDeviceID>.size)
              ) == noErr
        else { throw AudioCaptureError.unavailable }
        deviceID = id
    }

    /// The tap owns the source memory. Only copy here, leaving conversion,
    /// frame cutting and model calls to the worker.
    private func installTap(
        on input: AVAudioInputNode, format: AVAudioFormat, size: AVAudioFrameCount,
        enqueue: @escaping @Sendable (AVAudioPCMBuffer) -> Void
    ) throws {
        #if compiler(>=6.4)
        if #available(macOS 27, *) {
            try input.installAudioTap(onBus: 0, bufferSize: size, format: format) { buffer, _ in
                enqueue(AVAudioPCMBuffer(copying: buffer))
            }
            return
        }
        #endif
        input.installTap(onBus: 0, bufferSize: size, format: format) { @Sendable buffer, _ in
            enqueue(buffer.copy() as! AVAudioPCMBuffer)
        }
    }
}

/// The tap passes exclusive ownership of its copy to a single worker.
private struct TapBuffer: @unchecked Sendable {
    let buffer: AVAudioPCMBuffer
}
