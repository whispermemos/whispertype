import SwiftUI

/*
 * Onboarding step that downloads the local Cohere model, so dictation works right after setup.
 * Shown only when the local model is picked on the step before (see WelcomeWindow). Starts the
 * download as soon as it appears and keeps Continue disabled until the model is ready.
 * If the download fails, Try Again starts it over.
 */

struct ModelDownloadStepView: View {
    let onBack: () -> Void
    let onContinue: () -> Void

    private var status: LocalCohereStatus { LocalCohereStatus.shared }

    private var isFailed: Bool {
        if case .failed = status.state { return true }
        return false
    }

    var body: some View {
        VStack {
            Spacer()

            VStack(spacing: 20) {
                SetupTitle(title: "Download the Model")

                Text("WhisperType runs Cohere Transcribe 2 right on your Mac. It needs a one-time 365 MB download.")
                    .multilineTextAlignment(.center)
                    .foregroundColor(.secondary)

                LocalCohereStatusView(state: status.state, progress: status.downloadProgress)
                    .frame(maxWidth: 320)

                if isFailed {
                    Button("Try Again") {
                        LocalCohere.shared.preload()
                    }
                }
            }
            .padding(.horizontal)

            Spacer()

            HStack {
                Button("Back", action: onBack)

                Spacer()

                ContinueButton(action: onContinue, isDisabled: status.state != .ready)
            }
            .padding(.horizontal)
        }
        .onAppear {
            LocalCohere.shared.preload()
        }
    }
}
