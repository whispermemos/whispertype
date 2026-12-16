import AppKit
import AVFoundation
import Combine

enum RecordingState {
    case idle, recording, transcribing
}

let SAMPLE_RATE: Double = 16000
let VAD_FRAME_SIZE = SileroModel.frameSize

/// The mic may stay open in .idle. Only a dictation owns the recording UI,
/// volume ducking, paragraph hotkey, transcript and eventual paste.
@MainActor
final class RecordingManager: ObservableObject {
    @Published private(set) var state: RecordingState = .idle {
        didSet { hotkeyManager.state = state }
    }
    @Published var isStartingParagraph = false
    @Published var lastError: String?
    @Published private(set) var mode: HandsFreeMode
    @Published private(set) var paused = false
    @Published private var inactiveStatus = "Off"
    @Published private(set) var listening = false
    @Published private(set) var warning: String?
    @Published private(set) var failed: Dictation?
    @Published private(set) var activations = 0
    @Published private(set) var finishes = 0
    @Published private(set) var cancellations = 0

    let soundwaveData = SoundwaveData()
    let spectrumData = SpectrumData()
    private let inputDeviceManager: InputDeviceManager
    private let historyManager: HistoryManager
    private let hotkeyManager = HotkeyManager()
    private let volume = SystemAudioVolumeController()
    private let preview = DictationPreview()
    private var engine: RecordingEngine?
    private var commands = VoiceCommands()
    private var session: Dictation?
    private var checkTask: Task<Void, Never>?
    private var finalTask: Task<Void, Never>?
    private var preparation: Task<Void, Never>?
    private var emptyCheck: Task<Void, Never>?
    private var observers: Set<AnyCancellable> = []
    private enum Suspension { case sleep, lock, inactive }
    private var suspensions: Set<Suspension> = []
    private var suspended: Bool { !suspensions.isEmpty }
    private var terminating = false
    private var quietFrames = 0
    private var routeRetries = 0

    init(inputDeviceManager: InputDeviceManager, historyManager: HistoryManager) {
        self.inputDeviceManager = inputDeviceManager
        self.historyManager = historyManager
        mode = HandsFreeMode(rawValue: UserDefaults.standard.string(forKey: UserDefaultsKeys.handsFreeMode) ?? "") ?? .off

        paused = UserDefaults.standard.bool(forKey: UserDefaultsKeys.handsFreePaused)
        hotkeyManager.onToggleRecording = { [weak self] in self?.toggleRecording() }
        hotkeyManager.onCancelRecording = { [weak self] in self?.discard() }
        hotkeyManager.onNewParagraph = { [weak self] in self?.startNewParagraph() }
        SoundEffectManager.shared.prepare()
    }

    // MARK: - Listener lifecycle

    var listenerStatus: String {
        guard listening else { return inactiveStatus }
        return state == .recording ? "Listening for “over” or “thanks”" : "Listening for “Okay, so”"
    }

    func launch() {
        let workspace = NSWorkspace.shared.notificationCenter
        let distributed = DistributedNotificationCenter.default()
        // A Mac can wake while still locked or switched to another user.
        func observe(_ center: NotificationCenter, _ name: Notification.Name,
                     _ reason: Suspension, _ inactive: Bool) {
            center.publisher(for: name)
                .receive(on: DispatchQueue.main)
                .sink { [weak self] _ in self?.suspend(reason, inactive: inactive) }
                .store(in: &observers)
        }
        observe(workspace, NSWorkspace.willSleepNotification, .sleep, true)
        observe(workspace, NSWorkspace.didWakeNotification, .sleep, false)
        observe(workspace, NSWorkspace.sessionDidResignActiveNotification, .inactive, true)
        observe(workspace, NSWorkspace.sessionDidBecomeActiveNotification, .inactive, false)
        observe(distributed, .init("com.apple.screenIsLocked"), .lock, true)
        observe(distributed, .init("com.apple.screenIsUnlocked"), .lock, false)

        inputDeviceManager.$preferredDeviceOrder.combineLatest(inputDeviceManager.$availableDevices)
            .debounce(for: .milliseconds(500), scheduler: DispatchQueue.main)
            .map { [inputDeviceManager] _ in inputDeviceManager.getPreferredDevice()?.uid }
            .removeDuplicates()
            .sink { [weak self] _ in
                guard let self, self.listening else { return }
                self.prepareListener()
            }
            .store(in: &observers)
        prepareListener()
    }

