import Foundation
import Testing
@testable import WhisperType

struct HandsFreeModeTests {
    private let raw = "Okay, so move it to Friday, thanks."
    private let ending = "thanks"

    @Test func insertDoesNotRequireAnAccessibilityTextField() {
        let output = HandsFreeMode.insert.output(raw, ending: ending)
        #expect(output == .commit("Move it to Friday."))
    }

    @Test func previewNeverCommits() {
        let output = HandsFreeMode.preview.output(raw, ending: ending)
        #expect(output == .review("Move it to Friday.", title: "Hands-free preview"))
    }

    @Test func spokenShortcutFinishOnlyTrimsTheEnding() {
        let mode = HandsFreeMode.insert
        #expect(mode.output("Can you call, over?", removeWake: false, ending: "over") == .commit("Can you call?"))
        #expect(mode.output(raw, removeWake: false, ending: ending) == .commit("Okay, so move it to Friday."))
        #expect(mode.output("Over.", removeWake: false, ending: "over") == .discard)
        #expect(mode.output("Send it.", removeWake: false, ending: "over") ==
            .review("Send it.", title: "Check voice commands"))
        #expect(HandsFreeMode.preview.output("Send it, thanks.", removeWake: false, ending: ending) ==
            .review("Send it.", title: "Hands-free preview"))
    }

    @Test func emptyOrDisabledDictationDoesNothing() {
        #expect(HandsFreeMode.off.output(raw, ending: ending) == .discard)
        #expect(HandsFreeMode.insert.output("Okay, so. Thanks.", ending: ending) == .discard)
    }

    @Test func unclearCommandsTimeoutAndRetryOnlyShowDrafts() {
        let mode = HandsFreeMode.insert
        for output in [
            mode.output("Move it to Friday.", ending: ending),
            mode.output(raw, ending: "over"),
            mode.output(raw, ending: ending, retry: true),
            mode.output(raw, ending: nil, draft: "Timeout"),
        ] {
            guard case .review = output else {
                Issue.record("Expected a draft, got \(output)")
                continue
            }
        }
    }

    @Test func returnRequiresOptInForEachInputMethodAndAnAutomaticPaste() throws {
        let suite = "WhisperTypeTests.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        func action(voice: Bool, retry: Bool = false, canPaste: Bool = true) -> ClipboardAction {
            .dictation(voice: voice, retry: retry, defaults: defaults, canPaste: canPaste)
        }

        defaults.set(true, forKey: UserDefaultsKeys.autoPasteText)
        defaults.set(true, forKey: UserDefaultsKeys.wantsReturnAfterPaste)
        #expect(action(voice: false) == .pasteAndReturn)
        #expect(action(voice: true) == .paste)
        #expect(action(voice: false, canPaste: false) == .copy)
        #expect(action(voice: true, canPaste: false) == .copy)

        defaults.set(false, forKey: UserDefaultsKeys.wantsReturnAfterPaste)
        defaults.set(true, forKey: UserDefaultsKeys.handsFreeReturnAfterPaste)
        #expect(action(voice: false) == .paste)
        #expect(action(voice: true) == .pasteAndReturn)
        #expect(action(voice: true, retry: true) == .copy)
        #expect(action(voice: false, retry: true) == .copy)

        defaults.set(false, forKey: UserDefaultsKeys.autoPasteText)
        #expect(action(voice: true) == .copy)
        #expect(action(voice: false) == .copy)
    }
}
