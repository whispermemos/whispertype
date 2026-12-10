import Foundation

/*
 * The transcription backends the user can pick in Settings → API Key and in onboarding.
 * Each cloud backend has its own API key in the Keychain, so switching back and forth keeps both keys.
 * The local backend runs Cohere on this Mac (LocalCohere.swift) and needs no key.
 * The picked backend is stored in UserDefaults; Uploading.swift reads it to decide where audio goes.
 */

enum TranscriptionBackend: String, CaseIterable, Identifiable {
    case groqWhisper
    case openRouterCohere
    case localCohere

    var id: String { rawValue }

    static var selected: TranscriptionBackend {
        get {
            let rawValue = UserDefaults.standard.string(forKey: UserDefaultsKeys.transcriptionBackend) ?? ""
            return TranscriptionBackend(rawValue: rawValue) ?? .groqWhisper
        }
        set { UserDefaults.standard.set(newValue.rawValue, forKey: UserDefaultsKeys.transcriptionBackend) }
    }

    var title: String {
        switch self {
        case .groqWhisper: return "Whisper on Groq"
        case .openRouterCohere: return "Cohere Transcribe 2 Nano on OpenRouter"
        case .localCohere: return "Cohere Transcribe 2 Nano on this Mac"
        }
    }

    var providerName: String {
        switch self {
        case .groqWhisper: return "Groq"
        case .openRouterCohere: return "OpenRouter"
        case .localCohere: return "this Mac"
        }
    }

    var needsApiKey: Bool {
        self != .localCohere
    }

    var keyPlaceholder: String {
        switch self {
        case .groqWhisper: return "gsk_…"
        case .openRouterCohere: return "sk-or-…"
        case .localCohere: return ""
        }
    }

    var keysURL: URL? {
        switch self {
        case .groqWhisper: return URL(string: "https://console.groq.com/keys")!
        case .openRouterCohere: return URL(string: "https://openrouter.ai/settings/keys")!
        case .localCohere: return nil
        }
    }

    var keysLinkTitle: String {
        switch self {
        case .groqWhisper: return "Get an API key at console.groq.com"
        case .openRouterCohere: return "Get an API key at openrouter.ai"
        case .localCohere: return ""
        }
    }

    private var keychainAccount: String? {
        switch self {
        case .groqWhisper: return "groqApiKey"
        case .openRouterCohere: return "openRouterApiKey"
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
