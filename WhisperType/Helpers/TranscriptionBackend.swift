import Foundation

/*
 * The transcription backends the user can pick in Settings → Model and in onboarding.
 * Groq needs the user's API key, kept in the Keychain. The local backend runs Cohere on this Mac
 * (LocalCohere.swift) and needs no key. People who had the removed OpenRouter Cohere backend
 * picked get the local one, which is the same model. The local model is the default, except for
 * people who set up a Groq key before the picker existed: they keep Groq.
 * The picked backend is stored in UserDefaults; Uploading.swift reads it to decide where audio goes.
 */

enum TranscriptionBackend: String, CaseIterable, Identifiable {
    case localCohere
    case groqWhisper

    var id: String { rawValue }

    static var selected: TranscriptionBackend {
        get {
            let rawValue = UserDefaults.standard.string(forKey: UserDefaultsKeys.transcriptionBackend) ?? ""
            if rawValue == "openRouterCohere" {
                return .localCohere
            }
            if let backend = TranscriptionBackend(rawValue: rawValue) {
                return backend
            }
            return TranscriptionBackend.groqWhisper.apiKey == nil ? .localCohere : .groqWhisper
        }
        set { UserDefaults.standard.set(newValue.rawValue, forKey: UserDefaultsKeys.transcriptionBackend) }
    }

    var title: String {
        switch self {
        case .groqWhisper: return "Whisper on Groq"
        case .localCohere: return "Cohere Transcribe 2 Nano on this Mac"
        }
    }

    var providerName: String {
        switch self {
        case .groqWhisper: return "Groq"
        case .localCohere: return "this Mac"
        }
    }

    var needsApiKey: Bool {
        self != .localCohere
    }

    var keyPlaceholder: String {
        switch self {
        case .groqWhisper: return "gsk_…"
        case .localCohere: return ""
        }
    }

    var keysURL: URL? {
        switch self {
        case .groqWhisper: return URL(string: "https://console.groq.com/keys")!
        case .localCohere: return nil
        }
    }

    var keysLinkTitle: String {
        switch self {
        case .groqWhisper: return "Get an API key at console.groq.com"
        case .localCohere: return ""
        }
    }

    private var keychainAccount: String? {
        switch self {
        case .groqWhisper: return "groqApiKey"
        case .localCohere: return nil
        }
    }

    var apiKey: String? {
        keychainAccount.flatMap { loadApiKey(account: $0) }
    }

    func saveApiKey(_ key: String) {
        guard let keychainAccount else { return }
        WhisperType.saveApiKey(key, account: keychainAccount)
    }
}
