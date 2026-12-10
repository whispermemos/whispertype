import SwiftUI

/*
 * Shows where the on-this-Mac Cohere model is: not downloaded yet, downloading (with a progress bar),
 * ready or failed. Used by ApiKeyForm in Settings and by the onboarding download step (ModelDownloadStepView).
 * Pure view: the state and progress come from LocalCohereStatus.
 */

struct LocalCohereStatusView: View {
    let state: LocalCohereStatus.State
    let progress: Double

    var body: some View {
        switch state {
        case .notLoaded:
            Label("Downloads a 365 MB model the first time you use it.", systemImage: "arrow.down.circle")
                .foregroundColor(.secondary)
        case .loading:
            VStack(alignment: .leading, spacing: 6) {
                ProgressView(value: progress)
                Text(progress < 1 ? "Downloading… \(Int(progress * 100))%" : "Getting the model ready…")
                    .font(.footnote)
                    .foregroundColor(.secondary)
            }
        case .ready:
            Label("Model ready.", systemImage: "checkmark.circle.fill")
                .foregroundColor(.green)
        case .failed(let message):
            Label("Couldn't load the model: \(message)", systemImage: "exclamationmark.triangle.fill")
                .foregroundColor(.orange)
        }
    }
}

#Preview {
    VStack(alignment: .leading, spacing: 12) {
        LocalCohereStatusView(state: .notLoaded, progress: 0)
        LocalCohereStatusView(state: .loading, progress: 0.42)
        LocalCohereStatusView(state: .loading, progress: 1)
        LocalCohereStatusView(state: .ready, progress: 1)
        LocalCohereStatusView(state: .failed("The network connection was lost."), progress: 0.3)
    }
    .padding()
    .frame(width: 360)
}
