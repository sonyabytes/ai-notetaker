import Foundation
import Security

/// Minimal wrapper over generic-password Keychain items. One item per secret,
/// keyed by account name under a fixed service. Writing "" deletes the item.
enum KeychainHelper {
    static let service = "com.ai-notetaker.secrets"

    static func read(_ account: String) -> String? {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne,
        ]
        var item: CFTypeRef?
        guard SecItemCopyMatching(query as CFDictionary, &item) == errSecSuccess,
              let data = item as? Data else { return nil }
        return String(data: data, encoding: .utf8)
    }

    static func write(_ value: String, account: String) {
        guard !value.isEmpty else {
            delete(account)
            return
        }
        let base: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
        ]
        let payload = [kSecValueData as String: Data(value.utf8)]
        let status = SecItemUpdate(base as CFDictionary, payload as CFDictionary)
        if status == errSecItemNotFound {
            SecItemAdd(base.merging(payload) { _, new in new } as CFDictionary, nil)
        }
    }

    static func delete(_ account: String) {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
        ]
        SecItemDelete(query as CFDictionary)
    }
}
