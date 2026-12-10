import SwiftUI

/*
 * Onboarding step that asks the user to pick a transcription model and enter its API key.
 * Saves on Continue; both can be changed later in Settings → API Key.
 */

struct ApiKeyStepView: View {
    let onBack: () -> Void
    let onContinue: () -> Void
    @State private var formState = ApiKeyFormState()

    var body: some View {
        VStack {
            Spacer()

            VStack(spacing: 20) {
                SetupTitle(title: "API Key")

                Text("WhisperType transcribes your recordings with the model you pick, using your own API key.")
                    .multilineTextAlignment(.center)
                    .foregroundColor(.secondary)

                ApiKeyForm(state: $formState)
                    .padding(.horizontal)
            }
            .padding(.horizontal)

            Spacer()

            HStack {
                Button("Back", action: onBack)

                Spacer()

                ContinueButton(action: save, isDisabled: !formState.hasSelectedKey)
            }
            .padding(.horizontal)
        }
    }

    private func save() {
        guard formState.hasSelectedKey else { return }
        formState.save()
        onContinue()
    }
}
