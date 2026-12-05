import Foundation

public enum Paths {
    public static let bundleID = "com.adamwilcox.plaza"

    /// ~/Library/Application Support/Plaza
    public static var support: URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        return base.appendingPathComponent("Plaza", isDirectory: true)
    }
    public static var engineRoot: URL { support.appendingPathComponent("engine", isDirectory: true) }
    public static var currentEngine: URL { engineRoot.appendingPathComponent("current", isDirectory: true) }
    public static var cache: URL {
        FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Plaza", isDirectory: true)
    }
    /// Short-lived files (cookie snapshots for one engine call). Created 0700.
    public static var scratch: URL {
        let u = FileManager.default.temporaryDirectory.appendingPathComponent("plaza-\(getuid())", isDirectory: true)
        try? FileManager.default.createDirectory(at: u, withIntermediateDirectories: true,
                                                 attributes: [.posixPermissions: 0o700])
        return u
    }
    /// Google OAuth client file Adam downloads in Session 0 (not a secret by Google's rules for desktop apps,
    /// but still never committed).
    public static var googleOAuthClient: URL { support.appendingPathComponent("google-oauth.json") }

    public static func ensure(_ url: URL) throws {
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
    }
}
