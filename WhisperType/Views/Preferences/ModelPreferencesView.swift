import SwiftUI

struct ModelPreferencesView: View {
    private var status: LocalCohereStatus { LocalCohereStatus.shared }
    private let savedSpellings = UserDefaults.standard.customSpellings

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("Cohere Transcribe 2 Nano")
                .font(.headline)

            Text("Dictation and voice commands run on this Mac. After the one-time model download, you can dictate offline.")
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)

            LocalCohereStatusView(state: status.state, progress: status.downloadProgress)

            if case .failed = status.state {
                Button("Try Again") { LocalCohere.shared.preload() }
            }

            if !savedSpellings.isEmpty {
                Divider()
                Text("Saved spellings")
                    .font(.headline)
                Text("Nano doesn’t support spelling hints. Your previous list is still available to copy.")
                    .foregroundStyle(.secondary)
                ScrollView {
                    Text(savedSpellings.joined(separator: "\n"))
                        .textSelection(.enabled)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
            }

            Spacer()

            if let folder = status.modelFolder {
                Button("Show in Finder") {
                    NSWorkspace.shared.activateFileViewerSelecting([folder])
                }
                .frame(maxWidth: .infinity, alignment: .trailing)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .padding(20)
        .onAppear {
            if status.state == .notLoaded { LocalCohere.shared.preload() }
        }
    }
}
