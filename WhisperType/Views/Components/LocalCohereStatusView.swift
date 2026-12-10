import SwiftUI

/*
 * Shows where the on-this-Mac Cohere model is: not downloaded yet, downloading, ready or failed.
 * Used by ApiKeyForm in place of the API key field when the local model is picked.
 * Pure view: the state comes from LocalCohereStatus.
 */

struct LocalCohereStatusView: View {
    let state: LocalCohereStatus.State

    var body: some View {
        switch state {
        case .notLoaded:
            Label("Downloads a 365 MB model the first time you use it.", systemImage: "arrow.down.circle")
                .foregroundColor(.secondary)
        case .loading:
            HStack(spacing: 6) {
                ProgressView().controlSize(.small)
                Text("Downloading and loading the model…")
            }
            .foregroundColor(.secondary)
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
        LocalCohereStatusView(state: .notLoaded)
        LocalCohereStatusView(state: .loading)
        LocalCohereStatusView(state: .ready)
        LocalCohereStatusView(state: .failed("The network connection was lost."))
    }
    .padding()
}