    func setMode(_ newMode: HandsFreeMode) {
        guard mode != newMode else { return }
        mode = newMode
        UserDefaults.standard.set(newMode.rawValue, forKey: UserDefaultsKeys.handsFreeMode)
        if failed?.usesVoiceCommands == true { failed = nil }
        setPaused(false)
    }

    func setPaused(_ value: Bool) {
        paused = value
        UserDefaults.standard.set(value, forKey: UserDefaultsKeys.handsFreePaused)
        preview.close()
        if session?.usesVoiceCommands == true { discard() }
        if state == .recording {
            // A shortcut dictation still owns the mic until it finishes.
            configureShortcutEndings()
        } else {
            closeMicrophone()
        }
        routeRetries = 0
        prepareListener()
    }

    private func suspend(_ reason: Suspension, inactive: Bool) {
        let wasSuspended = suspended
        if inactive { suspensions.insert(reason) } else { suspensions.remove(reason) }
        guard wasSuspended != suspended else { return }
        if suspended {
            preview.close()
            if state != .idle { discard() }
            closeMicrophone()
        }
        prepareListener()
    }

    func prepareToTerminate() {
        terminating = true
        if session?.voice == true { discard() }
        if state != .recording { closeMicrophone() }
    }

    private var wantsListener: Bool {
        mode != .off && !paused && !suspended && !terminating &&
            UserDefaults.standard.bool(forKey: UserDefaultsKeys.hasSetup)
    }

    private func prepareListener(afterDelay: Bool = false) {
        guard wantsListener else {
            inactiveStatus = mode == .off ? "Off" : "Paused"
            return
        }
        guard state == .idle else { return }
        // A microphone preference change during dictation takes effect here
        // when we return to idle, without interrupting the recording.
        if let engine {
            guard !engine.usesPreferredDevice else { return }
            closeMicrophone()
        }
        preparation?.cancel()
        inactiveStatus = afterDelay ? "Reconnecting microphone…" : "Preparing Nano…"
        preparation = Task { [weak self] in
            do {
                if afterDelay { try await Task.sleep(for: .seconds(1)) }
                try await LocalCohere.shared.warmUp()
                try Task.checkCancellation()
                guard let self, self.wantsListener, self.state == .idle else { return }
                try self.openMicrophone()
                self.listening = true
            } catch {
                guard !Task.isCancelled, let self else { return }
                self.pauseAfterError(error.localizedDescription)
            }
        }
    }

    private func pauseAfterError(_ message: String) {
        paused = true
        if state == .recording, session?.voice == false {
            // Keep recording so the user can still finish with the shortcut.
            configureShortcutEndings()
        } else {
            closeMicrophone()
        }
        inactiveStatus = message
    }

    private func openMicrophone() throws {
        guard engine == nil else { return }
        guard AVCaptureDevice.authorizationStatus(for: .audio) == .authorized else {
            throw RecordingError("Allow microphone access in System Settings → Privacy & Security.")
        }
        let input = RecordingEngine(inputDevices: inputDeviceManager, sampleRate: SAMPLE_RATE, bufferSize: VAD_FRAME_SIZE)
        switch SoundwaveStyle.current {
        case .waves: input.onVolumeBuffer = { [weak self] in self?.soundwaveData.setBuffer($0) }
        case .bars: input.onSpectrumBuffer = { [spectrumData] in spectrumData.process($0) }
        }
        input.onFrame = { [weak self] in self?.receive($0, probability: $1) }
        input.onInterruption = { [weak self] message in self?.interrupted(message) }
        try input.start()
        engine = input
    }

    private func closeMicrophone() {
        preparation?.cancel()
        checkTask?.cancel()
        engine?.stop()
        engine = nil
        commands.reset()
        quietFrames = 0
        listening = false
    }

    private func interrupted(_ message: String) {
        closeMicrophone()
        if state == .recording {
            discard()
            reportError("Recording interrupted. Nothing was pasted. \(message)")
        } else if wantsListener {
            routeRetries += 1
            if routeRetries <= 3 {
                prepareListener(afterDelay: true)
            } else {
                pauseAfterError(message)
            }
        }
    }

