import Foundation
import Security

/*
 * Stores the user's API keys (one per transcription backend) in the Keychain instead of UserDefaults,
 * which is plain text on disk. Each backend has its own Keychain account, see TranscriptionBackend.swift.
 * Saving an empty string deletes the key.
 */

private func apiKeyQuery(account: String) -> [String: Any] {
    [
        kSecClass as String: kSecClassGenericPassword,
        kSecAttrService as String: Bundle.main.bundleIdentifier ?? "WhisperType",
        kSecAttrAccount as String: account,
    ]
}

func loadApiKey(account: String) -> String? {
    var query = apiKeyQuery(account: account)
    query[kSecReturnData as String] = true
    query[kSecMatchLimit as String] = kSecMatchLimitOne

    var result: AnyObject?
    guard SecItemCopyMatching(query as CFDictionary, &result) == errSecSuccess,
        let data = result as? Data
    else { return nil }

    return String(data: data, encoding: .utf8)
}

func saveApiKey(_ key: String, account: String) {
    let query = apiKeyQuery(account: account)
    SecItemDelete(query as CFDictionary)

    guard !key.isEmpty else { return }

    var item = query
    item[kSecValueData as String] = Data(key.utf8)
    let status = SecItemAdd(item as CFDictionary, nil)
    if status != errSecSuccess {
        print("Failed to save \(account) to Keychain: \(status)")
    }
}
