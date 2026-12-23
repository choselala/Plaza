import Foundation
import SQLite3

/// The shows Adam follows in Apple's Podcasts app, read from its library on this Mac. Read-only, and always from a
/// private copy that is deleted at once: Podcasts keeps the original open, and private shows have their address in it.
/// An episode's audio address is a credential for those shows, so it is looked up at play time and never kept.
public enum ApplePodcasts {
    public enum Problem: LocalizedError, Equatable {
        case notReadable, noLibrary, empty, gone
        case changed(String)        // the missing table or column, or SQLite's own words: never his data
        public var errorDescription: String? {
            switch self {
            case .notReadable: return "macOS didn't let Plaza read Podcasts. Turn on Full Disk Access, then reopen Plaza"
            case .noLibrary: return "Podcasts has no library on this Mac yet. Open Podcasts once"
            case .changed(let what): return "Podcasts changed its library (\(what)). Plaza needs an update"
            case .empty: return "No followed shows on this Mac. Open Podcasts and check it syncs"
            case .gone: return "Podcasts no longer has this episode"
            }
        }
    }

    public static var libraryURL: URL {
        FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/Group Containers/243LU875E5.groups.com.apple.podcasts/Documents/MTLibrary.sqlite")
    }

    public struct Library: Sendable { public let shows: Int; public let items: [Item]; public var pictures: [String: URL] = [:] }

    /// Each followed show's latest episode, newest first, then the older ones: an hourly show can't fill the row.
    /// Subscriber-only episodes have no address Plaza can play, so they are left out.
    /// `only` reads just the shows with these names.
    public static func library(perShow: Int = 10, only: [String]? = nil, at url: URL = libraryURL) throws -> Library {
        try withCopy(of: url) { db in
            let p = try columns(db, "ZMTPODCAST"), e = try columns(db, "ZMTEPISODE")
            let missing = ["Z_PK", "ZTITLE", "ZSUBSCRIBED"].filter { !p.contains($0) }.map { "show \($0)" }
                + ["Z_PK", "ZPODCAST", "ZUUID", "ZTITLE", "ZPUBDATE"].filter { !e.contains($0) }.map { "episode \($0)" }
            guard missing.isEmpty else { throw Problem.changed("no " + missing.joined(separator: ", ")) }
            let media = try Media(db, episode: e)
            let shows = try rows(db, "SELECT COUNT(*) FROM ZMTPODCAST WHERE ZSUBSCRIBED = 1").first?[0].flatMap(Int.init) ?? 0
            guard shows > 0 else { throw Problem.empty }
            func optional(_ t: String, _ c: String, _ have: Set<String>) -> String { have.contains(c) ? "\(t).\(c)" : "NULL" }
            let found = try rows(db, """
                SELECT uuid, title, pub, dur, show, address, epArt, showArt, showImage, kinds FROM (
                  SELECT *, ROW_NUMBER() OVER (PARTITION BY podcast ORDER BY pub DESC) n FROM (
                    SELECT e.ZUUID uuid, e.ZTITLE title, e.ZPUBDATE pub, e.ZPODCAST podcast, p.ZTITLE show,
                           \(media.address) address, \(media.duration) dur, \(media.kinds) kinds,
                           \(optional("e", "ZARTWORKTEMPLATEURL", e)) epArt,
                           \(optional("p", "ZARTWORKTEMPLATEURL", p)) showArt, \(optional("p", "ZIMAGEURL", p)) showImage
                    FROM ZMTEPISODE e JOIN ZMTPODCAST p ON p.Z_PK = e.ZPODCAST
                    WHERE p.ZSUBSCRIBED = 1 AND e.ZUUID IS NOT NULL AND e.ZTITLE <> ''
                      AND IFNULL(\(optional("e", "ZDRMKEYURI", e)), '') = '')
                  WHERE address LIKE 'http%')
                WHERE n <= \(max(1, perShow)) ORDER BY n = 1 DESC, pub DESC
                """)
            var pictures: [String: URL] = [:]
            for r in found { if let n = r[4], pictures[n] == nil { pictures[n] = r[7...8].lazy.compactMap { $0.flatMap(artwork) }.first } }
            return Library(shows: shows, items: found.filter { r in only.map { $0.contains(r[4] ?? "") } ?? true }.compactMap { r in
                guard let id = r[0], let title = r[1] else { return nil }
                let seconds = r[3].flatMap(Double.init) ?? 0
                let ext = r[5].flatMap(URL.init(string:))?.pathExtension.lowercased() ?? ""
                return Item(source: .podcasts, sourceID: id, title: title, creator: r[4] ?? "Podcast",
                            published: r[2].flatMap(Double.init).map(Date.init(timeIntervalSinceReferenceDate:)),
                            duration: seconds > 0 ? seconds : nil, kind: r[9]?.lowercased().contains("video") == true || ["mp4", "m4v", "mov"].contains(ext) ? .video : .audio,
                            thumbnail: r[6...8].lazy.compactMap { $0.flatMap(artwork) }.first)
            }, pictures: pictures)
        }
    }

