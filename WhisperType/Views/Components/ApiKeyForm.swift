import AppKit
import SwiftUI

/*
 * Model picker plus API key field, shared by onboarding (ApiKeyStepView) and Settings (ApiKeyPreferencesView).
 * ApiKeyFormState keeps a key for every backend, so switching the picker shows that backend's own key
 * and saving stores all of them. Onboarding saves on Continue; Settings saves on every change. The key field is a plain, visible, multi-line text area that wraps
 * on any character, because API keys are long and have no spaces.
 */

struct ApiKeyFormState {
    var backend = TranscriptionBackend.selected
    var keys: [TranscriptionBackend: String] = Dictionary(
        uniqueKeysWithValues: TranscriptionBackend.allCases.map { ($0, $0.apiKey ?? "") })

    var selectedKey: String {
        get { keys[backend] ?? "" }
        set { keys[backend] = newValue }
    }

    var hasSelectedKey: Bool {
        !trimmed(selectedKey).isEmpty
    }

    func save() {
        TranscriptionBackend.selected = backend
        for (backend, key) in keys {
            backend.saveApiKey(trimmed(key))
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

            VStack(alignment: .leading, spacing: 4) {
                Text("\(state.backend.providerName) API key:")

                KeyTextArea(text: $state.selectedKey, placeholder: state.backend.keyPlaceholder)
                    .frame(height: 64)

                Link(state.backend.keysLinkTitle, destination: state.backend.keysURL)
                    .font(.footnote)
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
