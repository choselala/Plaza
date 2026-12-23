import Foundation

/// A person, show or team Adam goes back to, whatever platform they post on.
public struct Creator: Identifiable, Equatable, Sendable {
    public let id: String
    public var name: String
    public var picture: URL?
    /// What they posted, newest first; the same episode on two platforms is there once.
    public var new: [Item]
    /// Other videos of theirs in Adam's playlists.
    public var saved: [Item]
    public var sources: [Source]
    public var channelIDs: [String]
    /// Every name they go by, to ask each platform for more.
    public var names: [String]
    public var favourite: Bool
    public var latest: Date? { (new.first ?? saved.first)?.published }
}

/// Who counts as a creator (decision 28): everyone Adam follows on YouTube, Patreon, Substack and Podcasts, plus channels with five or
/// more videos in his playlists. Not musicians (they live in Music) and not channels that only host old footage.
public enum Creators {
    public static let sources: Set<Source> = [.youtube, .patreon, .substack, .podcasts]
    static let regular = 5

    /// Channels that host other people's footage, and music labels and festivals. Adam's own corrections are in `CreatorChoices`, not here.
    static let archives: Set<String> = Set([
        "TCM", "Turner Classic Movies", "The Midnight Special", "ReelinInTheYears66", "The Ed Sullivan Show", "Radio-Canada Archives",
        "Nostalgia Nerd", "Retro Radio Joe", "Archéologue VHS", "RetroMTL", "ShoutFactoryVEVO", "Jubilee Showcase", "Films by the Year",
        "Golden TV", "YouTube Movies", "Deutsches Folk-Archiv", "Airchexx Classic Radio", "93 KHJ", "jeyem archives",
        "Letterman", "Team Coco", "Don Giller", "Conan O'Brien",
        "MUTEK Montréal", "NPR Music", "Light in the Attic",      // music, which has its own view
    ].map(key))
    /// The same show under names that have nothing in common.
    static let same: [String: String] = ["peter zeihan": "zeihan on geopolitics"]

    /// "Pivot with Kara Swisher and Scott Galloway" and "Pivot" are one: what comes before " with ", "|" or a dash, without "The",
    /// "Podcast" and accents.
    public static func key(_ name: String) -> String {
        func fold(_ s: String) -> String { String(decoding: SearchIndex.fold(s), as: UTF8.self).trimmingCharacters(in: .whitespaces) }
        var head = name
        for cut in [" with ", " | ", " — ", " – ", " - "] {
            if let r = head.range(of: cut, options: .caseInsensitive), fold(String(head[..<r.lowerBound])).count >= 4 { head = String(head[..<r.lowerBound]) }
        }
        var words = fold(head).split(separator: " ").map(String.init)
        if words.count > 1, words[0] == "the" { words.removeFirst() }
        while words.count > 1, ["podcast", "podcasts", "series", "substack", "patreon"].contains(words[words.count - 1]) { words.removeLast() }
        let k = words.joined(separator: " ")
        return same[k] ?? (k.isEmpty ? name : k)
    }

    public struct Followed: Sendable {
        public let name: String, channelID: String?, picture: URL?
        public init(name: String, channelID: String? = nil, picture: URL? = nil) { self.name = name; self.channelID = channelID; self.picture = picture }
    }

