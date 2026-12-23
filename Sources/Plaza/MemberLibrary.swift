import AVFoundation
import Foundation
import PlazaCore

/// Patreon, Substack, PBS, Podcasts and Kanopy lists, one small cache file each. Titles and page links only: never a stream, a
/// cookie or a feed address.
struct MemberSnapshot: Codable {
    var fetched: Date
    var items: [Item]           // newest first
    var creators: Int
    var pictures: [String: URL]?    // by creator's name
    var problem: String?        // some creators failed while the others worked
}

enum MemberLibrary {
    static let sources: [Source] = [.patreon, .substack, .pbs, .podcasts, .kanopy]

    private static func cacheURL(_ s: Source) -> URL { Paths.support.appendingPathComponent("\(s.rawValue).json") }

    static func loadCaches() -> [Source: MemberSnapshot] {
        let dec = JSONDecoder(); dec.dateDecodingStrategy = .iso8601
        return Dictionary(uniqueKeysWithValues: sources.compactMap { s in
            (try? Data(contentsOf: cacheURL(s))).flatMap { try? dec.decode(MemberSnapshot.self, from: $0) }.map { (s, $0) }
        })
    }

    static func save(_ snap: MemberSnapshot, _ s: Source) {
        let enc = JSONEncoder(); enc.dateEncodingStrategy = .iso8601
        try? Paths.ensure(Paths.support)
        try? enc.encode(snap).write(to: cacheURL(s), options: .atomic)
    }

    static func clearCache(_ s: Source) { try? FileManager.default.removeItem(at: cacheURL(s)) }

    @MainActor static func isConnected(_ s: Source) -> Bool {
        s == .podcasts ? UserDefaults.standard.bool(forKey: "podcastsOn") : SiteSession.of(s)?.isConnected ?? false
    }

    /// Asks the site who is signed in. Returns a name to show, or "" when the site gives none.
    @MainActor static func confirm(_ s: Source) async throws -> String {
        switch s {
        case .patreon: return Patreon.userName(try await SiteSession.patreon.json(Patreon.membershipsURL)) ?? ""
        case .substack: _ = try await SiteSession.substack.json(Substack.subscriptionsURL()); return ""
        case .pbs: _ = try await SiteSession.pbs.json(PBS.videoLists[0]); return ""
        case .kanopy: _ = try await kanopyCard(); return ""
        default: return ""
        }
    }

    /// His library card at Kanopy, with the tickets left on it.
    @MainActor static func kanopyCard() async throws -> Kanopy.Membership {
        guard let m = Kanopy.membership(try await SiteSession.kanopy.json(Kanopy.membershipsURL)) else {
            throw Unplayable(errorDescription: "Kanopy shows no active library card")
        }
        return m
    }

    /// Whether this film is still open from an earlier play, so watching on costs nothing. False when Kanopy doesn't say.
    @MainActor static func kanopyStillOpen(_ item: Item, _ m: Kanopy.Membership) async -> Bool {
        guard let u = Kanopy.accessURL(item.sourceID, m), let j = try? await SiteSession.kanopy.json(u) else { return false }
        return Kanopy.hasAccess(j)
    }

    /// Every publication he subscribes to.
    @MainActor static func publications() async throws -> [Substack.Publication] {
        var found: [Substack.Publication] = [], cursor: String?
        for _ in 0..<10 {
            let j = try await SiteSession.substack.json(Substack.subscriptionsURL(cursor: cursor))
            guard j["publications"]?.array != nil else { throw SiteSession.Problem.unreadable("Substack") }
            found += Substack.publications(j).filter { p in !found.contains { $0.id == p.id } }
            guard let next = Substack.nextCursor(j), next != cursor else { break }
            cursor = next
        }
        return found
    }

