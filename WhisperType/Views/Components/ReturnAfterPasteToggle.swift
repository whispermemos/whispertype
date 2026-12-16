import SwiftUI

struct ReturnAfterPasteToggle: View {
    @AppStorage(UserDefaultsKeys.autoPasteText) private var autoPaste = true
    @AppStorage(UserDefaultsKeys.wantsReturnAfterPaste) private var pressReturn = false

    var body: some View {
        Toggle("Press Return after pasting", isOn: $pressReturn)
            .disabled(!autoPaste)
            .help("Applies to both shortcut and hands-free dictation. Return can send a message or run a command.")
    }
}