    // MARK: - Capture

    private func receive(_ frame: [Float], probability: Float) {
        quietFrames = probability < 0.35 ? quietFrames + 1 : 0
        if quietFrames == 94 { routeRetries = 0 }
        if state == .recording, let session {
            session.append(frame, probability: probability)
        } else if state != .idle || !listening { return }

        let events = commands.push(frame, probability: probability)
        handle(events)
        if state == .recording, let session, session.voice { checkInactivity(session) }
    }

    private func handle(_ events: [VoiceCommands.Event]) {
        for event in events {
            switch event {
            case .check(let id, let samples):
                checkTask?.cancel()
                checkTask = Task(priority: .high) { [weak self] in
                    do {
                        let text = try await LocalCohere.shared.recognize(samples)
                        guard !Task.isCancelled, let self else { return }
                        let events = self.commands.resolve(id, transcript: text)
                        self.handle(events)
                    } catch {
                        guard !Task.isCancelled, let self else { return }
                        if self.session?.voice == true { self.discard() }
                        self.pauseAfterError(error.localizedDescription)
                    }
                }
            case .wake(let samples):
                guard state == .idle, wantsListener else { return }
                activations += 1
                begin(opening: samples)
            case .candidate(let id):
                session?.prepareFinish(id: id)
            case .resume:
                session?.invalidateCandidate()
            case .finish(let id):
                finishes += 1
                finalize(candidate: id, ending: commands.ending)
            case .cancel:
                discard()
            }
        }
    }

    private func checkInactivity(_ active: Dictation) {
        if quietFrames == 0 {
            emptyCheck?.cancel()
            if warning != nil { warning = nil }
        } else if quietFrames == 157 && active.isOpening {
            // Five seconds after a bare “Okay, so”, close accidental activations.
            emptyCheck = Task { [weak self] in
                guard await active.isEmptyWake(), !Task.isCancelled,
                      let self, self.session === active, self.state == .recording else { return }
                self.discard()
            }
        } else if quietFrames == 781 {
            warning = "Pausing in 5 seconds"
        } else if quietFrames >= 938 {
            finalize(draft: "Paused after 30 seconds of silence")
        }
    }

    // MARK: - Session lifecycle

    private func toggleRecording() {
        switch state {
        case .idle: startRecording()
        case .recording: stopRecording()
        case .transcribing: discard()
        }
    }

    func startRecording() {
        guard state == .idle, !terminating, !suspended,
              UserDefaults.standard.bool(forKey: UserDefaultsKeys.hasSetup) else { return }
        preparation?.cancel()
        do {
            try openMicrophone()
            configureShortcutEndings()
            begin(opening: nil)
        } catch { reportError(error.localizedDescription) }
    }

    private func configureShortcutEndings() {
        checkTask?.cancel()
        session?.invalidateCandidate()
        listening = wantsListener
        commands.startShortcut(detectEndings: listening)
    }

    private func begin(opening: [Float]?) {
        preview.close()
        let language = selectedLanguage
        let active = Dictation(voice: opening != nil) { samples in
            try await LocalCohere.shared.transcribe(samples: samples, language: language)
        }
        session = active
        if let opening {
            active.append(opening, probability: 1)
        } else {
            SoundEffectManager.shared.playStartSound()
        }
        state = .recording
        engine?.visualizing = true
        spectrumData.reset()
        globalWindowManager.showRecordingWindow()
        if UserDefaults.standard.bool(forKey: UserDefaultsKeys.lowerSystemVolumeWhileRecording) {
            volume.lowerSystemVolumeForRecording()
        }
    }

    private func startNewParagraph() {
        guard state == .recording else { return }
        session?.paragraph()
        isStartingParagraph = true
        SoundEffectManager.shared.playNewlineSound()
    }

    private func endCapture() {
        emptyCheck?.cancel()
        checkTask?.cancel()
        commands.reset()
        engine?.visualizing = false
        volume.restoreSystemVolume()
        warning = nil
        if !listening || !wantsListener { closeMicrophone() }
        if session?.voice == false { SoundEffectManager.shared.playEndSound() }
    }

