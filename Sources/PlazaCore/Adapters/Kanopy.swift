import AdonisKit
import Foundation

/// Kanopy: what its site's own answers mean. The signed-in session asks for Adam's two lists and his ticket count, nothing
/// else. Films play only on Kanopy's own watch page (FairPlay), so there is no stream here.
public enum Kanopy {
    public struct Membership: Equatable, Sendable {
        public var domainID: String         // the library's number
        public var library: String          // its name in addresses, "banq"
        public var tickets: Int?, monthly: Int?
    }

    private static let site = "https://www.kanopy.com"
    private static let api = site + "/kapi"
    /// Stands for Adam's Kanopy number in these addresses. The session's page fills it in from its own cookie.
    public static let me = "PLAZA_UID"
    /// Kanopy refuses requests that don't name a version of its site. This is the one these answers were read from.
    public static let siteVersion = "web/prod/6.15.0/2026-12-16-14-05-00"
    public static let handshakeURL = URL(string: api + "/handshake")!
    public static let membershipsURL = URL(string: "\(api)/memberships?userId=\(me)")!
    static let perPage = 15

    static func isNumber(_ s: String) -> Bool { !s.isEmpty && s.utf8.allSatisfy { (48...57).contains($0) } }
    static func isName(_ s: String) -> Bool { s.range(of: "^[A-Za-z0-9_-]+$", options: .regularExpression) != nil }

    public static func historyURL(_ m: Membership) -> URL { URL(string: "\(api)/users/\(me)/history?domainId=\(m.domainID)&isKids=false")! }
    public static func watchlistURL(_ m: Membership) -> URL { URL(string: "\(api)/users/\(me)/watchlist?domainId=\(m.domainID)&isKids=false")! }
    public static func watchlistItemsURL(_ list: String, _ m: Membership, page: Int) -> URL? {
        isNumber(list) || UUID(uuidString: list) != nil
            ? URL(string: "\(api)/watchlists/\(list)/items?domainId=\(m.domainID)&isKids=false&page=\(page)&perPage=\(perPage)") : nil
    }
    public static func accessURL(_ video: String, _ m: Membership) -> URL? {
        isNumber(video) ? URL(string: "\(api)/users/\(me)/history/videos/\(video)/access_expires_in?domainId=\(m.domainID)") : nil
    }
    public static func pageURL(_ video: String, library: String) -> URL? {
        isNumber(video) && isName(library) ? URL(string: "\(site)/en/\(library)/video/\(video)") : nil
    }
    /// The page that plays a film. For a series, Kanopy picks the episode he's at.
    public static func watchURL(_ item: Item) -> URL? {
        let p = item.pageURL?.pathComponents ?? []       // "/", "en", library, "video", number
        guard p.count == 5, isName(p[2]), isNumber(item.sourceID) else { return nil }
        return URL(string: "\(site)/en/\(p[2])/watch/video/\(item.sourceID)")
    }

    /// The library card in use: active, his default one first.
    public static func membership(_ j: JSONValue) -> Membership? {
        let active = (j["list"]?.array ?? j.array ?? []).filter { $0["status"]?.string.map { $0 == "active" } ?? true }
        for m in active.filter({ $0["isDefault"]?.bool == true }) + active {
            if let id = text(m["domainId"]), isNumber(id), let name = m["subdomain"]?.string, isName(name) {
                return Membership(domainID: id, library: name, tickets: m["ticketsAvailable"]?.double.map { Int($0) },
                                  monthly: m["maxTicketsPerMonth"]?.double.map { Int($0) })
            }
        }
        return nil
    }

    public static func watchlistID(_ j: JSONValue) -> String? { text(j["watchlistId"]) }

    /// Films and series in a list's order.
    public static func items(_ j: JSONValue, library: String) -> [Item] {
        var out: [Item] = []
        for entry in j["list"]?.array ?? j.array ?? [] {
            guard let (v, series) = title(entry), let id = text(v["videoId"]), let page = pageURL(id, library: library),
                  let name = v["title"]?.string, !name.isEmpty, !out.contains(where: { $0.sourceID == id }) else { continue }
            let art = v["images"]?["landscapes"], seconds = v["durationSeconds"]?.double
            let picture = ["medium", "large", "small"].lazy.compactMap { art?[$0]?.string }.first
            out.append(Item(source: .kanopy, sourceID: id, title: name, creator: text(v["productionYear"]) ?? (series ? "Series" : "Film"),
                            duration: seconds.flatMap { $0 > 0 ? $0 : nil }, pageURL: page,
                            thumbnail: picture.flatMap(URL.init).flatMap { $0.scheme == "https" ? $0 : nil }))
        }
        return out
    }
    /// Another page after this one? Home shows 60, so My List is read four pages deep at most.
    public static func hasMore(_ j: JSONValue, page: Int) -> Bool { (j["list"]?.array?.count ?? 0) >= perPage && page < 3 }

    /// True only when the answer plainly says he can still watch this film without a new ticket.
    public static func hasAccess(_ j: JSONValue) -> Bool {
        (j.object ?? [:]).contains { k, v in
            let k = k.lowercased()
            return (k.contains("expir") || k.contains("remaining")) && (1..<1e9).contains(v.double ?? 0)      // a bigger number would be a date
        }
    }

    /// A list entry wraps its film as {type: "video", video: {…}}, sometimes twice.
    private static func title(_ j: JSONValue, series: Bool = false, depth: Int = 0) -> (JSONValue, series: Bool)? {
        if j["videoId"] != nil, j["title"] != nil { return (j, series) }
        guard depth < 3, let inner = j["type"]?.string.flatMap({ j[$0] }) ?? j["video"] ?? j["playlist"] ?? j["collection"] else { return nil }
        return title(inner, series: ["playlist", "collection"].contains(j["type"]?.string), depth: depth + 1)
    }
    private static func text(_ j: JSONValue?) -> String? { j?.string ?? j?.double.flatMap { $0 >= 0 && $0 < 1e15 ? String(Int($0)) : nil } }
}
