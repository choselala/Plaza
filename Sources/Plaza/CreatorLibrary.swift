import CoreServices
import Foundation
import PlazaCore

/// What was loaded for one creator at a time, and pictures of channels Adam doesn't follow. A cache: only on this Mac.
struct CreatorCache: Codable {
    struct Page: Codable { var fetched: Date; var items: [Item] }
    var pages: [String: Page] = [:]
    var pictures: [String: URL] = [:]

    private static var url: URL { Paths.support.appendingPathComponent("creators.json") }
    static func load() -> CreatorCache {
        let dec = JSONDecoder(); dec.dateDecodingStrategy = .iso8601
        return (try? Data(contentsOf: url)).flatMap { try? dec.decode(CreatorCache.self, from: $0) } ?? .init()
    }
    func save() {
        let enc = JSONEncoder(); enc.dateEncodingStrategy = .iso8601
        try? Paths.ensure(Paths.support)
        try? enc.encode(self).write(to: Self.url, options: .atomic)
    }

    /// The latest 50 or so from everywhere this creator is. `failed` names the platforms that didn't answer.
    @MainActor static func fetch(_ c: Creator) async -> (items: [Item], failed: [Source]) {
        var items: [Item] = [], failed: [Source] = []
        for s in c.sources {
            do { items += try await fetch(c, from: s) } catch { failed.append(s) }
        }
        return (items, failed)
    }

    @MainActor private static func fetch(_ c: Creator, from s: Source) async throws -> [Item] {
        let names = Set(c.names)
        switch s {
        case .youtube:
            guard LiveLibrary.isConnected else { throw MemberLibrary.Unplayable(errorDescription: "Not connected") }
            let api = YouTubeAPI()
            var out: [Item] = []
            for id in c.channelIDs.prefix(3) { out += try await api.playlistItems(YouTubeAPI.longFormPlaylist(channelID: id), max: 50) }
            return try await LiveLibrary.finished(out, api)
        case .patreon:
            let mine = Patreon.campaigns(try await SiteSession.patreon.json(Patreon.membershipsURL)).filter { names.contains($0.name) }
            var out: [Item] = []
            for m in mine {
                var j = try? await SiteSession.patreon.json(Patreon.postsURL(campaignID: m.id, count: 50))
                if j?["data"]?.array == nil { j = try await SiteSession.patreon.json(Patreon.postsURL(campaignID: m.id)) }
                guard let posts = j?["data"]?.array else { throw SiteSession.Problem.unreadable("Patreon") }
                out += posts.compactMap { Patreon.item(from: $0, creator: m.name) }
            }
            return out
        case .substack:
            var out: [Item] = []
            for p in try await MemberLibrary.publications() where names.contains(p.name) {
                out += try await Substack().mediaPosts(p, pages: 3)
            }
            return out
        case .podcasts:
            let wanted = c.names
            return try await Task.detached { try ApplePodcasts.library(perShow: 50, only: wanted).items }.value
        default: return []
        }
    }
}

/// Tells when a file arrives in the shared folder, from this Mac or through iCloud from another.
final class FolderWatch {
    private var stream: FSEventStreamRef?
    private let changed: () -> Void
    init(_ folder: URL, changed: @escaping () -> Void) {
        self.changed = changed
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        var ctx = FSEventStreamContext(version: 0, info: Unmanaged.passUnretained(self).toOpaque(), retain: nil, release: nil, copyDescription: nil)
        stream = FSEventStreamCreate(nil, { _, info, _, _, _, _ in
            Unmanaged<FolderWatch>.fromOpaque(info!).takeUnretainedValue().changed()
        }, &ctx, [folder.path] as CFArray, FSEventStreamEventId(kFSEventStreamEventIdSinceNow), 1, FSEventStreamCreateFlags(kFSEventStreamCreateFlagFileEvents))
        if let stream { FSEventStreamSetDispatchQueue(stream, .main); FSEventStreamStart(stream) }
    }
    deinit { if let stream { FSEventStreamStop(stream); FSEventStreamInvalidate(stream); FSEventStreamRelease(stream) } }
}
