import SwiftUI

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

                Text("Cohere Transcribe 2 Nano needs a one-time 365 MB download. Your voice stays on this Mac.")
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
