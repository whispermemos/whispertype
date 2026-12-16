import AppKit
import SwiftUI

/// Non-activating so a preview never changes the next paste destination.
@MainActor
final class DictationPreview {
    private var panel: NSPanel?
    private var expiration: Task<Void, Never>?

    func show(_ text: String, title: String) {
        close()
        let panel = NSPanel(contentRect: NSRect(x: 0, y: 0, width: 420, height: 190),
                            styleMask: [.titled, .nonactivatingPanel], backing: .buffered, defer: false)
        panel.title = title
        panel.level = .floating
        panel.isReleasedWhenClosed = false
        panel.hidesOnDeactivate = false
        panel.collectionBehavior = [.moveToActiveSpace, .fullScreenAuxiliary]
        panel.contentView = NSHostingView(rootView: PreviewContent(text: text) { [weak self] in self?.close() })
        panel.center()
        panel.orderFrontRegardless()
        self.panel = panel
        expiration = Task { [weak self] in
            try? await Task.sleep(for: .seconds(30))
            if !Task.isCancelled { self?.close() }
        }
    }

    func close() {
        expiration?.cancel()
        panel?.close()
        panel = nil
    }
}

private struct PreviewContent: View {
    let text: String
    let close: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            ScrollView {
                Text(text).textSelection(.enabled).frame(maxWidth: .infinity, alignment: .leading)
            }
            HStack {
                Text("Closes after 30 seconds").foregroundStyle(.secondary).font(.caption)
                Spacer()
                Button("Dismiss", action: close)
                Button("Copy") {
                    copyAndInsert(text, action: .copy)
                    close()
                }
                .buttonStyle(.borderedProminent)
            }
        }
        .padding()
    }
}
