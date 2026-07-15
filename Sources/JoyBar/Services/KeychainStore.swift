import Foundation
import Security

/// Stores the raw token JSON in the login Keychain as a generic-password item.
struct KeychainStore {
    private let service = "tv.joystick.joybar"
    private let account = "oauth-tokens"

    private var baseQuery: [String: Any] {
        [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
        ]
    }

    /// Returns true on success. Callers should surface a failure rather than
    /// assume the token persisted.
    @discardableResult
    func save(_ data: Data) -> Bool {
        delete()
        var query = baseQuery
        query[kSecValueData as String] = data
        query[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlock
        return SecItemAdd(query as CFDictionary, nil) == errSecSuccess
    }

    func load() -> Data? {
        var query = baseQuery
        query[kSecReturnData as String] = true
        query[kSecMatchLimit as String] = kSecMatchLimitOne
        var result: AnyObject?
        guard SecItemCopyMatching(query as CFDictionary, &result) == errSecSuccess else { return nil }
        return result as? Data
    }

    func delete() {
        SecItemDelete(baseQuery as CFDictionary)
    }
}
