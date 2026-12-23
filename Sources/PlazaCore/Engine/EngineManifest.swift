import Foundation

/// `engine/approved.json`: written by the m1 canary, read by every Mac. Apps install only what it names,
/// and only if the downloaded file's SHA-256 matches.
public struct EngineManifest: Codable, Equatable, Sendable {
    public struct Artifact: Codable, Equatable, Sendable {
        public var version: String
        public var asset: String          // release asset file name
        public var url: URL
        public var sha256: String?        // nil only in the repo placeholder; install refuses nil unless trustUpstream
        public init(version: String, asset: String, url: URL, sha256: String?) {
            self.version = version; self.asset = asset; self.url = url; self.sha256 = sha256
        }
    }

    public struct YouTube: Codable, Equatable, Sendable {
        /// yt-dlp `player_client` order; empty = yt-dlp's own default for this version.
        public var clientOrder: [String]
        public init(clientOrder: [String] = []) { self.clientOrder = clientOrder }
    }

    public var schema: Int = 1
    public var approvedAt: Date?
    public var approvedBy: String          // "m1-canary", "spike", "manual"
    public var ytdlp: Artifact
    public var deno: Artifact
    public var youtube: YouTube
    public var notes: String?

    public init(schema: Int = 1, approvedAt: Date?, approvedBy: String, ytdlp: Artifact, deno: Artifact,
                youtube: YouTube, notes: String?) {
        self.schema = schema; self.approvedAt = approvedAt; self.approvedBy = approvedBy
        self.ytdlp = ytdlp; self.deno = deno; self.youtube = youtube; self.notes = notes
    }

    public var isApproved: Bool { ytdlp.sha256?.count == 64 && deno.sha256?.count == 64 }

    public static func load(_ url: URL) throws -> EngineManifest {
        let d = JSONDecoder(); d.dateDecodingStrategy = .iso8601
        return try d.decode(EngineManifest.self, from: Data(contentsOf: url))
    }

    public func write(to url: URL) throws {
        let e = JSONEncoder(); e.dateEncodingStrategy = .iso8601
        e.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        try e.encode(self).write(to: url, options: .atomic)
    }

    /// Where Plaza fetches the approved manifest from (public repo, raw file).
    public static let remote = URL(string: "https://raw.githubusercontent.com/choselala/Plaza/main/engine/approved.json")!
}
