import AdonisKit
import Foundation

/// Vimeo: official API with a personal access token (Session 0, step 4) for lists; playback in Vimeo's own embedded player.
public struct Vimeo: Sendable {
    public enum Problem: LocalizedError {
        case noToken, badToken, embedOff, gone
        public var errorDescription: String? {
            switch self {
            case .noToken: return "No Vimeo token yet (Settings → Accounts)"
            case .badToken: return "Vimeo didn't accept this token. Generate it as \u{201C}Authenticated (you)\u{201D}."
            case .embedOff: return "Vimeo only plays this one on its own page."
            case .gone: return "This video is no longer on Vimeo."
            }
        }
    }

    private let api = URL(string: "https://api.vimeo.com/")!
    private let net: Net
    public init(net: Net = .shared) { self.net = net }

    /// The account name behind a token. Settings calls this before saving a pasted one.
    public func accountName(token: String) async throws -> String {
        try await get("me", ["fields": "name"], token: token)["name"]?.string ?? "Vimeo"
    }

    private func get(_ path: String, _ q: [String: String] = [:], token given: String? = nil) async throws -> JSONValue {
        guard let token = given ?? Secrets.get(.vimeoToken) else { throw Problem.noToken }
        var c = URLComponents(url: api.appendingPathComponent(path), resolvingAgainstBaseURL: false)!
        if !q.isEmpty { c.queryItems = q.map { URLQueryItem(name: $0.key, value: $0.value) } }
        var r = URLRequest(url: c.url!)
        r.setValue("bearer \(token)", forHTTPHeaderField: "Authorization")
        r.setValue("application/vnd.vimeo.*+json;version=3.4", forHTTPHeaderField: "Accept")
        do { return try await net.json(r) }
        catch Net.Failure.signedOut { throw Problem.badToken }
    }

    /// `/me/feed` (follows), `/me/likes`, `/me/watchlater`.
    public func list(_ which: String, perPage: Int = 25) async throws -> [Item] {
        let j = try await get("me/\(which)", ["per_page": String(perPage),
                                              "fields": "uri,name,duration,created_time,link,user.name,user.uri,pictures.base_link,clip.uri,clip.name,clip.duration,clip.created_time,clip.link,clip.user.name,clip.pictures.base_link"])
        return Self.items(j)
    }

    static func items(_ j: JSONValue) -> [Item] {
        (j["data"]?.array ?? []).compactMap { raw in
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

    /// Vimeo's own embedded player for a video. The undocumented `/config`
    /// lookup used before now refuses anything that isn't that player (2026-12-23: 403 for ordinary public videos).
    /// Unlisted videos come back from the API as "123:abc"; the player wants the second half as `h`.
    public static func embedURL(_ id: String, startAt: Double? = nil) -> URL? {
        let p = id.split(separator: ":").map(String.init)
        guard let n = p.first, !n.isEmpty, n.allSatisfy({ $0.isASCII && $0.isNumber }),
              p.dropFirst().allSatisfy({ $0.allSatisfy { $0.isASCII && ($0.isLetter || $0.isNumber) } }) else { return nil }
        var c = URLComponents(string: "https://player.vimeo.com/video/\(n)")
        c?.queryItems = (p.count > 1 ? [URLQueryItem(name: "h", value: p[1])] : [])
            + [("autoplay", "1"), ("controls", "0"), ("dnt", "1"), ("title", "0"), ("byline", "0"), ("portrait", "0")].map { URLQueryItem(name: $0.0, value: $0.1) }
        if let startAt, startAt > 5 { c?.fragment = "t=\(Int(startAt))s" }
        return c?.url
    }
}
