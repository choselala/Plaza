import Foundation

/// One playable thing from any source. Stream URLs are never stored here: they are resolved at play time.
public struct Item: Codable, Hashable, Identifiable, Sendable {
    public enum Kind: String, Codable, Sendable { case video, audio, short, live }

    public var source: Source
    public var sourceID: String              // YouTube video id, Patreon post id, feed guid…
    public var title: String
    public var creator: String
    public var creatorID: String?            // channel id, campaign id, publication host
    public var published: Date?
    public var duration: TimeInterval?
    public var kind: Kind
    public var pageURL: URL?                 // the item's own page (safe to store; not a stream)
    public var thumbnail: URL?
    public var playlists: [String] = []      // playlist ids it came from (for Random 10's one-per-playlist rule)
    public var language: String?             // BCP-47 if known
    public var tags: [String] = []           // YouTube category + tags → Genres view

    public var id: String { "\(source.rawValue):\(sourceID)" }

    public init(source: Source, sourceID: String, title: String, creator: String, creatorID: String? = nil,
                published: Date? = nil, duration: TimeInterval? = nil, kind: Kind = .video, pageURL: URL? = nil,
                thumbnail: URL? = nil) {
        self.source = source; self.sourceID = sourceID; self.title = title; self.creator = creator
        self.creatorID = creatorID; self.published = published; self.duration = duration; self.kind = kind
        self.pageURL = pageURL; self.thumbnail = thumbnail
    }
}

public enum Dedupe {
    /// Key used to spot the same video on two platforms: normalised title + creator. Durations are compared
    /// separately because Patreon cuts often differ in length.
    public static func key(_ item: Item) -> String {
        let fold: (String) -> String = {
            $0.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: nil)
                .components(separatedBy: CharacterSet.alphanumerics.inverted).filter { !$0.isEmpty }.joined(separator: " ")
        }
        return fold(item.creator) + "|" + fold(item.title)
    }

    /// Merges duplicates, keeping the paid copy. Returns the kept items in their original order.
    public static func merge(_ items: [Item]) -> [Item] {
        var best: [String: Item] = [:]
        var order: [String] = []
        for i in items {
            let k = key(i)
            if let cur = best[k] {
                if i.source.isPaid && !cur.source.isPaid { best[k] = i }
            } else { best[k] = i; order.append(k) }
        }
        return order.compactMap { best[$0] }
    }

    /// SponsorBlock segments are timed for the YouTube upload: apply them to another copy only if lengths match within 1 s.
    public static func sponsorBlockApplies(playing: Item, youtubeCopyDuration: TimeInterval?) -> Bool {
        if playing.source == .youtube { return true }
        guard let a = playing.duration, let b = youtubeCopyDuration else { return false }
        return abs(a - b) <= 1
    }
}
