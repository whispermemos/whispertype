//
//  HotkeyManager.swift
//  WhisperType
//
//  Created by Vojtech Rinik on 17/02/2025.
//

import Foundation
import HotKey
import KeyboardShortcuts

class HotkeyManager {
    private var escHotkey: HotKey
    private var returnHotkey: HotKey

    private var manualParagraphsObserver: NSKeyValueObservation?

    var onToggleRecording: (() -> Void)?
    var onCancelRecording: (() -> Void)?
    var onNewParagraph: (() -> Void)?

    var state: RecordingState = .idle {
        didSet { update() }
    }

    init() {
        escHotkey = HotKey(key: .escape, modifiers: [])
        returnHotkey = HotKey(key: .return, modifiers: [])

        escHotkey.keyDownHandler = { [weak self] in
            self?.onCancelRecording?()
        }

        returnHotkey.keyDownHandler = { [weak self] in
            self?.onNewParagraph?()
        }

        KeyboardShortcuts.onKeyDown(for: .toggleRecording) { [weak self] in
            self?.onToggleRecording?()
        }

        manualParagraphsObserver = UserDefaults.standard.observe(
            \.manualParagraphs, options: [.new]
        ) { [weak self] _, change in
            self?.update()
        }

        update()
    }

    private func update() {
        // Escape can cancel a pending result. Return belongs to the foreground
        // app again as soon as the microphone stops capturing the dictation.
        let pauseEscape = state == .idle
        let pauseReturn = state != .recording || !UserDefaults.standard.manualParagraphs
        if escHotkey.isPaused != pauseEscape { escHotkey.isPaused = pauseEscape }
        if returnHotkey.isPaused != pauseReturn { returnHotkey.isPaused = pauseReturn }
    }
}