    /// - posts: what the platforms list for him now, plus what was loaded for one creator earlier.
    /// - playlists: his own, with whether each is a music one.
    public static func build(followed: [Followed], posts: [Item], playlists: [(items: [Item], music: Bool)], more: [String: [Item]] = [:],
                             pictures: [String: URL] = [:], choices: CreatorChoices = .init()) -> [Creator] {
        struct Draft { var names: [String] = [], picture: URL?, new: [Item] = [], saved: [Item] = [], music: Set<String> = [], other: Set<String> = [], followed = false, onlyYouTube = true, channels: [String] = [] }
        var drafts: [String: Draft] = [:], keys: [String: String] = [:]
        func id(_ name: String) -> String {
            if let k = keys[name] { return k }
            let k = choices.home(of: key(name)); keys[name] = k
            return k
        }
        func add(_ name: String, _ change: (inout Draft) -> Void) {
            guard !name.isEmpty else { return }
            var d = drafts[id(name)] ?? Draft()
            if !d.names.contains(name) { d.names.append(name) }
            change(&d); drafts[id(name)] = d
        }
        func channel(_ i: Item, _ d: inout Draft) { if i.source == .youtube, let c = i.creatorID, !d.channels.contains(c) { d.channels.append(c) } }

        for f in followed { add(f.name) { d in
            d.followed = true; d.picture = d.picture ?? f.picture
            if let c = f.channelID, !d.channels.contains(c) { d.channels.append(c) }
        } }
        for i in posts where sources.contains(i.source) { add(i.creator) { d in
            d.followed = true; d.new.append(i); channel(i, &d)
            if i.source != .youtube { d.onlyYouTube = false }
        } }
        for p in playlists { for i in p.items where i.source == .youtube { add(i.creator) { d in
            d.saved.append(i); channel(i, &d)
            if p.music { d.music.insert(i.id) } else { d.other.insert(i.id) }
        } } }
        for (k, items) in more { let home = choices.home(of: k); drafts[home]?.new += items }

        return drafts.compactMap { id, d -> Creator? in
            let mine = choices.added.contains(id) || choices.favourites.contains(id)
            if choices.hidden.contains(id) || (d.new.isEmpty && d.saved.isEmpty) { return nil }
            if !mine {
                if archives.contains(id) { return nil }
                if d.onlyYouTube, d.music.count >= 3, d.music.count > d.other.count { return nil }        // a musician
                if !d.followed, d.other.count < regular { return nil }
            }
            let new = once(d.new), have = Set(new.map(\.id))
            var seen = Set<String>()
            let saved = d.saved.filter { !have.contains($0.id) && seen.insert($0.id).inserted }.sorted(by: newer)
            let all = d.new + d.saved
            return Creator(id: id, name: d.names.min { ($0.count, $0) < ($1.count, $1) } ?? id,
                           picture: d.picture ?? d.names.lazy.compactMap { pictures[$0] }.first ?? d.channels.lazy.compactMap { pictures[$0] }.first ?? cover(d.new),
                           new: new, saved: saved, sources: Source.allCases.filter { s in all.contains { $0.source == s } || (s == .youtube && !d.channels.isEmpty) },
                           channelIDs: d.channels, names: d.names, favourite: choices.favourites.contains(id))
        }
        .sorted { a, b in
            if a.favourite != b.favourite { return a.favourite }
            let x = a.latest ?? .distantPast, y = b.latest ?? .distantPast
            return x != y ? x > y : a.id < b.id
        }
    }

    private static func newer(_ a: Item, _ b: Item) -> Bool { (a.published ?? .distantPast) > (b.published ?? .distantPast) }

    /// The same episode on two platforms: the same title, or as good as equally long and
    /// either out within a day and a half of each other or with most of the title's words in common ("#25 …, ep. 1" and "…, pt. 1").
    /// The picture several episodes share is the show's cover.
    static func cover(_ items: [Item]) -> URL? {
        let n = items.reduce(into: [URL: Int]()) { if $1.source == .podcasts, let u = $1.thumbnail { $0[u, default: 0] += 1 } }
        return n.filter { $0.value > 1 }.max { ($0.value, $1.key.absoluteString) < ($1.value, $0.key.absoluteString) }?.key
    }

    /// The paid copy stays, then the one with a picture.
    static func once(_ items: [Item]) -> [Item] {
        func better(_ a: Item, _ b: Item) -> Bool {
            a.source.isPaid != b.source.isPaid ? a.source.isPaid : a.kind == .video && b.kind != .video
        }
        func same(_ a: Item, _ ta: [UInt8], _ b: Item, _ tb: [UInt8]) -> Bool {
            if a.id == b.id { return true }
            guard a.source != b.source else { return false }
            let days = abs((a.published ?? .distantPast).timeIntervalSince(b.published ?? .distantFuture)) / 86400
            if ta == tb, ta.count > 1, days < 60 { return true }
            guard let x = a.duration, let y = b.duration, min(x, y) > 600 else { return false }
            guard days < 60, abs(x - y) < max(x, y) * 0.02 else { return false }
            if days < 1.5 { return true }
            let p = Set(ta.split(separator: 32)), q = Set(tb.split(separator: 32)), both = p.intersection(q).count
            return both >= 3 && Double(both) >= 0.7 * Double(min(p.count, q.count))
        }
        var out: [(Item, [UInt8])] = []
        for i in items.sorted(by: newer) {
            let t = SearchIndex.fold(i.title)
            // Newest first, so a copy can only be near the end; an equal title may be a little further back.
            if let k = out.indices.reversed().first(where: { same(out[$0].0, out[$0].1, i, t) }) {
                if out[k].0.id != i.id, better(i, out[k].0) { out[k] = (i, t) }
            } else { out.append((i, t)) }
        }
        return out.map(\.0).sorted(by: newer)
    }
}
