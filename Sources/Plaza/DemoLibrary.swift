import Foundation
import PlazaCore

/// Demo items used until the live sources are connected (Session 0).
///
/// Adam's real items (read from his YouTube on 2026-12-05) live outside git, in
/// `~/Library/Application Support/Plaza/demo.json`, because the repo is public. Without that file the app shows
/// a few neutral placeholders. Titles, channels and durations only: no cookies, no stream URLs.
enum DemoLibrary {
    struct Entry: Decodable { let id: String; let title: String; let channel: String; let seconds: Int?; let playlist: String? }
    struct Creator: Decodable { let source: Source; let name: String }
    struct File: Decodable {
        var subscriptions: [Entry] = []
        var watchLater: [Entry] = []
        var randomTen: [Entry] = []
        var paidCreators: [Creator] = []
    }

    static var fileURL: URL { Paths.support.appendingPathComponent("demo.json") }

    private static let file: File = {
        if let data = try? Data(contentsOf: fileURL), let f = try? JSONDecoder().decode(File.self, from: data) { return f }
        return placeholders
    }()

    static func item(_ e: Entry) -> Item {
        var i = Item(source: .youtube, sourceID: e.id, title: e.title, creator: e.channel,
                     duration: e.seconds.map(TimeInterval.init), pageURL: URL(string: "https://www.youtube.com/watch?v=\(e.id)"),
                     thumbnail: URL(string: "https://i.ytimg.com/vi/\(e.id)/mqdefault.jpg"))
        if let p = e.playlist { i.playlists = [p] }
        return i
    }

    static var subscriptions: [Item] { file.subscriptions.map(item) }
    static var watchLater: [Item] { file.watchLater.map(item) }
    static var randomTen: [Item] { file.randomTen.map(item) }
    static var paidCreators: [(source: Source, name: String)] { file.paidCreators.map { ($0.source, $0.name) } }

    /// Neutral stand-ins for a fresh checkout (no personal data).
    private static let placeholders = File(
        subscriptions: [
            Entry(id: "aqz-KE-bpKQ", title: "Big Buck Bunny", channel: "Blender", seconds: 635, playlist: nil),
            Entry(id: "eRsGyueVLvQ", title: "Sintel", channel: "Blender", seconds: 888, playlist: nil),
            Entry(id: "placeholder-fr", title: "Archives : une émission de 1976", channel: "Radio-Canada Archives", seconds: 600, playlist: nil),
        ],
        watchLater: [
            Entry(id: "R6MlUcmOul8", title: "Tears of Steel", channel: "Blender", seconds: 734, playlist: nil),
        ],
        randomTen: [
            Entry(id: "aqz-KE-bpKQ", title: "Big Buck Bunny", channel: "Blender", seconds: 635, playlist: "Open movies"),
            Entry(id: "R6MlUcmOul8", title: "Tears of Steel", channel: "Blender", seconds: 734, playlist: "Watch later"),
        ],
        paidCreators: [Creator(source: .patreon, name: "Patreon"), Creator(source: .substack, name: "Substack"),
                       Creator(source: .pbs, name: "PBS Passport"), Creator(source: .supercast, name: "Supercast")]
    )
}
