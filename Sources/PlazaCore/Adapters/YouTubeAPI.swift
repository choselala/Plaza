import AdonisKit
import Foundation
import Network
import AppKit
import Security

/// YouTube Data API v3, read-only. Lists come from here (1 unit per list call, 10,000/day); streams never do.
/// New uploads use each channel's UULF playlist (long-form only), so Shorts never enter Subscriptions.
public actor YouTubeAPI {
    public static let scope = "https://www.googleapis.com/auth/youtube.readonly"
    private let base = URL(string: "https://www.googleapis.com/youtube/v3/")!
    private var accessToken: String?
    private var accessExpiry = Date.distantPast

    public struct OAuthClient: Sendable { public let id: String; public let secret: String }

    public enum Problem: LocalizedError {
        case noClientFile, consentFailed(String), noRefreshToken, invalidGrant
        public var errorDescription: String? {
            switch self {
            case .noClientFile: return "Missing google-oauth.json in ~/Library/Application Support/Plaza (Session 0, step 3)"
            case .consentFailed(let w): return "Google consent didn't finish: \(w)"
            case .noRefreshToken: return "Not connected to the YouTube API yet (run: plaza-spike youtube api)"
            case .invalidGrant: return "Google revoked Plaza's API access — one consent click fixes it"
            }
        }
    }

    public init() {}

    /// The JSON Google gives for a Desktop OAuth client: {"installed":{"client_id":…,"client_secret":…}}.
    public static func loadClient() throws -> OAuthClient {
        guard let d = try? Data(contentsOf: Paths.googleOAuthClient), let j = try? JSONValue.parse(d),
              let inst = j["installed"] ?? j["web"], let id = inst["client_id"]?.string else { throw Problem.noClientFile }
        return OAuthClient(id: id, secret: inst["client_secret"]?.string ?? "")
    }

    // MARK: Consent (loopback + PKCE). The app uses ASWebAuthenticationSession; the spike uses the default browser.

    public func connect(log: @Sendable (String) -> Void) async throws {
        let client = try Self.loadClient()
        let verifier = Self.randomURLSafe(64)
        let challenge = Self.base64url(Data(SHA256File.hex(of: Data(verifier.utf8)).hexBytes))
        let state = Self.randomURLSafe(24)
        let receiver = try LoopbackReceiver()
        let port = try await receiver.start()
        let redirect = "http://127.0.0.1:\(port)"
        var c = URLComponents(string: "https://accounts.google.com/o/oauth2/v2/auth")!
        c.queryItems = [
            .init(name: "client_id", value: client.id), .init(name: "redirect_uri", value: redirect),
            .init(name: "response_type", value: "code"), .init(name: "scope", value: Self.scope),
            .init(name: "code_challenge", value: challenge), .init(name: "code_challenge_method", value: "S256"),
            .init(name: "access_type", value: "offline"), .init(name: "prompt", value: "consent"),
            .init(name: "state", value: state),
        ]
        log("Opening Google consent in your browser…")
        await MainActor.run { _ = NSWorkspace.shared.open(c.url!) }
        let query = try await receiver.waitForQuery(timeout: 300)
        guard query["state"] == state else { throw Problem.consentFailed("state mismatch") }
        guard let code = query["code"] else { throw Problem.consentFailed(query["error"] ?? "no code") }

        let tok = try await tokenRequest([
            "code": code, "client_id": client.id, "client_secret": client.secret,
            "redirect_uri": redirect, "grant_type": "authorization_code", "code_verifier": verifier,
        ])
        guard let refresh = tok["refresh_token"]?.string else { throw Problem.consentFailed("no refresh token") }
        Secrets.set(refresh, for: .googleRefresh)
        accessToken = tok["access_token"]?.string
        accessExpiry = Date().addingTimeInterval((tok["expires_in"]?.double ?? 3600) - 60)
        log("Connected. Refresh token saved in Keychain (this Mac only).")
    }

    private func tokenRequest(_ form: [String: String]) async throws -> JSONValue {
        var r = URLRequest(url: URL(string: "https://oauth2.googleapis.com/token")!)
        r.httpMethod = "POST"
        r.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        r.httpBody = form.map { "\($0.key)=\($0.value.addingPercentEncoding(withAllowedCharacters: .alphanumerics) ?? "")" }
            .joined(separator: "&").data(using: .utf8)
        do { return try await Net.shared.json(r) }
        catch Net.Failure.http(400, _) { throw Problem.invalidGrant }
    }

    private func token() async throws -> String {
        if let t = accessToken, accessExpiry > Date() { return t }
        guard let refresh = Secrets.get(.googleRefresh) else { throw Problem.noRefreshToken }
        let client = try Self.loadClient()
        let tok = try await tokenRequest(["refresh_token": refresh, "client_id": client.id,
                                          "client_secret": client.secret, "grant_type": "refresh_token"])
        guard let t = tok["access_token"]?.string else { throw Problem.invalidGrant }
        accessToken = t
        accessExpiry = Date().addingTimeInterval((tok["expires_in"]?.double ?? 3600) - 60)
        return t
    }

    // MARK: Calls

    private func get(_ path: String, _ q: [String: String]) async throws -> JSONValue {
        var c = URLComponents(url: base.appendingPathComponent(path), resolvingAgainstBaseURL: false)!
        c.queryItems = q.map { URLQueryItem(name: $0.key, value: $0.value) }
        var r = URLRequest(url: c.url!)
        r.setValue("Bearer \(try await token())", forHTTPHeaderField: "Authorization")
        return try await Net.shared.json(r)
    }

    /// Pages through a list endpoint (50 per page, 1 unit per page).
    private func all(_ path: String, _ q: [String: String], max: Int) async throws -> [JSONValue] {
        var out: [JSONValue] = []
        var page: String?
        repeat {
            var qq = q; qq["maxResults"] = String(min(50, max))
            if let page { qq["pageToken"] = page }
            let j = try await get(path, qq)
            out += j["items"]?.array ?? []
            page = j["nextPageToken"]?.string
        } while page != nil && out.count < max
        return out
    }

    public struct Channel: Codable, Sendable { public let id: String; public let title: String; public var picture: URL? }
    public struct Playlist: Sendable { public let id: String; public let title: String; public let count: Int }

    public func subscriptions() async throws -> [Channel] {
        try await all("subscriptions", ["part": "snippet", "mine": "true", "order": "alphabetical"], max: 2000).compactMap {
            guard let id = $0["snippet"]?["resourceId"]?["channelId"]?.string else { return nil }
            return Channel(id: id, title: $0["snippet"]?["title"]?.string ?? "", picture: Self.picture($0["snippet"]))
        }
    }

    private static func picture(_ snippet: JSONValue?) -> URL? {
        let t = snippet?["thumbnails"]
        return (t?["high"] ?? t?["medium"] ?? t?["default"])?["url"]?.string.flatMap(URL.init)
    }

    /// Round pictures of channels Adam doesn't follow (1 unit per 50).
    public func channelPictures(_ ids: [String]) async throws -> [String: URL] {
        var out: [String: URL] = [:]
        for k in stride(from: 0, to: ids.count, by: 50) {
            let j = try await get("channels", ["part": "snippet", "id": ids[k..<min(k + 50, ids.count)].joined(separator: ","), "maxResults": "50"])
            for c in j["items"]?.array ?? [] { if let id = c["id"]?.string, let u = Self.picture(c["snippet"]) { out[id] = u } }
        }
        return out
    }

    public func myPlaylists() async throws -> [Playlist] {
        try await all("playlists", ["part": "snippet,contentDetails", "mine": "true"], max: 1000).compactMap {
            guard let id = $0["id"]?.string else { return nil }
            return Playlist(id: id, title: $0["snippet"]?["title"]?.string ?? "",
                            count: $0["contentDetails"]?["itemCount"]?.int ?? 0)
        }
    }

    /// "UC…" channel id → "UULF…" long-form uploads playlist (undocumented prefix; fall back to "UU…" + filter).
    public static func longFormPlaylist(channelID: String) -> String {
        channelID.hasPrefix("UC") ? "UULF" + channelID.dropFirst(2) : channelID
    }

    public func playlistItems(_ playlistID: String, max: Int = 25) async throws -> [Item] {
        try await all("playlistItems", ["part": "snippet,contentDetails", "playlistId": playlistID], max: max).compactMap {
            guard let vid = $0["contentDetails"]?["videoId"]?.string else { return nil }
            let s = $0["snippet"]
            var i = Item(source: .youtube, sourceID: vid, title: s?["title"]?.string ?? "",
                         creator: s?["videoOwnerChannelTitle"]?.string ?? s?["channelTitle"]?.string ?? "",
                         creatorID: s?["videoOwnerChannelId"]?.string,
                         published: ($0["contentDetails"]?["videoPublishedAt"]?.string).flatMap { ISO8601DateFormatter().date(from: $0) },
                         pageURL: URL(string: "https://www.youtube.com/watch?v=\(vid)"))
            i.thumbnail = URL(string: "https://i.ytimg.com/vi/\(vid)/mqdefault.jpg")
            i.playlists = [playlistID]
            return i
        }
    }

    public struct Details: Sendable { public let duration: TimeInterval?; public let language: String?; public let live: Bool }

    /// Durations + audio language for up to 50 ids per call (1 unit per call).
    public func videoDetails(_ ids: [String]) async throws -> [String: Details] {
        var out: [String: Details] = [:]
        for chunk in stride(from: 0, to: ids.count, by: 50).map({ Array(ids[$0..<min($0 + 50, ids.count)]) }) {
            let j = try await get("videos", ["part": "contentDetails,snippet", "id": chunk.joined(separator: ","), "maxResults": "50"])
            for v in j["items"]?.array ?? [] {
                guard let id = v["id"]?.string else { continue }
                let lang = v["snippet"]?["defaultAudioLanguage"]?.string ?? v["snippet"]?["defaultLanguage"]?.string
                out[id] = Details(duration: (v["contentDetails"]?["duration"]?.string).flatMap(Self.isoDuration),
                                  language: lang, live: (v["snippet"]?["liveBroadcastContent"]?.string ?? "none") != "none")
            }
        }
        return out
    }

    /// "PT1H2M3S" → 3723.
    public static func isoDuration(_ s: String) -> TimeInterval? {
        guard s.hasPrefix("P") else { return nil }
        var total = 0.0, num = "", inTime = false
        for ch in s.dropFirst() {
            if ch == "T" { inTime = true; continue }
            if ch.isNumber || ch == "." { num.append(ch); continue }
            let v = Double(num) ?? 0; num = ""
            switch ch {
            case "D": total += v * 86400
            case "H": total += v * 3600
            case "M": total += inTime ? v * 60 : v * 2_592_000
            case "S": total += v
            default: break
            }
        }
        return total
    }

    // MARK: Helpers

    static func randomURLSafe(_ n: Int) -> String {
        var b = [UInt8](repeating: 0, count: n)
        _ = SecRandomCopyBytes(kSecRandomDefault, n, &b)
        return base64url(Data(b))
    }

    static func base64url(_ d: Data) -> String {
        d.base64EncodedString().replacingOccurrences(of: "+", with: "-").replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "=", with: "")
    }
}

