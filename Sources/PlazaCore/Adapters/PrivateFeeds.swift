import CryptoKit
import Foundation

/// Private podcast feeds (Supercast). A feed's address is a credential: it lives in the Keychain, one per line, and
/// never in the cache, a log or an error. Items carry a hash of the episode's id, because some ids contain the address.
public enum PrivateFeeds {
    public enum Problem: LocalizedError, Equatable {
        case notALink, notAFeed, refused, gone
        public var errorDescription: String? {
            switch self {
            case .notALink: return "That isn't an https feed link"
            case .notAFeed: return "That link isn't a podcast feed"
            case .refused: return "The feed refused the link. Copy it again from your Supercast page"
            case .gone: return "This episode is no longer in the feed"
            }
        }
    }

    public static var saved: [String] { (Secrets.get(.supercastFeed) ?? "").split(whereSeparator: \.isNewline).map(String.init) }
    @discardableResult public static func save(_ feeds: [String]) -> Bool { Secrets.set(feeds.joined(separator: "\n"), for: .supercastFeed) }

    public static func link(_ s: String) -> URL? {
        guard let u = URL(string: s.trimmingCharacters(in: .whitespacesAndNewlines)), u.scheme == "https", u.host?.contains(".") == true else { return nil }
        return u
    }

    public static func fetch(_ feed: String) async throws -> FeedParser {
        guard let u = link(feed) else { throw Problem.notALink }
        do {
            guard let f = try await Feeds.fetch(u).0, !f.channelTitle.isEmpty else { throw Problem.notAFeed }
            return f
        } catch Net.Failure.signedOut { throw Problem.refused }
        catch Net.Failure.http(let code, _) where [403, 404, 410].contains(code) { throw Problem.refused }
    }

    public static func key(_ e: FeedParser.Entry) -> String {
        SHA256.hash(data: Data(e.guid.utf8)).prefix(12).map { String(format: "%02x", $0) }.joined()
    }

    public static func items(_ f: FeedParser) -> [Item] {
        f.entries.filter { $0.enclosure?.scheme == "https" && !$0.title.isEmpty }.map { e in
            Item(source: .supercast, sourceID: key(e), title: e.title, creator: f.channelTitle, published: e.published,
                 duration: e.duration, kind: (e.enclosureType ?? "audio").hasPrefix("video") ? .video : .audio)
        }
    }

    /// Finds the episode again at play time.
    public static func stream(_ item: Item) async throws -> URL {
        var failure: Error = Problem.gone
        for feed in saved {
            do {
                if let e = try await fetch(feed).entries.first(where: { key($0) == item.sourceID }), let u = e.enclosure { return u }
            } catch { failure = error }
        }
        throw failure
    }
}