    func stopRecording() {
        guard state == .recording else { return }
        finalize()
    }

    private func finalize(candidate: Int? = nil, ending: String? = nil, draft: String? = nil) {
        guard state == .recording, let active = session else { return }
        endCapture()
        state = .transcribing
        active.finish(candidate: candidate, ending: ending)
        process(active, draft: draft)
    }

    private func discard() {
        if state == .recording { endCapture() }
        if session?.voice == true { cancellations += 1 }
        finalTask?.cancel()
        session?.cancel()
        setIdle()
    }

    private func setIdle() {
        session = nil
        finalTask = nil
        state = .idle
        globalWindowManager.hideRecordingWindow()
        commands.reset(quietFrames: quietFrames)
        prepareListener()
    }

    // MARK: - Results and retries

    private var selectedLanguage: String {
        UserDefaults.standard.string(forKey: UserDefaultsKeys.selectedLanguageCode) ?? "auto"
    }

    private func process(_ active: Dictation, retry: Bool = false, draft: String? = nil) {
        finalTask = Task { [weak self] in
            do {
                let text = try await active.transcript(retry: retry)
                guard let self, !Task.isCancelled, self.session === active else { return }
                self.deliver(text, active: active, retry: retry, draft: draft)
                self.setIdle()
            } catch {
                guard let self, !Task.isCancelled, self.session === active else { return }
                self.failed = active
                self.setIdle()
                self.reportError("You can retry this recording in Settings → History until you quit. \(error.localizedDescription)")
            }
        }
    }

    private func deliver(_ raw: String, active: Dictation, retry: Bool, draft: String?) {
        guard !raw.isEmpty else { return }
        var text = raw
        if active.usesVoiceCommands {
            switch mode.output(raw, removeWake: active.voice, ending: active.ending, draft: draft, retry: retry) {
            case .discard:
                return
            case .review(let body, let title):
                preview.show(body, title: title)
                return
            case .commit(let body):
                text = body
            }
        }
        historyManager.setEntry(HistoryEntry(
            sessionId: active.id, blockCount: max(0, active.blockCount - 1),
            transcription: text, state: .success, timestamp: Date(), duration: active.duration))
        copyAndInsert(text, action: .dictation(voice: active.voice, retry: retry))
    }

    private func reportError(_ message: String) {
        lastError = message
        globalAppDelegate?.activateAfterError()
    }

    func forgetFailedRecording() { failed = nil }

    func retryFailedRecording() {
        guard state == .idle, let failed else { return }
        startRetry()
        self.failed = nil
        session = failed
        process(failed, retry: true)
    }

    private func startRetry() {
        preparation?.cancel()
        checkTask?.cancel()
        commands.reset()
        state = .transcribing
        globalWindowManager.showRecordingWindow()
    }

    /// Older versions wrote one AAC per block, indexed from zero.
    func retryRecording(_ entry: HistoryEntry) {
        guard state == .idle, entry.state == .failed, entry.blockCount >= 0 else { return }
        let sessionId = entry.sessionId
        let lastBlockIndex = entry.blockCount
        startRetry()
        let language = selectedLanguage
        finalTask = Task { [weak self] in
            let store = TranscriptStore()
            do {
                for index in 0...lastBlockIndex {
                    let url = createAudioURL(sessionId, index)
                    let text = try await LocalCohere.shared.transcribe(audioURL: url, language: language)
                    try Task.checkCancellation()
                    store.addTranscript(number: index, transcript: text, overlap: index > 0)
                }
                guard let self, !Task.isCancelled else { return }
                let text = store.getText()
                self.historyManager.setEntry(HistoryEntry(
                    sessionId: sessionId, blockCount: lastBlockIndex, transcription: text,
                    state: .success, timestamp: Date(), duration: entry.duration))
                copyAndInsert(text, action: .copy)
                self.setIdle()
            } catch {
                guard let self, !Task.isCancelled else { return }
                self.setIdle()
                self.reportError(error.localizedDescription)
            }
        }
    }
}

private struct RecordingError: LocalizedError {
    var errorDescription: String?
    init(_ message: String) { errorDescription = message }
}
