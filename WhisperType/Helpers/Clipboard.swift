//
//  Clipboard.swift
//  WhisperType
//
//  Created by Vojtech Rinik on 26/12/2024.
//

import AppKit
import Carbon

/// Represents saved clipboard content that can be restored later
private struct SavedClipboardContent {
    let items: [NSPasteboardItem]
    
    init?(from pasteboard: NSPasteboard) {
        guard let pasteboardItems = pasteboard.pasteboardItems, !pasteboardItems.isEmpty else {
            return nil
        }
        
        // Create copies of all pasteboard items with their data
        var copiedItems: [NSPasteboardItem] = []
        for item in pasteboardItems {
            let newItem = NSPasteboardItem()
            for type in item.types {
                if let data = item.data(forType: type) {
                    newItem.setData(data, forType: type)
                }
            }
            copiedItems.append(newItem)
        }
        
        self.items = copiedItems
    }
    
    func restore(to pasteboard: NSPasteboard) {
        pasteboard.clearContents()
        pasteboard.writeObjects(items)
    }
}

enum ClipboardAction {
    case copy, paste, pasteAndReturn

    static func dictation(
        voice: Bool, retry: Bool, defaults: UserDefaults = .standard,
        canPaste: Bool = CGPreflightPostEventAccess()
    ) -> Self {
        // When Accessibility was skipped or revoked, keep the text available
        // for manual paste instead of restoring the old clipboard.
        guard canPaste, !retry, defaults.bool(forKey: UserDefaultsKeys.autoPasteText) else { return .copy }
        let returnKey = voice ? UserDefaultsKeys.handsFreeReturnAfterPaste : UserDefaultsKeys.wantsReturnAfterPaste
        return defaults.bool(forKey: returnKey) ? .pasteAndReturn : .paste
    }
}

@MainActor
func copyAndInsert(_ text: String, action: ClipboardAction) {
    guard !text.isEmpty else { return }
    let willPaste = action != .copy
    let pasteboard = NSPasteboard.general
    let savedClipboard = willPaste ? SavedClipboardContent(from: pasteboard) : nil
    pasteboard.clearContents()
    guard pasteboard.setString(text, forType: .string) else {
        savedClipboard?.restore(to: pasteboard)
        return
    }
    let changeCount = pasteboard.changeCount

    guard willPaste else { return }

    let commandKeyDown = CGEventFlags(rawValue: CGEventFlags.maskCommand.rawValue)

    // Create 'v' key events (down and up), using whichever key types 'v'
    // in the current keyboard layout (e.g. Dvorak, AdnW)
    let vKeyCode = keyCode(for: "v") ?? CGKeyCode(kVK_ANSI_V)
    guard let keyDown = CGEvent(keyboardEventSource: nil, virtualKey: vKeyCode, keyDown: true)
    else { return }
    guard let keyUp = CGEvent(keyboardEventSource: nil, virtualKey: vKeyCode, keyDown: false) else {
        return
    }

    // Add Command modifier to both events
    keyDown.flags = commandKeyDown
    keyUp.flags = commandKeyDown

    // Custom editors may accept Command-V without exposing an Accessibility text field.
    let submitPID = action == .pasteAndReturn ? NSWorkspace.shared.frontmostApplication?.processIdentifier : nil
    keyDown.post(tap: .cghidEventTap)
    keyUp.post(tap: .cghidEventTap)

    // Optionally press Return to submit, e.g. send a message in a terminal or chat.
    // Wait briefly so the target app finishes handling the paste first.
    if let submitPID {
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) {
            guard NSWorkspace.shared.frontmostApplication?.processIdentifier == submitPID,
                  pasteboard.changeCount == changeCount else { return }
            pressReturn()
        }
    }

    // Restore clipboard contents after a short delay to ensure paste completes
    // (unless user wants to keep transcription in clipboard)
    let keepTranscriptionInClipboard = UserDefaults.standard.bool(forKey: UserDefaultsKeys.keepTranscriptionInClipboard)
    if !keepTranscriptionInClipboard {
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) {
            guard pasteboard.changeCount == changeCount else { return }
            if let savedClipboard {
                savedClipboard.restore(to: pasteboard)
            } else {
                pasteboard.clearContents()
            }
        }
    }
}

/// Sends a plain Return. Modifiers are cleared explicitly, otherwise macOS can attach a
/// leftover Command from the simulated Cmd-V (or a key still held from the shortcut),
/// and apps like Rex treat modifier+Return as a shortcut (e.g. split pane).
private func pressReturn() {
    let returnKeyCode = CGKeyCode(kVK_Return)
    for isKeyDown in [true, false] {
        guard let event = CGEvent(keyboardEventSource: nil, virtualKey: returnKeyCode, keyDown: isKeyDown)
        else { return }
        event.flags = []
        event.post(tap: .cghidEventTap)
    }
}

/// Finds the virtual keycode that produces `character` in the current keyboard layout.
/// Checks with the Command modifier held first, since layouts like "Dvorak - QWERTY ⌘"
/// map keys differently while Command is pressed.
private func keyCode(for character: Character) -> CGKeyCode? {
    let source = TISCopyCurrentKeyboardLayoutInputSource()?.takeRetainedValue()
    let layoutSource: TISInputSource?
    if let source, TISGetInputSourceProperty(source, kTISPropertyUnicodeKeyLayoutData) != nil {
        layoutSource = source
    } else {
        layoutSource = TISCopyCurrentASCIICapableKeyboardLayoutInputSource()?.takeRetainedValue()
    }

    guard let layoutSource,
        let layoutDataPointer = TISGetInputSourceProperty(layoutSource, kTISPropertyUnicodeKeyLayoutData)
    else {
        return nil
    }

    let layoutData = Unmanaged<CFData>.fromOpaque(layoutDataPointer).takeUnretainedValue() as Data
    let target = String(character)

    return layoutData.withUnsafeBytes { rawBuffer -> CGKeyCode? in
        guard let layout = rawBuffer.bindMemory(to: UCKeyboardLayout.self).baseAddress else {
            return nil
        }

        let modifierStates: [UInt32] = [UInt32((cmdKey >> 8) & 0xFF), 0]
        for modifierState in modifierStates {
            for code in 0..<128 {
                var deadKeyState: UInt32 = 0
                var chars = [UniChar](repeating: 0, count: 4)
                var length = 0
                let status = UCKeyTranslate(
                    layout,
                    UInt16(code),
                    UInt16(kUCKeyActionDown),
                    modifierState,
                    UInt32(LMGetKbdType()),
                    OptionBits(kUCKeyTranslateNoDeadKeysMask),
                    &deadKeyState,
                    chars.count,
                    &length,
                    &chars
                )
                if status == noErr, length > 0,
                    String(utf16CodeUnits: chars, count: length).lowercased() == target
                {
                    return CGKeyCode(code)
                }
            }
        }
        return nil
    }
}
