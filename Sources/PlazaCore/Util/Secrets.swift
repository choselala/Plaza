import AdonisKit
import Foundation

/// Plaza's items in the login Keychain (AdonisKit's `Keychain`), this device only, readable after first unlock.
/// Service is always the bundle id so Session 0's `security add-generic-password -s com.adamwilcox.plaza` matches.
public enum Secrets {
    public enum Account: String, Sendable {
        case vimeoToken = "vimeo"
        case supercastFeed = "supercast-feed"
        case googleRefresh = "google-refresh"
        case relaySecret = "m1-relay-secret"
    }

    private static let keychain = Keychain(service: Paths.bundleID, access: .thisDeviceAfterFirstUnlock)

    /// Nil when there is no item, or an empty one.
    public static func get(_ account: Account) -> String? {
        let v = keychain.read(account.rawValue).trimmingCharacters(in: .whitespacesAndNewlines)
        return v.isEmpty ? nil : v
    }

    @discardableResult
    public static func set(_ value: String, for account: Account) -> Bool { keychain.write(account.rawValue, value) }

    public static func remove(_ account: Account) { keychain.write(account.rawValue, "") }
}