    /// `old` fills in for a creator that fails this time.
    @MainActor static func fetch(_ s: Source, old: MemberSnapshot?) async throws -> MemberSnapshot {
        var items: [Item] = [], failed = 0, firstError: Error?, skipped = 0
        func each<T>(_ list: [T], name: (T) -> String, _ get: (T) async throws -> [Item]) async throws {
            for x in list {
                do { items += try await get(x) }
                catch let e as SiteSession.Problem where e == .signedOut(s.displayName) || e == .check(s.displayName) { throw e }
                catch { failed += 1; firstError = firstError ?? error; items += (old?.items ?? []).filter { $0.creator == name(x) } }
            }
            if failed > 0, failed == list.count, let firstError { throw firstError }
        }
        let count: Int
        var pictures: [String: URL] = [:]
        var first: [String] = []        // PBS: what he's watching and saved stays ahead of the newest episodes
        switch s {
        case .patreon:
            let all = Patreon.campaigns(try await SiteSession.patreon.json(Patreon.membershipsURL))
            let list = Array(all.prefix(40)); skipped = all.count - list.count; count = list.count
            for c in list { pictures[c.name] = c.picture }
            try await each(list, name: \.name) { c in
                let j = try await SiteSession.patreon.json(Patreon.postsURL(campaignID: c.id))
                guard let posts = j["data"]?.array else { throw SiteSession.Problem.unreadable("Patreon") }
                return posts.compactMap { Patreon.item(from: $0, creator: c.name) }
            }
        case .substack:
            let found = try await publications()
            let all = found.filter(\.paid) + found.filter { !$0.paid }        // paid ones first
            let list = Array(all.prefix(60)); skipped = all.count - list.count; count = list.count
            for c in list { pictures[c.name] = c.picture }
            let api = Substack()
            try await each(list, name: \.name) { try await api.mediaPosts($0) }
        case .pbs:
            try await each(PBS.videoLists, name: { _ in "" }) { PBS.videos(try await SiteSession.pbs.json($0)) }
            let shows = Array(PBS.shows(try await SiteSession.pbs.json(PBS.showList)).prefix(20))
            count = PBS.videoLists.count + shows.count
            let mine = items; items = []
            // A show that fails is counted, never a reason to lose his own lists.
            try? await each(shows, name: \.title) { s in
                guard let page = PBS.showURL(s.slug) else { return [] }
                let html = String(decoding: try await Net.shared.get(page, expectJSON: false).0, as: UTF8.self)
                guard let season = PBS.newestSeason(html), let u = PBS.episodesURL(show: s.slug, season: season) else { throw SiteSession.Problem.unreadable("PBS") }
                return Array(PBS.videos(try await SiteSession.pbs.json(u), fullOnly: true).prefix(10))
            }
            first = mine.map(\.id).reduce(into: []) { if !$0.contains($1) { $0.append($1) } }     // often in both lists
            items = mine + items
        case .kanopy:
            let card = try await kanopyCard(), site = SiteSession.kanopy
            var all = Kanopy.items(try await site.json(Kanopy.historyURL(card)), library: card.library)     // Continue Watching first
            if let list = Kanopy.watchlistID(try await site.json(Kanopy.watchlistURL(card))) {
                for page in 0... {
                    guard let u = Kanopy.watchlistItemsURL(list, card, page: page) else { break }
                    let j = try await site.json(u)
                    all += Kanopy.items(j, library: card.library).filter { new in !all.contains { $0.id == new.id } }
                    if !Kanopy.hasMore(j, page: page) { break }
                }
            }
            return MemberSnapshot(fetched: Date(), items: all, creators: 2)
        case .podcasts:
            let l = try await Task.detached { try ApplePodcasts.library() }.value
            return MemberSnapshot(fetched: Date(), items: l.items, creators: l.shows, pictures: l.pictures)       // already in order
        default: return MemberSnapshot(fetched: Date(), items: [], creators: 0)
        }
        var seen = Set<String>()
        items = items.filter { seen.insert($0.id).inserted }.sorted { ($0.published ?? .distantPast) > ($1.published ?? .distantPast) }
        items = first.compactMap { id in items.first { $0.id == id } } + items.filter { !first.contains($0.id) }
        let notes = [failed > 0 ? "\(failed) of \(count) didn't load" : nil, skipped > 0 ? "\(skipped) more not read" : nil].compactMap { $0 }
        return MemberSnapshot(fetched: Date(), items: items, creators: count, pictures: pictures, problem: notes.isEmpty ? nil : notes.joined(separator: " · "))
    }

    /// `headers` and `options` are what the asset was made with, for a second look at its playlist.
    enum Playable { case asset(AVURLAsset, headers: [String: String] = [:], options: [String: Any] = [:]), other(Item) }

    /// Only a playlist has versions to choose from; a plain file is what it is.
    static func isPlaylist(_ u: URL) -> Bool { u.pathExtension.lowercased() == "m3u8" || u.query()?.contains("type=hls") == true }

    struct Unplayable: LocalizedError { let errorDescription: String? }

    /// Finds one item's stream at play time; `other` is a post that links to a YouTube or Vimeo video.
    @MainActor static func resolve(_ item: Item) async throws -> Playable {
        func elsewhere(_ s: Source, _ id: String, _ page: String) -> Playable {
            .other(Item(source: s, sourceID: id, title: item.title, creator: item.creator, published: item.published,
                        duration: item.duration, pageURL: URL(string: page), thumbnail: item.thumbnail))
        }
        switch item.source {
        case .patreon:
            guard let u = Patreon.postURL(item.sourceID) else { break }
            switch Patreon.media(try await SiteSession.patreon.json(u)) {
            case .stream(let s):
                // Patreon's video host only answers players that say they come from patreon.com, as its own page does.
                let headers = ["Referer": "https://www.patreon.com/"], options = ["AVURLAssetHTTPHeaderFieldsKey": headers]
                return .asset(AVURLAsset(url: s, options: options), headers: headers, options: options)
            case .youtube(let id): return elsewhere(.youtube, id, "https://www.youtube.com/watch?v=\(id)")
            case .vimeo(let id): return elsewhere(.vimeo, id, "https://vimeo.com/\(id.replacingOccurrences(of: ":", with: "/"))")
            case .locked: throw Unplayable(errorDescription: "Your Patreon membership doesn't include this post")
            case .none: break
            }
        case .substack:
            guard let u = Substack.postURL(item.sourceID), let s = Substack.media(try await SiteSession.substack.json(u)) else { break }
            let own = await SiteSession.substack.cookies().filter { $0.domain.hasSuffix("substack.com") }
            return .asset(AVURLAsset(url: s, options: [AVURLAssetHTTPCookiesKey: own]), options: [AVURLAssetHTTPCookiesKey: own])
        case .podcasts:
            let id = item.sourceID
            return .asset(AVURLAsset(url: try await Task.detached { try ApplePodcasts.stream(id) }.value))
        default: break
        }
        throw Unplayable(errorDescription: "No video or audio found in this post")
    }
}