extension String {
    /// "a1b2…" → bytes.
    var hexBytes: [UInt8] {
        var out: [UInt8] = []
        var it = makeIterator()
        while let a = it.next(), let b = it.next() {
            if let v = UInt8(String([a, b]), radix: 16) { out.append(v) }
        }
        return out
    }
}

/// One-shot HTTP listener on 127.0.0.1 for the OAuth redirect (desktop loopback flow).
final class LoopbackReceiver: @unchecked Sendable {
    private let listener: NWListener
    private var continuation: CheckedContinuation<[String: String], Error>?
    private let lock = NSLock()

    init() throws {
        let params = NWParameters.tcp
        params.requiredLocalEndpoint = NWEndpoint.hostPort(host: "127.0.0.1", port: .any)
        listener = try NWListener(using: params)
    }

    func start() async throws -> UInt16 {
        try await withCheckedThrowingContinuation { (c: CheckedContinuation<UInt16, Error>) in
            var resumed = false
            listener.stateUpdateHandler = { [weak self] state in
                guard let self, !resumed else { return }
                switch state {
                case .ready: resumed = true; c.resume(returning: self.listener.port?.rawValue ?? 0)
                case .failed(let e): resumed = true; c.resume(throwing: e)
                default: break
                }
            }
            listener.newConnectionHandler = { [weak self] conn in self?.handle(conn) }
            listener.start(queue: .global())
        }
    }

