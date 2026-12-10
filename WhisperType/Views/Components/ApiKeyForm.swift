import AppKit
import SwiftUI

/*
 * Model picker plus API key field, shared by onboarding (ApiKeyStepView) and Settings (ApiKeyPreferencesView).
 * ApiKeyFormState keeps a key for every backend, so switching the picker shows that backend's own key
 * and saving stores all of them. Onboarding saves on Continue; Settings saves on every change. The key field is a plain, visible, multi-line text area that wraps
 * on any character, because API keys are long and have no spaces. The local model needs no key, so it shows
 * its download status instead (LocalCohereStatusView.swift), and saving starts the download.
 */

struct ApiKeyFormState {
    var backend = TranscriptionBackend.selected
    var keys: [TranscriptionBackend: String] = Dictionary(
        uniqueKeysWithValues: TranscriptionBackend.allCases.map { ($0, $0.apiKey ?? "") })

    var selectedKey: String {
        get { keys[backend] ?? "" }
        set { keys[backend] = newValue }
    }

    var isComplete: Bool {
        !backend.needsApiKey || !trimmed(selectedKey).isEmpty
    }

    func save() {
        TranscriptionBackend.selected = backend
        for (backend, key) in keys {
            backend.saveApiKey(trimmed(key))
        }
        if backend == .localCohere {
            LocalCohere.shared.preload()
        }
    }

    private func trimmed(_ key: String) -> String {
        key.trimmingCharacters(in: .whitespacesAndNewlines)
    }
}

struct ApiKeyForm: View {
    @Binding var state: ApiKeyFormState

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Picker("Model:", selection: $state.backend) {
                ForEach(TranscriptionBackend.allCases) { backend in
                    Text(backend.title).tag(backend)
                }
            }

            if state.backend.needsApiKey {
                VStack(alignment: .leading, spacing: 4) {
                    Text("\(state.backend.providerName) API key:")

                    KeyTextArea(text: $state.selectedKey, placeholder: state.backend.keyPlaceholder)
                        .frame(height: 64)

                    if let keysURL = state.backend.keysURL {
                        Link(state.backend.keysLinkTitle, destination: keysURL)
                            .font(.footnote)
                    }
                }
            } else {
                LocalCohereStatusView(state: LocalCohereStatus.shared.state, progress: LocalCohereStatus.shared.downloadProgress)
            }
        }
    }
}

/// Multi-line, unmasked text area that wraps on characters instead of words.
private struct KeyTextArea: NSViewRepresentable {
    @Binding var text: String
    let placeholder: String

    func makeNSView(context: Context) -> NSScrollView {
        let scrollView = NSTextView.scrollableTextView()
        scrollView.borderType = .bezelBorder
        scrollView.hasVerticalScroller = false

        let textView = scrollView.documentView as! NSTextView
        textView.delegate = context.coordinator
        textView.isRichText = false
        textView.allowsUndo = true
        textView.isAutomaticQuoteSubstitutionEnabled = false
        textView.isAutomaticDashSubstitutionEnabled = false
        textView.isAutomaticTextReplacementEnabled = false
        textView.isAutomaticSpellingCorrectionEnabled = false
        textView.isContinuousSpellCheckingEnabled = false
        textView.textContainerInset = NSSize(width: 2, height: 4)

        let paragraphStyle = NSMutableParagraphStyle()
        paragraphStyle.lineBreakMode = .byCharWrapping
        textView.defaultParagraphStyle = paragraphStyle
        textView.typingAttributes = [
            .font: NSFont.monospacedSystemFont(ofSize: NSFont.systemFontSize, weight: .regular),
            .foregroundColor: NSColor.textColor,
            .paragraphStyle: paragraphStyle,
        ]

        return scrollView
    }

    func updateNSView(_ scrollView: NSScrollView, context: Context) {
        let textView = scrollView.documentView as! NSTextView
        textView.setValue(placeholderString, forKey: "placeholderAttributedString")
        if textView.string != text {
            textView.textStorage?.setAttributedString(
                NSAttributedString(string: text, attributes: textView.typingAttributes))
        }
    }

    private var placeholderString: NSAttributedString {
        NSAttributedString(
            string: placeholder,
            attributes: [
                .font: NSFont.monospacedSystemFont(ofSize: NSFont.systemFontSize, weight: .regular),
                .foregroundColor: NSColor.placeholderTextColor,
            ])
    }

    func makeCoordinator() -> Coordinator {
        Coordinator(text: $text)
    }

    final class Coordinator: NSObject, NSTextViewDelegate {
        var text: Binding<String>

        init(text: Binding<String>) {
            self.text = text
        }

        func textDidChange(_ notification: Notification) {
            guard let textView = notification.object as? NSTextView else { return }
            text.wrappedValue = textView.string
        }
    }
}
