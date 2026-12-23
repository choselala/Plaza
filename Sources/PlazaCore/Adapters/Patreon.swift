import AdonisKit
import Foundation

/// Patreon has no patron-side API, so Plaza reads the web app's own JSON inside the signed-in session. Only posts
/// Patreon says Adam can view are listed. Shapes checked on 2026-12-23 against public posts.
public enum Patreon {
    private static func url(_ path: String, _ q: [(String, String)]) -> URL {
        var c = URLComponents(string: "https://www.patreon.com/api/\(path)")!
        c.queryItems = (q + [("json-api-version", "1.0"), ("json-api-use-default-includes", "false")]).map { URLQueryItem(name: $0.0, value: $0.1) }
        return c.url!
    }

    public static let membershipsURL = url("current_user", [
        ("include", "active_memberships.campaign"), ("fields[user]", "full_name"), ("fields[campaign]", "name,avatar_photo_url"),
    ])

    /// Newest posts for one creator.
    public static func postsURL(campaignID: String, count: Int = 20) -> URL {
        url("posts", [
            ("filter[campaign_id]", campaignID), ("filter[is_draft]", "false"), ("sort", "-published_at"), ("page[count]", "\(count)"),
            ("fields[post]", "title,published_at,post_type,url,embed,post_file,image,current_user_can_view"),
        ])
    }

    public static func postURL(_ id: String) -> URL? {
        Int(id) == nil ? nil : url("posts/\(id)", [
            ("fields[post]", "embed,post_file,current_user_can_view"), ("include", "audio"),
            ("fields[media]", "download_url,mimetype,media_type,display"),
        ])
    }

    public static func userName(_ j: JSONValue) -> String? { j["data"]?["attributes"]?["full_name"]?.string }

    public static func campaigns(_ j: JSONValue) -> [(id: String, name: String, picture: URL?)] {
        (j["included"]?.array ?? []).compactMap { i in
            guard i["type"]?.string == "campaign", let id = i["id"]?.string, Int(id) != nil else { return nil }
            return (id, i["attributes"]?["name"]?.string ?? "Patreon", i["attributes"]?["avatar_photo_url"]?.string.flatMap(URL.init))
        }
    }

    /// Maps one JSON:API post to an Item, or nil for text, image and poll posts and for posts Adam can't open.
    /// Embeds (YouTube/Vimeo links) keep the post as the paid copy but play through that site.
    public static func item(from post: JSONValue, creator: String) -> Item? {
        guard let id = post["id"]?.string, let a = post["attributes"] else { return nil }
        if a["current_user_can_view"]?.bool == false { return nil }
        let type = a["post_type"]?.string ?? ""
        let isMedia = ["video_external_file", "video_embed", "audio_file", "audio_embed", "podcast"].contains(type)
            || a["post_file"]?["media_type"]?.string == "video"
        guard isMedia else { return nil }
        let kind: Item.Kind = type.hasPrefix("audio") || type == "podcast" ? .audio : .video
        return Item(source: .patreon, sourceID: id, title: a["title"]?.string ?? "", creator: creator,
                    published: (a["published_at"]?.string).flatMap(isoDate),
                    duration: a["post_file"]?["duration"]?.double,
                    kind: kind, pageURL: a["url"]?.string.flatMap(URL.init),
                    thumbnail: (a["image"]?["large_url"] ?? a["image"]?["url"])?.string.flatMap(URL.init))
    }

    public enum Media: Equatable, Sendable {
        case stream(URL)
        case youtube(String), vimeo(String)     // the post is a link to a video there
        case locked, none
    }

    /// What one post plays, from its own JSON. Used at once, never stored.
    public static func media(_ j: JSONValue) -> Media {
        guard let a = j["data"]?["attributes"] else { return .none }
        if a["current_user_can_view"]?.bool == false { return .locked }
        if let e = a["embed"]?["url"]?.string, let m = embedded(e) { return m }
        let audio = (j["included"]?.array ?? []).first { $0["type"]?.string == "media" }?["attributes"]
        // An image post_file belongs to a text post: only a file known to be audio or video counts.
        let file = a["post_file"]
        let playable = file?["media_type"]?.string == "video" || file?["duration"]?.double != nil
        for s in [playable ? file?["url"]?.string : nil, audio?["display"]?["url"]?.string, audio?["download_url"]?.string] {
            if let s, let u = URL(string: s), u.scheme == "https" { return .stream(u) }
        }
        return .none
    }

    static func embedded(_ s: String) -> Media? {
        guard let c = URLComponents(string: s), let host = c.host?.lowercased() else { return nil }
        let parts = c.path.split(separator: "/").map(String.init)
        func on(_ d: String) -> Bool { host == d || host.hasSuffix("." + d) }
        if on("youtube.com") || on("youtu.be") || on("youtube-nocookie.com") {
            let id = on("youtu.be") ? parts.first
                : c.queryItems?.first { $0.name == "v" }?.value ?? (["embed", "live", "shorts"].contains(parts.first ?? "") && parts.count > 1 ? parts[1] : nil)
            guard let id, id.range(of: "^[A-Za-z0-9_-]{11}$", options: .regularExpression) != nil else { return nil }
            return .youtube(id)
        }
        if on("vimeo.com"), let i = parts.firstIndex(where: { Int($0) != nil }) {
            let hash = c.queryItems?.first { $0.name == "h" }?.value ?? (parts.count > i + 1 ? parts[i + 1] : nil)
            let id = hash.map { "\(parts[i]):\($0)" } ?? parts[i]
            return Vimeo.embedURL(id) == nil ? nil : .vimeo(id)
        }
        return nil
    }
}
