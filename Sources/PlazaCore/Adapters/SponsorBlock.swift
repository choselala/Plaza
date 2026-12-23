import AdonisKit
import Foundation

/// SponsorBlock via the privacy-preserving hash-prefix route: the server sees only the first 4 hex characters of
/// SHA-256(videoID), never which video. A miss or outage means "no skips", never an error in the player.
/// Data: SponsorBlock (sponsor.ajay.app), CC BY-NC-SA 4.0 — credit it in Settings → About.
public struct SponsorBlock: Sendable {
    public struct Segment: Codable, Equatable, Sendable {
        public let category: String          // sponsor, selfpromo, interaction, intro, outro, preview, chapter…
        public let actionType: String        // skip, mute, chapter, poi, full
        public let start: Double
        public let end: Double
        public let description: String?      // chapter title for actionType "chapter"
    }

    public static let defaultCategories = ["sponsor", "selfpromo", "interaction"]
    public static let endpoint = URL(string: "https://sponsor.ajay.app/api/skipSegments/")!

    public init() {}

    public static func prefix(for videoID: String) -> String {
        String(SHA256File.hex(of: Data(videoID.utf8)).prefix(4))
    }

    public func segments(for videoID: String, categories: [String] = SponsorBlock.defaultCategories,
                         includeChapters: Bool = true) async -> [Segment] {
        var comps = URLComponents(url: Self.endpoint.appendingPathComponent(Self.prefix(for: videoID)), resolvingAgainstBaseURL: false)!
        var cats = categories
        if includeChapters { cats.append("chapter") }
        var actions = ["skip"]
        if includeChapters { actions.append("chapter") }
        comps.queryItems = [
            URLQueryItem(name: "categories", value: Self.jsonArray(cats)),
            URLQueryItem(name: "actionTypes", value: Self.jsonArray(actions)),
        ]
        guard let url = comps.url else { return [] }
        do {
            let (data, _) = try await Net.shared.get(url)
            return Self.parse(data, videoID: videoID)
        } catch {
            return []     // 404 = no segments for any video with this prefix; outages are silent
        }
    }

    /// Response = array of {videoID, segments:[{category, actionType, segment:[start,end], description}]}.
    public static func parse(_ data: Data, videoID: String) -> [Segment] {
        guard let j = try? JSONValue.parse(data), let videos = j.array else { return [] }
        guard let mine = videos.first(where: { $0["videoID"]?.string == videoID }) else { return [] }
        return (mine["segments"]?.array ?? []).compactMap { s in
            guard let pair = s["segment"]?.array, pair.count == 2,
                  let a = pair[0].double, let b = pair[1].double else { return nil }
            return Segment(category: s["category"]?.string ?? "", actionType: s["actionType"]?.string ?? "skip",
                           start: a, end: b, description: s["description"]?.string)
        }.sorted { $0.start < $1.start }
    }

    static func jsonArray(_ xs: [String]) -> String {
        "[" + xs.map { "\"\($0)\"" }.joined(separator: ",") + "]"
    }
}
