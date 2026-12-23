import AdonisKit
import Foundation

/// Substack: the list of publications comes from the signed-in session (`/api/v1/subscriptions/page_v2`), each publication's
/// posts from its public archive (no cookies sent), and one post's media from the session at play time.
public struct Substack: Sendable {
    public struct Publication: Equatable, Sendable {
        public var id: String
        public var name: String
        public var subdomain: String
        public var paid: Bool
        public var picture: URL?
        public init(id: String, name: String, subdomain: String, paid: Bool, picture: URL? = nil) {
            self.id = id; self.name = name; self.subdomain = subdomain; self.paid = paid; self.picture = picture
        }
    }

    private let net: Net
    public init(net: Net = .shared) { self.net = net }

    /// The request Substack's own site makes, one page at a time.
    public static func subscriptionsURL(cursor: String? = nil) -> URL {
        var c = URLComponents(string: "https://substack.com/api/v1/subscriptions/page_v2")!
        if let cursor { c.queryItems = [URLQueryItem(name: "cursor", value: cursor)] }
        return c.url!
    }

    /// Where the next page starts; nil on the last one.
    public static func nextCursor(_ j: JSONValue) -> String? { j["nextCursor"]?.string.flatMap { $0.isEmpty ? nil : $0 } }

    /// Publications in the signed-in list. A plan counts as paid only when Substack says so; an unknown word is free.
    public static func publications(_ j: JSONValue) -> [Publication] {
        var paid = Set<String>(), active = Set<String>()
        for s in j["subscriptions"]?.array ?? [] {
            guard let id = s["publication_id"]?.string else { continue }
            active.insert(id)
            let state = s["membership_state"]?.string ?? ""
            if state == "subscribed" || state == "comp" || state == "gift" { paid.insert(id) }
        }
        return (j["publications"]?.array ?? []).compactMap { p in
            guard let id = p["id"]?.string, active.contains(id),
                  let sub = p["subdomain"]?.string, isSubdomain(sub) else { return nil }
            return Publication(id: id, name: p["name"]?.string ?? sub, subdomain: sub, paid: paid.contains(id), picture: p["logo_url"]?.string.flatMap(URL.init))
        }
    }

    static func isSubdomain(_ s: String) -> Bool { s.range(of: "^[A-Za-z0-9-]+$", options: .regularExpression) != nil }

    /// The newest audio and video posts Adam can open. Text posts are hidden in Plaza.
    /// 25 posts a page, text ones included.
    public func mediaPosts(_ p: Publication, pages: Int = 1) async throws -> [Item] {
        var out: [Item] = [], cursor: String?
        for n in 0..<pages {
            var c = URLComponents(string: "https://\(p.subdomain).substack.com/api/v1/archive")!
            c.queryItems = [URLQueryItem(name: "sort", value: "new"), URLQueryItem(name: "limit", value: "25")] + (cursor.map { [URLQueryItem(name: "cursor", value: $0)] } ?? [])
            do {
                let j = try JSONValue.parse(try await net.get(c.url!).0)
                out += Self.items(j, from: p)
                cursor = Self.nextCursor(j)
            } catch where n > 0 { break }       // the first page is worth keeping
            if cursor == nil { break }
        }
        return out
    }

    public static func items(_ j: JSONValue, from p: Publication) -> [Item] {
        (j["posts"]?.array ?? j.array ?? []).compactMap { post in
            guard let id = post["id"]?.string, Int(id) != nil, let title = post["title"]?.string, !title.isEmpty else { return nil }
            let video = post["videoUpload"]?["id"]?.string ?? post["video_upload_id"]?.string
            guard video != nil || post["podcast_url"]?.string?.isEmpty == false else { return nil }
            // Free plans see only what's open to everyone or to free subscribers.
            guard p.paid || ["everyone", "only_free"].contains(post["audience"]?.string ?? "") else { return nil }
            return Item(source: .substack, sourceID: id, title: title, creator: p.name, creatorID: p.id,
                        published: post["post_date"]?.string.flatMap(isoDate),
                        duration: post["podcast_duration"]?.double ?? post["videoUpload"]?["duration"]?.double,
                        kind: video == nil ? .audio : .video,
                        pageURL: post["canonical_url"]?.string.flatMap(URL.init),
                        thumbnail: post["cover_image"]?.string.flatMap(URL.init))
        }
    }

    public static func postURL(_ id: String) -> URL? {
        Int(id) == nil ? nil : URL(string: "https://substack.com/api/v1/posts/by-id/\(id)")
    }

    /// Where one post's media is, from the by-id answer. Used at once, never stored.
    public static func media(_ j: JSONValue) -> URL? {
        let post = j["post"] ?? j
        if let v = post["videoUpload"]?["id"]?.string ?? post["video_upload_id"]?.string, UUID(uuidString: v) != nil {
            return URL(string: "https://substack.com/api/v1/video/upload/\(v)/src?type=hls")
        }
        guard let u = post["podcast_url"]?.string.flatMap(URL.init), u.scheme == "https" else { return nil }
        return u
    }
}

/// "2026-12-22T18:13:28.643Z" or without the fraction.
func isoDate(_ s: String) -> Date? {
    let f = ISO8601DateFormatter()
    if let d = f.date(from: s) { return d }
    f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
    return f.date(from: s)
}
