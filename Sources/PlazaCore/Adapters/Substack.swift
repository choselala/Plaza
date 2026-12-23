import AdonisKit
import Foundation

/// Substack: discovery from each publication's public `/feed` (RSS). Paid audio comes from the private podcast feed
/// (Keychain); paid video needs the signed-in WebKit session (app, milestone 2) via `/api/v1/posts/<slug>`.
public struct Substack: Sendable {
    public init() {}

    /// "martyrmade" → https://martyrmade.substack.com/feed ; a custom domain is passed as a full host.
    public static func feedURL(_ publication: String) -> URL {
        if publication.contains(".") { return URL(string: "https://\(publication)/feed")! }
        return URL(string: "https://\(publication).substack.com/feed")!
    }

    /// Only video and audio posts (text posts are hidden in Plaza). In the RSS, media posts carry an enclosure.
    public func mediaPosts(_ publication: String) async throws -> [Item] {
        let (feed, _) = try await Feeds.fetch(Self.feedURL(publication))
        guard let feed else { return [] }
        return Feeds.items(feed, source: .substack).enumerated().compactMap { idx, item in
            let e = feed.entries[idx]
            guard let t = e.enclosureType, t.hasPrefix("audio") || t.hasPrefix("video") else { return nil }
            return item
        }
    }
}

/// Patreon has no patron-side API, so Plaza reads the web app's JSON inside the signed-in in-app session.
/// That needs the app's `WKWebsiteDataStore(forIdentifier:)` for Patreon (milestone 2). This file holds the pieces
/// that don't need a session, plus the request shape so the adapter can be finished against recorded fixtures.
public enum Patreon {
    /// Posts for one campaign, newest first, media only. Fields kept narrow on purpose.
    public static func postsURL(campaignID: String, cursor: String? = nil) -> URL {
        var c = URLComponents(string: "https://www.patreon.com/api/posts")!
        var q: [URLQueryItem] = [
            .init(name: "filter[campaign_id]", value: campaignID),
            .init(name: "filter[contains_exclusive_posts]", value: "true"),
            .init(name: "sort", value: "-published_at"),
            .init(name: "fields[post]", value: "title,published_at,post_type,url,embed,post_file,current_user_can_view"),
            .init(name: "json-api-version", value: "1.0"),
        ]
        if let cursor { q.append(.init(name: "page[cursor]", value: cursor)) }
        c.queryItems = q
        return c.url!
    }

    /// Maps one JSON:API post to an Item, or nil for text/image/poll posts. Embeds (YouTube/Vimeo links) keep the
    /// post as the paid copy but route playback to that site's resolver.
    public static func item(from post: JSONValue, creator: String) -> Item? {
        guard let id = post["id"]?.string, let a = post["attributes"] else { return nil }
        let type = a["post_type"]?.string ?? ""
        let isMedia = ["video_external_file", "video_embed", "audio_file", "audio_embed", "podcast"].contains(type)
            || a["post_file"]?["media_type"]?.string == "video"
        guard isMedia else { return nil }
        let kind: Item.Kind = type.hasPrefix("audio") || type == "podcast" ? .audio : .video
        return Item(source: .patreon, sourceID: id, title: a["title"]?.string ?? "", creator: creator,
                    published: (a["published_at"]?.string).flatMap { ISO8601DateFormatter().date(from: $0) },
                    kind: kind, pageURL: a["url"]?.string.flatMap(URL.init))
    }
}
