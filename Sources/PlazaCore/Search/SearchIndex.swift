import Foundation

/// Everything Plaza has on this Mac, ready to be searched on every keystroke. Built once per library change; a search
/// only compares bytes, so it needs no request, no database and no waiting.
public struct SearchIndex: Sendable {
    private struct Entry: Sendable {
        let item: Item
        let title: [UInt8], creator: [UInt8], lists: [UInt8]
    }
    private let entries: [Entry]
    public var count: Int { entries.count }

    public init(_ items: [Item] = []) {
        var place: [String: Int] = [:], unique: [Item] = []
        for i in items {
            if let k = place[i.id] {        // the same video in several lists: one result that knows all its playlists
                for p in i.playlists where !unique[k].playlists.contains(p) { unique[k].playlists.append(p) }
            } else { place[i.id] = unique.count; unique.append(i) }
        }
        entries = unique.map {
            Entry(item: $0, title: Self.fold($0.title), creator: Self.fold($0.creator), lists: Self.fold($0.playlists.joined(separator: " ")))
        }
    }

    /// Lower case, no accents, no apostrophes; everything else that isn't a letter or digit is one space. Starts with a
    /// space, so " wor" finds the start of a word.
    public static func fold(_ s: String) -> [UInt8] {
        var out: [UInt8] = [32]
        for u in s.folding(options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive], locale: nil).unicodeScalars {
            if u == "'" || u == "’" || u == "‘" { continue }
            if u.properties.isAlphabetic || u.properties.numericType != nil { out.append(contentsOf: Array(String(u).utf8)) }
            else if out.last != 32 { out.append(32) }
        }
        if out.count > 1, out.last == 32 { out.removeLast() }
        return out
    }

    /// Items that contain every word typed, in the title, the creator or a playlist's name; the last word may be unfinished.
    /// Starts of words come before middles, titles before creators before playlists, then the newest first.
    public func search(_ query: String) -> [Item] {
        let words = Self.fold(query).split(separator: 32).map { [32] + $0 }
        guard !words.isEmpty else { return [] }
        var hits: [(score: Int, date: Double, at: Int)] = []
        next: for (n, e) in entries.enumerated() {
            var score = 0
            for w in words {
                if Self.has(e.title, w[...]) { continue }
                if Self.has(e.creator, w[...]) { score += 1 }
                else if Self.has(e.title, w.dropFirst()) { score += 3 }
                else if Self.has(e.creator, w.dropFirst()) { score += 4 }
                else if Self.has(e.lists, w[...]) { score += 6 }
                else { continue next }
            }
            hits.append((score, e.item.published?.timeIntervalSince1970 ?? 0, n))
        }
        hits.sort { ($0.score, -$0.date, $0.at) < ($1.score, -$1.date, $1.at) }
        return hits.map { entries[$0.at].item }
    }

    private static func has(_ hay: [UInt8], _ needle: ArraySlice<UInt8>) -> Bool {
        guard hay.count >= needle.count else { return false }
        return hay.withUnsafeBytes { h in needle.withUnsafeBytes { n in memmem(h.baseAddress!, h.count, n.baseAddress!, n.count) != nil } }
    }
}
