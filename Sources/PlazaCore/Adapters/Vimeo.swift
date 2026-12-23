import AdonisKit
import Foundation

/// Vimeo: official API with a personal access token (Session 0, step 4) for lists; playback through the
/// `player.vimeo.com` config, which kept working when yt-dlp's anonymous client died (July 2026).
public struct Vimeo: Sendable {
    public enum Problem: LocalizedError {
        case noToken
        public var errorDescription: String? { "No Vimeo token in Keychain (Session 0, step 4)" }
    }

    private let api = URL(string: "https://api.vimeo.com/")!
    public init() {}

    private func get(_ path: String, _ q: [String: String] = [:]) async throws -> JSONValue {
        guard let token = Secrets.get(.vimeoToken) else { throw Problem.noToken }
        var c = URLComponents(url: api.appendingPathComponent(path), resolvingAgainstBaseURL: false)!
        if !q.isEmpty { c.queryItems = q.map { URLQueryItem(name: $0.key, value: $0.value) } }
        var r = URLRequest(url: c.url!)
        r.setValue("bearer \(token)", forHTTPHeaderField: "Authorization")
        r.setValue("application/vnd.vimeo.*+json;version=3.4", forHTTPHeaderField: "Accept")
        return try await Net.shared.json(r)
    }

    /// `/me/feed` (follows), `/me/likes`, `/me/watchlater`.
    public func list(_ which: String, perPage: Int = 25) async throws -> [Item] {
        let j = try await get("me/\(which)", ["per_page": String(perPage),
                                              "fields": "uri,name,duration,created_time,link,user.name,user.uri,pictures.base_link,clip.uri,clip.name,clip.duration,clip.created_time,clip.link,clip.user.name,clip.pictures.base_link"])
        return (j["data"]?.array ?? []).compactMap { raw in
            let v = raw["clip"] ?? raw                       // /me/feed wraps the video in "clip"
            guard let uri = v["uri"]?.string, let id = uri.split(separator: "/").last.map(String.init) else { return nil }
            var i = Item(source: .vimeo, sourceID: id, title: v["name"]?.string ?? "",
                         creator: v["user"]?["name"]?.string ?? "", creatorID: v["user"]?["uri"]?.string,
                         published: (v["created_time"]?.string).flatMap { ISO8601DateFormatter().date(from: $0) },
                         duration: v["duration"]?.double, pageURL: v["link"]?.string.flatMap(URL.init))
            i.thumbnail = v["pictures"]?["base_link"]?.string.flatMap(URL.init)
            return i
        }
    }

    /// Player config → HLS master (AVPlayer). Resolved at play time only; `referer` = the embedding page when needed.
    public func resolve(_ id: String, referer: URL? = nil) async throws -> URL {
        var headers: [String: String] = [:]
        if let referer { headers["Referer"] = referer.absoluteString }
        let (d, _) = try await Net.shared.get(URL(string: "https://player.vimeo.com/video/\(id)/config")!, headers: headers)
        let j = try JSONValue.parse(d)
        let hls = j["request"]?["files"]?["hls"]
        let cdn = hls?["default_cdn"]?.string ?? ""
        if let u = hls?["cdns"]?[cdn]?["url"]?.string ?? hls?["cdns"]?.object?.values.first?["url"]?.string, let url = URL(string: u) {
            return url
        }
        if let p = j["request"]?["files"]?["progressive"]?.array?.max(by: { ($0["height"]?.int ?? 0) < ($1["height"]?.int ?? 0) }),
           let u = p["url"]?.string, let url = URL(string: u) { return url }
        throw Net.Failure.http(204, host: "player.vimeo.com")
    }
}
