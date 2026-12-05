import Foundation
import Security

/// Generic passwords in the login Keychain, this device only, readable after first unlock.
/// Service is always the bundle id so Session 0's `security add-generic-password -s com.adamwilcox.plaza` matches.
public enum Keychain {
    public enum Account: String, Sendable {
        case vimeoToken = "vimeo"
        case supercastFeed = "supercast-feed"
        case googleRefresh = "google-refresh"
        case relaySecret = "m1-relay-secret"
    }

    public static func get(_ account: Account) -> String? {
        let q: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: Paths.bundleID,
            kSecAttrAccount as String: account.rawValue,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne,
        ]
        var out: CFTypeRef?
        guard SecItemCopyMatching(q as CFDictionary, &out) == errSecSuccess, let d = out as? Data else { return nil }
        return String(data: d, encoding: .utf8)?.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    @discardableResult
    public static func set(_ value: String, for account: Account) -> Bool {
        let base: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: Paths.bundleID,
            kSecAttrAccount as String: account.rawValue,
        ]
        SecItemDelete(base as CFDictionary)
        var add = base
        add[kSecValueData as String] = Data(value.utf8)
        add[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        return SecItemAdd(add as CFDictionary, nil) == errSecSuccess
    }

    public static func remove(_ account: Account) {
        let q: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: Paths.bundleID,
            kSecAttrAccount as String: account.rawValue,
        ]
        SecItemDelete(q as CFDictionary)
    }
}