    /// The episode's audio address, at play time only.
    public static func stream(_ uuid: String, at url: URL = libraryURL) throws -> URL {
        let address = try withCopy(of: url) { db in
            let media = try Media(db, episode: try columns(db, "ZMTEPISODE"))
            return try rows(db, "SELECT \(media.address) FROM ZMTEPISODE e WHERE e.ZUUID = ?1", uuid).first?[0]
        }
        // macOS refuses plain http; podcast hosts answer on https too.
        guard var c = address.flatMap(URLComponents.init(string:)), ["http", "https"].contains(c.scheme?.lowercased()) else { throw Problem.gone }
        c.scheme = "https"
        guard let u = c.url else { throw Problem.gone }
        return u
    }

    /// Fills in Apple's `{w}x{h}bb.{f}` template. Anything after "?" is dropped (it could be private), and so is an address with a login.
    static func artwork(_ s: String) -> URL? {
        let filled = s.replacingOccurrences(of: "{w}", with: "600").replacingOccurrences(of: "{h}", with: "600")
            .replacingOccurrences(of: "{c}", with: "bb").replacingOccurrences(of: "{f}", with: "jpg")
        guard var c = URLComponents(string: filled), c.scheme == "https", c.user == nil else { return nil }
        c.query = nil
        return c.url
    }

    /// Where an episode's audio is written down: its own table since macOS 27, a column of the episode before.
    /// Blueprint: PodcastsFoundation.framework/Resources/MTLibrary.momd.
    private struct Media {
        var address: String, duration = "NULL", kinds = "NULL"
        init(_ db: OpaquePointer, episode e: Set<String>) throws {
            let m = try columns(db, "ZMTMEDIAENCLOSURE")
            if m.isSuperset(of: ["Z_PK", "ZEPISODE", "ZREMOTEURL"]) {
                // PSUB: only for the show's paying subscribers, through Apple's own player.
                let playable = "x.ZREMOTEURL LIKE 'http%'" + (m.contains("ZPRICETYPE") ? " AND IFNULL(x.ZPRICETYPE, '') <> 'PSUB'" : "")
                let any = "(SELECT MIN(x.Z_PK) FROM ZMTMEDIAENCLOSURE x WHERE x.ZEPISODE = e.Z_PK AND \(playable))"
                // The chosen file first. Not as an ORDER BY on the episode's column: some SQLite versions refuse that.
                let id = e.contains("ZCURRENTMEDIAENCLOSURE")
                    ? "COALESCE((SELECT x.Z_PK FROM ZMTMEDIAENCLOSURE x WHERE x.Z_PK = e.ZCURRENTMEDIAENCLOSURE AND \(playable)), \(any))" : any
                func pick(_ c: String) -> String {
                    m.contains(c) ? "(SELECT m.\(c) FROM ZMTMEDIAENCLOSURE m WHERE m.Z_PK = \(id))" : "NULL"
                }
                address = pick("ZREMOTEURL"); duration = pick("ZDURATION"); kinds = pick("ZMEDIAKINDSSTRING")
            } else if e.contains("ZENCLOSUREURL") {
                address = "e.ZENCLOSUREURL"
                if e.contains("ZDURATION") { duration = "e.ZDURATION" }
            } else { throw Problem.changed("no episode address") }
        }
    }

    // MARK: SQLite

    private static func withCopy<T>(of url: URL, _ body: (OpaquePointer) throws -> T) throws -> T {
        let fm = FileManager.default
        let dir = fm.temporaryDirectory.appendingPathComponent("plaza-podcasts-\(UUID().uuidString)", isDirectory: true)
        try fm.createDirectory(at: dir, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        defer { try? fm.removeItem(at: dir) }
        let copy = dir.appendingPathComponent("library.sqlite")
        do { try fm.copyItem(at: url, to: copy) }
        catch CocoaError.fileReadNoSuchFile, CocoaError.fileNoSuchFile { throw Problem.noLibrary }
        catch { throw Problem.notReadable }
        // The newest changes sit in the -wal file until Podcasts folds them in.
        try? fm.copyItem(at: URL(fileURLWithPath: url.path + "-wal"), to: URL(fileURLWithPath: copy.path + "-wal"))
        var db: OpaquePointer?
        defer { sqlite3_close(db) }
        guard sqlite3_open_v2(copy.path, &db, SQLITE_OPEN_READWRITE, nil) == SQLITE_OK, let db else { throw Problem.changed("can't open") }
        return try body(db)
    }

    private static func columns(_ db: OpaquePointer, _ table: String) throws -> Set<String> {
        Set(try rows(db, "PRAGMA table_info(\(table))").compactMap { $0[1] })
    }

    private static func rows(_ db: OpaquePointer, _ sql: String, _ value: String? = nil) throws -> [[String?]] {
        var st: OpaquePointer?
        defer { sqlite3_finalize(st) }
        guard sqlite3_prepare_v2(db, sql, -1, &st, nil) == SQLITE_OK else { throw Problem.changed(String(cString: sqlite3_errmsg(db))) }
        if let value { sqlite3_bind_text(st, 1, value, -1, unsafeBitCast(-1, to: sqlite3_destructor_type.self)) }
        var out: [[String?]] = []
        while true {
            switch sqlite3_step(st) {
            case SQLITE_ROW: out.append((0..<sqlite3_column_count(st)).map { i in sqlite3_column_text(st, i).map { String(cString: $0) } })
            case SQLITE_DONE: return out
            default: throw Problem.changed(String(cString: sqlite3_errmsg(db)))
            }
        }
    }
}
