import SwiftUI

struct HandsFreePreferencesView: View {
    @EnvironmentObject private var recording: RecordingManager
    @AppStorage(UserDefaultsKeys.handsFreeReturnAfterPaste) private var returnAfterPaste = false
    @AppStorage(UserDefaultsKeys.autoPasteText) private var autoPaste = true
    @AppStorage(UserDefaultsKeys.hasSetup) private var hasSetup = false

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Picker("Hands-free dictation", selection: Binding(
                get: { recording.mode }, set: recording.setMode
            )) {
                Text("Off").tag(HandsFreeMode.off)
                Text("Preview").tag(HandsFreeMode.preview)
                Text(autoPaste ? "Paste" : "Copy").tag(HandsFreeMode.insert)
            }
            .pickerStyle(.segmented)
            .disabled(!hasSetup)

            if hasSetup {
                Text(description)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            } else {
                Text("Finish setup to enable hands-free dictation.").foregroundStyle(.secondary)
            }

            Grid(alignment: .leading, horizontalSpacing: 22, verticalSpacing: 8) {
                GridRow { Text("Start"); Text("Use the shortcut or say “Okay, so” after a pause.") }
                GridRow { Text("Finish"); Text("Say “over” or “thanks” and pause for half a second.") }
                GridRow { Text("Discard"); Text("Press Esc or, for voice starts, say “cancel dictation” alone.") }
            }
            Toggle("Press Return after pasting", isOn: $returnAfterPaste)
                .disabled(recording.mode != .insert || !autoPaste)
            Divider()
            HStack {
                Image(systemName: recording.listening ? "mic.fill" : "mic.slash")
                    .foregroundStyle(recording.listening ? Color.accentColor : Color.secondary)
                Text(recording.listenerStatus)
                    .lineLimit(3)
                    .help(recording.listenerStatus)
                Spacer()
                if recording.mode != .off {
                    Button(recording.paused ? "Resume" : "Pause") {
                        recording.setPaused(!recording.paused)
                    }
                }
            }
            if recording.mode != .off {
                Text("Since launch · \(recording.activations) voice starts · \(recording.finishes) spoken finishes · \(recording.cancellations) canceled")
                    .font(.callout).monospacedDigit()
            }

            Text("While listening, the microphone stays on. Anyone nearby or on a call can trigger it. Audio is processed on this Mac and never saved. Pause from the menu bar to release the mic and discard a voice recording.")
                .font(.callout)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
        }
        .padding(20)
    }

    private var description: String {
        switch recording.mode {
        case .off:
            return "Use the shortcut as usual, or try Preview to test English voice commands without pasting or saving text."
        case .preview:
            return "Voice dictations appear briefly for review. They stay out of History and leave the clipboard alone unless you click Copy."
        case .insert:
            return autoPaste
                ? "WhisperType saves each dictation to History and pastes it at the cursor. Return can send a message or run a command."
                : "Finished dictations go to History and your clipboard. Turn on automatic pasting in General to insert text directly."
        }
    }
}
