import KeyboardShortcuts
import LaunchAtLogin
import SwiftUI

struct CompletionStepView: View {
    let onBack: () -> Void
    @AppStorage(UserDefaultsKeys.hasSetup) private var hasSetup = false
    @AppStorage(UserDefaultsKeys.hideFailedSheet) private var hideProcessingFailedSheet = false
    @AppStorage(UserDefaultsKeys.autoPasteText) private var automaticallyPasteText = true
    @AppStorage(UserDefaultsKeys.wantsReturnAfterPaste) private var wantsReturnAfterPaste = false
    @Environment(\.dismiss) var dismiss
    @Environment(\.openSettings) var openSettings
    @EnvironmentObject private var recordingManager: RecordingManager
    @State private var failureError: String?

    private var status: LocalCohereStatus { LocalCohereStatus.shared }

    var body: some View {
        VStack {
            Spacer()

            VStack(spacing: 15) {
                SetupTitle(title: status.state == .ready ? "You're all set!" : "On-device dictation")

                if isDev() {
                    DevBadge()
                }

                if status.state == .ready {
                    Text("Use your shortcut to start and stop dictation.")
                        .multilineTextAlignment(.center)
                        .foregroundColor(.secondary)

                    ShortcutView()

                    Text("Enable Hands-Free in Settings. Say “Okay, so” to start and “over” or “thanks” to finish.")
                        .multilineTextAlignment(.center)
                        .foregroundStyle(.secondary)
                        .font(.callout)
                } else {
                    // Existing installations can have completed setup without a local model.
                    Text("WhisperType now transcribes on this Mac with Cohere Transcribe 2 Nano. The first download is 365 MB.")
                        .multilineTextAlignment(.center)
                        .foregroundStyle(.secondary)
                    LocalCohereStatusView(state: status.state, progress: status.downloadProgress)
                    if case .failed = status.state {
                        Button("Try Again") { LocalCohere.shared.preload() }
                    }
                }
            }
            .padding(.horizontal)

            VStack(alignment: .leading, spacing: 8) {
                LaunchAtLogin.Toggle()
                Toggle("Press Return after pasting (shortcut only)", isOn: $wantsReturnAfterPaste)
                    .disabled(!automaticallyPasteText)
            }
            .padding(.vertical)

            Spacer()
            Spacer()

            HStack {
                Button("Settings", action: { openSettings() })

                Spacer()

                ContinueButton(
                    action: {
                        dismiss()
                    },
                    isDisabled: false,
                    label: hasSetup ? "Close" : "Finish setup"
                )
            }
            .padding(.horizontal)
        }
        .onAppear {
            hasSetup = true
        }
        .onChange(of: recordingManager.lastError) { _, error in
            if let error = error, !hideProcessingFailedSheet {
                failureError = error
                recordingManager.lastError = nil
            }
        }
        .sheet(
            isPresented: Binding(
                get: { failureError != nil },
                set: { if !$0 { failureError = nil } }
            )
        ) {
            ProcessingFailedSheet(
                error: failureError ?? "",
                onDismiss: {
                    failureError = nil
                },
                onOpenSettings: {
                    openSettings()
                }
            )
        }
    }
}

struct ShortcutView: View {
    @State private var currentShortcut: KeyboardShortcuts.Shortcut?

    var body: some View {
        Group {
            ZStack {
                RoundedRectangle(cornerRadius: 8)
                    .fill(Color.subtleGray)
                    .frame(height: 44)

                Text(currentShortcut?.description ?? "")
                    .font(.title2)
            }
            .padding(.horizontal)
        }
        .onAppear {
            updateShortcut()
        }
    }

    private func updateShortcut() {
        currentShortcut = KeyboardShortcuts.getShortcut(for: .toggleRecording)
    }
}
