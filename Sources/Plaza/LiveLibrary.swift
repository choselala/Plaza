import Foundation
import PlazaCore

/// Live YouTube library (milestone 2). Lists only: stream URLs are never stored.
/// - Subscriptions: newest long-form uploads (UULF playlists) via the Data API.
/// - Watch Later: yt-dlp flat list with the Safari cookie jar (the API can't read Watch Later).
/// - Random 10 pools: first 50 items of each own playlist + Watch Later; Spin picks locally, no network.
/// Cached to Application Support/Plaza/library.json so launch is instant.
struct LibrarySnapshot: Codable {
    struct Pool: Codable { var title: String; var items: [Item] }
    var fetched: Date
    var subscriptions: [Item]
    var watchLater: [Item]
    var pools: [Pool]
    var channels: [YouTubeAPI.Channel]? // everyone he follows, for Creators
    var more: [Item]?                   // their newest that don't fit in Subscriptions
    var watchLaterProblem: String?      // set when Watch Later couldn't be read; the list is then the last good one
}

enum LiveLibrary {
    static var cacheURL: URL { Paths.support.appendingPathComponent("library.json") }
    static var isConnected: Bool { Secrets.get(.googleRefresh) != nil }

    static func loadCache() -> LibrarySnapshot? {
        guard let d = try? Data(contentsOf: cacheURL) else { return nil }
        let dec = JSONDecoder(); dec.dateDecodingStrategy = .iso8601
        return try? dec.decode(LibrarySnapshot.self, from: d)
    }

    static func save(_ s: LibrarySnapshot) {
        let enc = JSONEncoder(); enc.dateEncodingStrategy = .iso8601
        try? Paths.ensure(Paths.support)
        try? enc.encode(s).write(to: cacheURL, options: .atomic)
    }

    private static func isDead(_ i: Item) -> Bool {
        i.title == "Private video" || i.title == "Deleted video" || i.sourceID.isEmpty
    }

    /// Runs `work` over `inputs` with at most `width` in flight; failures are dropped.
    private static func throttled<T: Sendable, R: Sendable>(_ inputs: [T], width: Int, _ work: @escaping @Sendable (T) async throws -> R) async -> [R] {
        await withTaskGroup(of: R?.self) { g in
            var out: [R] = []
            var it = inputs.makeIterator()
            for _ in 0..<width { if let x = it.next() { g.addTask { try? await work(x) } } }
            while let r = await g.next() {
                if let r { out.append(r) }
                if let x = it.next() { g.addTask { try? await work(x) } }
            }
            return out
        }
    }

    /// Without dead, live and short ones, and with length and language.
    static func finished(_ items: [Item], _ api: YouTubeAPI) async throws -> [Item] {
        let alive = items.filter { !isDead($0) }
        let details = try await api.videoDetails(alive.map(\.sourceID))
        return alive.compactMap { i in
            var i = i
            if let d = details[i.sourceID] {
                if d.live || (d.duration ?? 999) < 61 { return nil }
                i.duration = d.duration; i.language = d.language
            }
            return i
        }
    }

    /// `previous` keeps the last good Watch Later when YouTube refuses the list.
    static func fetch(previous: LibrarySnapshot? = nil, log: @escaping @Sendable (String) -> Void = { _ in }) async throws -> LibrarySnapshot {
        let api = YouTubeAPI()

        // Subscriptions → newest long-form uploads.
        let channels = try await api.subscriptions()
        log("\(channels.count) channels")
        let perChannel = await throttled(channels, width: 8) { ch in
            try await api.playlistItems(YouTubeAPI.longFormPlaylist(channelID: ch.id), max: 4)
        }
        var seen = Set<String>()
        var uploads = perChannel.flatMap { $0 }.filter { !isDead($0) && seen.insert($0.sourceID).inserted }
        uploads.sort { ($0.published ?? .distantPast) > ($1.published ?? .distantPast) }

        // Own playlists → Random 10 pools.
        let playlists = try await api.myPlaylists().filter { $0.count > 0 }
        let pools: [LibrarySnapshot.Pool] = await throttled(playlists, width: 8) { p in
            var ids = Set<String>()
            let items = try await api.playlistItems(p.id, max: MusicPlaylists.isMusic(p.title) ? 300 : 50).filter { !isDead($0) && ids.insert($0.sourceID).inserted }.map { i -> Item in
                var i = i; i.playlists = [p.title]; return i
            }
            return LibrarySnapshot.Pool(title: p.title, items: items)
        }.filter { !$0.items.isEmpty }
        log("\(pools.count) playlists")

        // Watch Later via the cookie jar (optional).
        var watchLater: [Item] = [], problem: String?
        if FileManager.default.fileExists(atPath: YtDlp.youtubeJar.path) {
            do {
                let y = try await YtDlp.current()
                watchLater = try await y.flatPlaylist(":ytwatchlater", cookies: YtDlp.youtubeJar, limit: 400).map { e in
                    var i = Item(source: .youtube, sourceID: e.id, title: e.title, creator: e.channel ?? "",
                                 duration: e.duration, pageURL: URL(string: "https://www.youtube.com/watch?v=\(e.id)"),
                                 thumbnail: URL(string: "https://i.ytimg.com/vi/\(e.id)/mqdefault.jpg"))
                    i.playlists = ["Watch later"]
                    return i
                }.filter { !isDead($0) }
                var wl = Set<String>(); watchLater = watchLater.filter { wl.insert($0.sourceID).inserted }
                log("Watch later \(watchLater.count)")
            } catch {
                watchLater = previous?.watchLater ?? []
                let why = error.localizedDescription
                // Signed out, YouTube says this private list "does not exist".
                problem = why.contains("does not exist") || why.contains("Sign in") || why.contains("cookies") ? "Sign in again" : "Couldn't refresh"
                log("Watch later failed: \(Redact.text(why))")
            }
        }

        // Durations, language and live flag for the subscription shelf (1 call per 50).
        uploads = (try? await finished(uploads, api)) ?? uploads

        var allPools = pools
        if !watchLater.isEmpty { allPools.append(.init(title: "Watch later", items: watchLater)) }
        return LibrarySnapshot(fetched: Date(), subscriptions: Array(uploads.prefix(90)), watchLater: watchLater, pools: allPools,
                               channels: channels, more: Array(uploads.dropFirst(90)), watchLaterProblem: problem)
    }
}

/// Where you stopped in each video (Resume). Small JSON next to the library cache.
struct PlaybackSpot: Codable { var item: Item; var position: Double; var duration: Double; var updated: Date }

enum Positions {
    static var url: URL { Paths.support.appendingPathComponent("positions.json") }
    static func load() -> [String: PlaybackSpot] {
        guard let d = try? Data(contentsOf: url) else { return [:] }
        let dec = JSONDecoder(); dec.dateDecodingStrategy = .iso8601
        return (try? dec.decode([String: PlaybackSpot].self, from: d)) ?? [:]
    }
    static func save(_ p: [String: PlaybackSpot]) {
        let enc = JSONEncoder(); enc.dateEncodingStrategy = .iso8601
        try? Paths.ensure(Paths.support)
        try? enc.encode(p).write(to: url, options: .atomic)
    }
}
