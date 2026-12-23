import AdonisKit
import Foundation

/// yt-dlp is Plaza's YouTube engine (and only a fallback elsewhere). Every call: approved binary, Deno for the
/// JS challenge, an optional short-lived cookie snapshot, a timeout, and redacted errors.
public struct YtDlp: Sendable {
    public enum Stream: Sendable, Equatable {
        case hls(URL)                         // AVPlayer
        case progressive(URL)                 // AVPlayer
        case split(video: URL, audio: URL)    // libmpv (milestone 4)
    }

    public struct Chapter: Sendable, Equatable {
        public let title: String; public let start: Double; public let end: Double
        public init(title: String, start: Double, end: Double) { self.title = title; self.start = start; self.end = end }
    }

    public struct Resolved: Sendable {
        public let id: String
        public let title: String
        public let channel: String
        public let duration: Double?
        public let stream: Stream
        public let height: Int?
        public let hasHLS: Bool
        public let chapters: [Chapter]
        public let clientNote: String         // which formats came back, for the spike report
    }

    public struct Entry: Sendable { public let id: String; public let title: String; public let duration: Double?; public let channel: String? }

    public let binary: URL
    public let deno: URL
    public let clientOrder: [String]

    public init(binary: URL, deno: URL, clientOrder: [String]) {
        self.binary = binary; self.deno = deno; self.clientOrder = clientOrder
    }

    public static func current() async throws -> YtDlp {
        let m = EngineManager.shared
        let inst = try await m.installed()
        return YtDlp(binary: try await m.ytdlpURL(), deno: try await m.denoURL(), clientOrder: inst.clientOrder)
    }

    private func baseArgs(cookies: URL?) -> [String] {
        var a = ["--no-warnings", "--ignore-config", "--js-runtimes", "deno:\(deno.path)"]
        if let cookies { a += ["--cookies", cookies.path] }
        if !clientOrder.isEmpty { a += ["--extractor-args", "youtube:player_client=\(clientOrder.joined(separator: ","))"] }
        return a
    }

    /// The first call after install unpacks and caches the JS solver and can take well over a minute;
    /// run this once in the background at launch so the first real play isn't the slow one.
    public func warmUp() async {
        _ = try? await Shell.run(binary, baseArgs(cookies: nil) + ["--simulate", "--quiet", "https://www.youtube.com/watch?v=jNQXAC9IVRw"], timeout: 240)
    }

