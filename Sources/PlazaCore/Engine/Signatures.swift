import Foundation

/// Error text → what kind of failure it is → which repair to try first. Data lives in `rules/signatures.json`
/// so the weekly job can teach Plaza new failure shapes without touching code.
public struct Signatures: Codable, Sendable {
    public enum Kind: String, Codable, Sendable { case engine, session, network, membership, challenge }

    /// The in-app ladder (audit section 4, layer 1). Each signature lists the steps worth trying, in order.
    public enum Step: String, Codable, Sendable, CaseIterable {
        case retry, reresolve, refreshCookies, nextClient, newerEngine, relay, sitePlayer, askAdam
    }

    public struct Rule: Codable, Sendable {
        public let id: String
        public let sources: [Source]?        // nil = any source
        public let match: [String]           // case-insensitive substrings; any one matches
        public let kind: Kind
        public let steps: [Step]
        public let note: String?
    }

    public let schema: Int
    public let rules: [Rule]

    public static func load(_ url: URL) throws -> Signatures {
        try JSONDecoder().decode(Signatures.self, from: Data(contentsOf: url))
    }

    /// First matching rule wins; unknown errors get a conservative default.
    public func classify(_ text: String, source: Source) -> Rule {
        let t = text.lowercased()
        for r in rules where r.sources == nil || r.sources!.contains(source) {
            if r.match.contains(where: { t.contains($0.lowercased()) }) { return r }
        }
        return Rule(id: "unknown", sources: nil, match: [], kind: .engine,
                    steps: [.retry, .newerEngine, .sitePlayer, .askAdam], note: nil)
    }
}