    func waitForQuery(timeout: TimeInterval) async throws -> [String: String] {
        try await withCheckedThrowingContinuation { c in
            lock.lock(); continuation = c; lock.unlock()
            DispatchQueue.global().asyncAfter(deadline: .now() + timeout) { [weak self] in
                self?.finish(.failure(YouTubeAPI.Problem.consentFailed("timed out")))
            }
        }
    }

    private func handle(_ conn: NWConnection) {
        conn.start(queue: .global())
        conn.receive(minimumIncompleteLength: 1, maximumLength: 16_384) { [weak self] data, _, _, _ in
            let req = String(decoding: data ?? Data(), as: UTF8.self)
            let line = req.split(separator: "\r\n").first ?? ""
            let path = line.split(separator: " ").dropFirst().first.map(String.init) ?? "/"
            var q: [String: String] = [:]
            for item in URLComponents(string: "http://x\(path)")?.queryItems ?? [] { q[item.name] = item.value }
            let body = "<html><body style='font-family:-apple-system;background:#21160f;color:#f3e3cc;padding:40px'>Plaza is connected to YouTube. You can close this tab.</body></html>"
            let resp = "HTTP/1.1 200 OK\r\nContent-Type: text/html; charset=utf-8\r\nContent-Length: \(body.utf8.count)\r\nConnection: close\r\n\r\n\(body)"
            conn.send(content: resp.data(using: .utf8), completion: .contentProcessed { _ in conn.cancel() })
            if q["code"] != nil || q["error"] != nil { self?.finish(.success(q)) }
        }
    }

    private func finish(_ r: Result<[String: String], Error>) {
        lock.lock(); let c = continuation; continuation = nil; lock.unlock()
        listener.cancel()
        c?.resume(with: r)
    }
}
