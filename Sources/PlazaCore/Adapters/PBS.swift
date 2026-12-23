import AdonisKit
import Foundation

/// PBS: what its site's own list answers mean. The signed-in session fetches Adam's lists; a show's episodes are public.
/// Playing always goes through PBS's page and player (audit finding 5), so there is no stream here.
public enum PBS {
    public struct Show: Equatable, Sendable { public var slug: String, title: String }

    private static let site = "https://www.pbs.org"
    /// Continue Watching first, then the videos saved to My List.
    public static let videoLists = [URL(string: site + "/api/profile/continue-watching/")!, URL(string: site + "/api/profile/my-list-videos/")!]
    public static let showList = URL(string: site + "/api/profile/my-list-shows/")!

    static func isSlug(_ s: String) -> Bool { s.range(of: "^[A-Za-z0-9_-]+$", options: .regularExpression) != nil }

    public static func videoURL(_ slug: String) -> URL? { isSlug(slug) ? URL(string: "\(site)/video/\(slug)/") : nil }
    public static func showURL(_ slug: String) -> URL? { isSlug(slug) ? URL(string: "\(site)/show/\(slug)/") : nil }
    public static func episodesURL(show: String, season: String) -> URL? {
        isSlug(show) && UUID(uuidString: season) != nil ? URL(string: "\(site)/api/show/\(show)/season/\(season)/episodes/") : nil
    }

    /// Every playable video in an answer, in its order. The lists wrap videos differently, so this looks for the videos themselves.
    public static func videos(_ j: JSONValue, fullOnly: Bool = false) -> [Item] {
        var out: [Item] = []
        walk(j) { v in
            guard v["legacy_tp_media_id"] != nil else { return false }
            guard let slug = v["slug"]?.string, let page = videoURL(slug), let title = v["title"]?.string, !title.isEmpty,
                  !fullOnly || v["video_type"]?.string == "full_length",
                  v["availability"]?.string.map({ $0 == "available" }) ?? true else { return true }
            let show = v["show"] ?? v["parent"]?["season"]?["show"] ?? v["parent"]?["show"] ?? (v["parent"]?["resource_type"]?.string == "show" ? v["parent"] : nil)
            let art = v["images"]?["asset-mezzanine-16x9"]?.string ?? v["image"]?.string
            if !out.contains(where: { $0.sourceID == slug }) {
                out.append(Item(source: .pbs, sourceID: slug, title: title, creator: show?["title"]?.string ?? "PBS", creatorID: show?["slug"]?.string,
                                published: v["premiere_date"]?.string.flatMap { ISO8601DateFormatter().date(from: $0) },
                                duration: v["duration"]?.double, pageURL: page,
                                thumbnail: art.flatMap(URL.init).flatMap { $0.scheme == "https" ? $0 : nil }))
            }
            return true
        }
        return out
    }

    public static func shows(_ j: JSONValue) -> [Show] {
        var out: [Show] = []
        walk(j) { v in
            guard v["item_type"]?.string == "show" || v["resource_type"]?.string == "show" else { return false }
            if let s = v["slug"]?.string, isSlug(s), !out.contains(where: { $0.slug == s }) { out.append(Show(slug: s, title: v["title"]?.string ?? s)) }
            return true
        }
        return out
    }

    /// The newest season named in a show's public page.
    public static func newestSeason(_ page: String) -> String? {
        let re = #/\\?"ordinal\\?":(\d+),\\?"item_type\\?":\\?"season\\?",\\?"cid\\?":\\?"([0-9a-f-]{36})/#
        return page.matches(of: re).max { (Int($0.1) ?? 0) < (Int($1.1) ?? 0) }.map { String($0.2) }
    }

    /// `f` returns true when it has dealt with an object, which stops the search inside it.
    private static func walk(_ j: JSONValue, _ f: (JSONValue) -> Bool) {
        if let a = j.array { a.forEach { walk($0, f) } }
        else if let o = j.object, !f(j) { o.sorted { $0.key < $1.key }.forEach { walk($0.value, f) } }
    }
}
