import SwiftUI

/*
 * Settings tab where the user picks the transcription model and enters its API key.
 * The form itself lives in ApiKeyForm.swift. Every change saves right away, so the model shown
 * here is always the one dictation uses. Warns when the picked model has no key yet.
 */

struct ApiKeyPreferencesView: View {
    @State private var formState = ApiKeyFormState()

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            ApiKeyForm(state: $formState)
                .onChange(of: formState.backend) { formState.save() }
                .onChange(of: formState.keys) { formState.save() }

            if !formState.hasSelectedKey {
                Label("Add a \(formState.backend.providerName) API key to dictate with this model.", systemImage: "exclamationmark.triangle.fill")
                    .foregroundColor(.orange)
            }

            Divider()

            Text("WhisperType sends your recordings directly to \(formState.backend.providerName) for transcription, using your own API key. \(formState.backend.providerName) bills your account for usage.")
                .foregroundColor(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .padding(20)
    }
}

#Preview {
    ApiKeyPreferencesView()
}
