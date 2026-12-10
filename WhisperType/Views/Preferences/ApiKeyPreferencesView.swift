import SwiftUI

/*
 * Settings tab where the user picks the transcription model and enters its API key.
 * The form itself lives in ApiKeyForm.swift. Every change saves right away, so the model shown
 * here is always the one dictation uses. Warns when the picked model has no key yet.
 * For the local model, a Show in Finder button in the bottom corner opens its downloaded folder.
 */

struct ApiKeyPreferencesView: View {
    @State private var formState = ApiKeyFormState()

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            ApiKeyForm(state: $formState)
                .onChange(of: formState.backend) { formState.save() }
                .onChange(of: formState.keys) { formState.save() }

            if !formState.isComplete {
                Label("Add a \(formState.backend.providerName) API key to dictate with this model.", systemImage: "exclamationmark.triangle.fill")
                    .foregroundColor(.orange)
            }

            Divider()

            Text(privacyNote)
                .foregroundColor(.secondary)
                .fixedSize(horizontal: false, vertical: true)

            if formState.backend == .localCohere, let modelFolder = LocalCohereStatus.shared.modelFolder {
                Spacer()

                HStack {
                    Spacer()

                    Button("Show in Finder") {
                        NSWorkspace.shared.activateFileViewerSelecting([modelFolder])
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .padding(20)
    }

    private var privacyNote: String {
        let providerName = formState.backend.providerName
        if formState.backend.needsApiKey {
            return "WhisperType sends your recordings directly to \(providerName) for transcription, using your own API key. \(providerName) bills your account for usage."
        } else {
            return "Your recordings never leave this Mac. The model runs on the Mac's GPU and costs nothing to use."
        }
    }
}

#Preview {
    ApiKeyPreferencesView()
}
