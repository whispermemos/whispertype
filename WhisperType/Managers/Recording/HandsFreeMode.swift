enum HandsFreeMode: String, CaseIterable {
    case off, preview, insert

    enum Output: Equatable {
        case discard
        case review(String, title: String)
        case commit(String)
    }

    /// Only a completed, unambiguous dictation may reach history and the
    /// clipboard. Pasting uses the same active field as shortcut dictation.
    func output(_ raw: String, removeWake: Bool = true, ending: String?,
                draft: String? = nil, retry: Bool = false) -> Output {
        guard self != .off, !raw.isEmpty else { return .discard }
        guard let text = VoiceCommands.clean(raw, removeWake: removeWake, ending: ending) else {
            return .review(raw, title: "Check voice commands")
        }
        guard !text.isEmpty else { return .discard }
        if let draft { return .review(text, title: draft) }
        if self == .preview || retry { return .review(text, title: "Hands-free preview") }
        return .commit(text)
    }
}
