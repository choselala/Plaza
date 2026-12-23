import Foundation
import PlazaCore

/// Vimeo's lists, cached to Application Support/Plaza/vimeo.json. Titles and page links only: never a stream or a token.
struct VimeoSnapshot: Codable {
    var fetched: Date
    var feed: [Item]            // new videos from people and channels followed
    var likes: [Item]
    var watchLater: [Item]
    var problem: String?        // a list that failed while the others worked

    var pools: [LibrarySnapshot.Pool] {
        [("Vimeo likes", likes), ("Vimeo watch later", watchLater)].filter { !$0.1.isEmpty }.map { title, items in
            LibrarySnapshot.Pool(title: title, items: items.map { i in var i = i; i.playlists = [title]; return i })
        }
    }
    var count: Int { Set((feed + likes + watchLater).map(\.id)).count }
}

enum VimeoLibrary {
    static var cacheURL: URL { Paths.support.appendingPathComponent("vimeo.json") }

    static func loadCache() -> VimeoSnapshot? {
        guard let d = try? Data(contentsOf: cacheURL) else { return nil }
        let dec = JSONDecoder(); dec.dateDecodingStrategy = .iso8601
        return try? dec.decode(VimeoSnapshot.self, from: d)
    }

    static func save(_ s: VimeoSnapshot) {
        let enc = JSONEncoder(); enc.dateEncodingStrategy = .iso8601
        try? Paths.ensure(Paths.support)
        try? enc.encode(s).write(to: cacheURL, options: .atomic)
    }

    static func clearCache() { try? FileManager.default.removeItem(at: cacheURL) }

    /// Three calls, one a second. A list that fails keeps its last contents; only all three failing is an error.
    static func fetch(previous: VimeoSnapshot?) async throws -> VimeoSnapshot {
        let api = Vimeo()
        var firstError: Error?
        var failed: [String] = []
        func list(_ which: String, _ name: String, _ old: [Item]?) async throws -> [Item] {
            do {
                var seen = Set<String>()
                return try await api.list(which, perPage: 50).filter { !$0.title.isEmpty && seen.insert($0.id).inserted }
            } catch let e as Vimeo.Problem { throw e }        // a refused token fails for every list
            catch { firstError = firstError ?? error; failed.append(name); return old ?? [] }
        }
        let feed = try await list("feed", "Following", previous?.feed)
        let likes = try await list("likes", "Likes", previous?.likes)
        let later = try await list("watchlater", "Watch Later", previous?.watchLater)
        if failed.count == 3, let firstError { throw firstError }
        return VimeoSnapshot(fetched: Date(), feed: feed, likes: likes, watchLater: later,
                             problem: failed.isEmpty ? nil : "\(failed.joined(separator: ", ")) didn't load")
    }
}

/// Which SponsorBlock categories are skipped (Settings → Player). All on until switched off.
enum SkipSettings {
    static let all: [(id: String, title: String)] = [
        ("sponsor", "Sponsors"), ("selfpromo", "Self-promotion"), ("interaction", "Like and subscribe reminders"),
    ]
    static func key(_ id: String) -> String { "skip.\(id)" }
    static var categories: [String] {
        all.map(\.id).filter { UserDefaults.standard.object(forKey: key($0)) as? Bool ?? true }
    }
}
