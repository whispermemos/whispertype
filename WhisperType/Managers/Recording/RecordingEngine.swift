import AVFoundation
import OSLog

/// One input tap per microphone stream, independent of the lifetime of a
/// dictation. Start, stop and all callbacks run on the main thread.
@MainActor
final class RecordingEngine {
    private static let log = Logger(subsystem: "com.whispermemos.WhisperType", category: "Microphone")
    private let engine = AVAudioEngine()
    private let inputDevices: InputDeviceManager
    private var deviceID: AudioDeviceID?
    var usesPreferredDevice: Bool { deviceID == inputDevices.getPreferredDevice()?.id }
    private let sampleRate: Double
    private let bufferSize: Int
    private var observer: NSObjectProtocol?
    private var worker: Task<Void, Never>?
    private var frameCheck: Task<Void, Never>?
    private var framesSinceCheck = 0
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
                Self.log.error("Interrupting microphone: \(error.localizedDescription, privacy: .public)")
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

        let route = inputConfiguration()
        Self.log.notice("Started input \(route.device ?? 0), \(route.sampleRate) Hz, \(route.channels) channels")
        observer = NotificationCenter.default.addObserver(
            forName: .AVAudioEngineConfigurationChange, object: engine, queue: nil
        ) { [weak self] _ in
            // Return from the audio notification before querying the engine.
            DispatchQueue.main.async { [weak self] in
                guard let self, self.generation == stream, self.worker != nil else { return }
                let running = self.engine.isRunning
                let current = self.inputConfiguration()
                Self.log.notice("Configuration notification: running=\(running), input \(current.device ?? 0), \(current.sampleRate) Hz, \(current.channels) channels")
                guard route.canContinue(running: running, current: current) else {
                    interrupt(AudioCaptureError.deviceChanged)
                    return
                }
                self.checkFrameDelivery(interrupt: interrupt)
            }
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
        checkFrameDelivery(interrupt: interrupt)
    }

    func stop() {
        guard let worker else { return }
        self.worker = nil
        worker.cancel()
        frameCheck?.cancel()
        frameCheck = nil
        if let observer { NotificationCenter.default.removeObserver(observer) }
        observer = nil
        engine.inputNode.removeTap(onBus: 0)
        engine.stop()
        visualizationSamples.removeAll()
    }

    // A disconnected tap can leave the engine marked as running. Confirm
    // progress after startup and route notifications, even during silence.
    private func checkFrameDelivery(interrupt: @escaping @Sendable (Error) -> Void) {
        guard frameCheck == nil || framesSinceCheck > 0 else { return }
        frameCheck?.cancel()
        framesSinceCheck = 0
        frameCheck = Task { [weak self] in
            try? await Task.sleep(for: .seconds(2))
            guard !Task.isCancelled, let self else { return }
            self.frameCheck = nil
            let count = self.framesSinceCheck
            Self.log.notice("Delivered \(count) audio frames in two seconds")
            if count == 0 { interrupt(AudioCaptureError.unavailable) }
        }
    }

    private func receive(_ frames: [([Float], Float)]) {
        guard !Task.isCancelled else { return }
        if frameCheck != nil { framesSinceCheck += frames.count }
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

    private func inputConfiguration() -> AudioInputConfiguration {
        let input = engine.inputNode
        let format = input.inputFormat(forBus: 0)
        return AudioInputConfiguration(device: currentDevice(on: input), sampleRate: format.sampleRate,
                                       channels: format.channelCount)
    }

    private func currentDevice(on input: AVAudioInputNode) -> AudioDeviceID? {
        var id = AudioDeviceID(kAudioObjectUnknown)
        var size = UInt32(MemoryLayout.size(ofValue: id))
        guard let unit = input.audioUnit,
              AudioUnitGetProperty(unit, kAudioOutputUnitProperty_CurrentDevice, kAudioUnitScope_Global,
                                   0, &id, &size) == noErr, id != kAudioObjectUnknown else { return nil }
        return id
    }

    private func selectMicrophone(on input: AVAudioInputNode) throws {
        guard var id = inputDevices.getPreferredDevice()?.id else { return }
        deviceID = id
        guard currentDevice(on: input) != id else { return }
        guard let unit = input.audioUnit,
              AudioUnitSetProperty(
                  unit, kAudioOutputUnitProperty_CurrentDevice, kAudioUnitScope_Global, 0,
                  &id, UInt32(MemoryLayout<AudioDeviceID>.size)
              ) == noErr
        else { throw AudioCaptureError.unavailable }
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