    public func version() async throws -> String {
        try await Shell.checked(binary, ["--version"], timeout: 60).text.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// One resolve = one play. Never cache the returned URLs; they are signed, short-lived and IP-bound.
    public func resolve(_ videoID: String, cookies: URL? = nil) async throws -> Resolved {
        let url = "https://www.youtube.com/watch?v=\(videoID)"
        let r = try await Shell.checked(binary, baseArgs(cookies: cookies) + ["-J", "--skip-download", url], timeout: 180)
        let j = try JSONValue.parse(r.stdout)
        let formats = j["formats"]?.array ?? []

        func height(_ f: JSONValue) -> Int { f["height"]?.int ?? 0 }
        func has(_ f: JSONValue, _ k: String) -> Bool { (f[k]?.string ?? "none") != "none" }

        let hls = formats.filter { ($0["protocol"]?.string ?? "").hasPrefix("m3u8") && has($0, "vcodec") }
        let progressive = formats.filter { ($0["protocol"]?.string ?? "").hasPrefix("http") && has($0, "vcodec") && has($0, "acodec") }
        let videoOnly = formats.filter { ($0["protocol"]?.string ?? "").hasPrefix("http") && has($0, "vcodec") && !has($0, "acodec") }
        let audioOnly = formats.filter { ($0["protocol"]?.string ?? "").hasPrefix("http") && !has($0, "vcodec") && has($0, "acodec") }

        let stream: Stream
        var top: Int?
        if let master = hlsMaster(hls) {
            stream = .hls(master); top = hls.map(height).max()
        } else if let v = videoOnly.max(by: { height($0) < height($1) }), let a = audioOnly.max(by: { ($0["abr"]?.double ?? 0) < ($1["abr"]?.double ?? 0) }),
                  let vu = v["url"]?.string.flatMap(URL.init), let au = a["url"]?.string.flatMap(URL.init),
                  height(v) > (progressive.map(height).max() ?? 0) {
            stream = .split(video: vu, audio: au); top = height(v)
        } else if let p = progressive.max(by: { height($0) < height($1) }), let pu = p["url"]?.string.flatMap(URL.init) {
            stream = .progressive(pu); top = height(p)
        } else {
            throw Shell.Failed(tool: "yt-dlp", status: 0, stderr: "no playable format")
        }

        let chapters = (j["chapters"]?.array ?? []).compactMap { c -> Chapter? in
            guard let s = c["start_time"]?.double, let e = c["end_time"]?.double else { return nil }
            return Chapter(title: c["title"]?.string ?? "", start: s, end: e)
        }
        let note = "formats=\(formats.count) hls=\(hls.count) progressive=\(progressive.count) split=\(videoOnly.count)v/\(audioOnly.count)a"
        return Resolved(id: videoID, title: j["title"]?.string ?? "", channel: j["channel"]?.string ?? j["uploader"]?.string ?? "",
                        duration: j["duration"]?.double, stream: stream, height: top, hasHLS: !hls.isEmpty,
                        chapters: chapters, clientNote: note)
    }

    /// YouTube HLS variants share one master manifest; yt-dlp exposes it as `manifest_url`.
    private func hlsMaster(_ hls: [JSONValue]) -> URL? {
        if let m = hls.compactMap({ $0["manifest_url"]?.string }).first { return URL(string: m) }
        return hls.max(by: { ($0["height"]?.int ?? 0) < ($1["height"]?.int ?? 0) })?["url"]?.string.flatMap(URL.init)
    }

    /// Lists a playlist without resolving each video (Watch Later = ":ytwatchlater", saved playlists by URL).
    public func flatPlaylist(_ target: String, cookies: URL?, limit: Int? = nil) async throws -> [Entry] {
        var args = baseArgs(cookies: cookies) + ["--flat-playlist", "-J"]
        if let limit { args += ["-I", "1:\(limit)"] }
        let r = try await Shell.checked(binary, args + [target], timeout: 300)
        let j = try JSONValue.parse(r.stdout)
        return (j["entries"]?.array ?? []).compactMap { e in
            guard let id = e["id"]?.string else { return nil }
            return Entry(id: id, title: e["title"]?.string ?? "", duration: e["duration"]?.double,
                         channel: e["channel"]?.string ?? e["uploader"]?.string)
        }
    }

    /// Copies Safari's YouTube/Google cookies into Plaza's own jar (needs Full Disk Access for the calling process).
    /// The jar is mode 0600 and lives in Application Support; engines get it only for the duration of a call.
    public func importSafariCookies(to jar: URL) async throws {
        try Paths.ensure(jar.deletingLastPathComponent())
        // Into a fresh file first: a failed import must not replace a jar that still works.
        let fresh = jar.deletingLastPathComponent().appendingPathComponent("import-\(UUID().uuidString).cookies")
        defer { try? FileManager.default.removeItem(at: fresh) }
        guard FileManager.default.createFile(atPath: fresh.path, contents: Data("# Netscape HTTP Cookie File\n".utf8),
                                             attributes: [.posixPermissions: 0o600]) else { throw ImportProblem.notReadable }
        let args = ["--no-warnings", "--ignore-config", "--js-runtimes", "deno:\(deno.path)",
                    "--cookies-from-browser", "safari", "--cookies", fresh.path,
                    "--flat-playlist", "-I", "1:1", "-J", ":ytwatchlater"]
        let r = try await Shell.run(binary, args, timeout: 120)
        let text = (try? String(contentsOf: fresh, encoding: .utf8)) ?? ""
        guard Self.isSignedInJar(text) else {
            let blocked = r.stderr.contains("Operation not permitted") || r.stderr.contains("Permission denied")
            throw blocked ? ImportProblem.notReadable : ImportProblem.signedOut
        }
        try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: fresh.path)
        if FileManager.default.fileExists(atPath: jar.path) { _ = try FileManager.default.replaceItemAt(jar, withItemAt: fresh) }
        else { try FileManager.default.moveItem(at: fresh, to: jar) }
    }

    public enum ImportProblem: LocalizedError, Equatable {
        case notReadable, signedOut
        public var errorDescription: String? {
            switch self {
            case .notReadable: return "Plaza needs Full Disk Access to read Safari's cookies"
            case .signedOut: return "Safari isn't signed in to YouTube"
            }
        }
    }

    /// True when a Netscape jar holds a YouTube sign-in. Looks at domains and names only, never at values.
    static func isSignedInJar(_ text: String) -> Bool {
        text.split(separator: "\n").contains { line in
            let f = line.split(separator: "\t", omittingEmptySubsequences: false)
            return f.count >= 7 && f[0].hasSuffix("youtube.com") && f[5] == "LOGIN_INFO"
        }
    }

    public static var youtubeJar: URL { Paths.support.appendingPathComponent("sessions/youtube.cookies") }
}
