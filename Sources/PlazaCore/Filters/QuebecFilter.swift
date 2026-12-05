import Foundation
import NaturalLanguage

/// The Québec toggle: hides French-language Québec content from Subscriptions only (never playlists).
/// Order of evidence: Adam's right-click override → channel rule (rules/quebec-channels.json) → title language hint.
/// YouTube's own language fields are often blank, so they are only a weak extra signal.
public struct QuebecFilter: Codable, Sendable {
    public struct Rules: Codable, Sendable {
        public var hideChannels: [String: String]      // channel id → name (Radio-Canada Archives, Télé-Québec…)
        public var keepChannels: [String: String]      // English Québec channels that stay (CBC News Québec)
        public var frenchHintThreshold: Double         // NLLanguageRecognizer confidence needed for a title hint
    }

    public var rules: Rules
    public var overrides: [String: Bool] = [:]         // channel id → true hide / false keep (right-click)

    public init(rules: Rules) { self.rules = rules }

    public static func load(_ url: URL) throws -> QuebecFilter {
        QuebecFilter(rules: try JSONDecoder().decode(Rules.self, from: Data(contentsOf: url)))
    }

    public enum Verdict: String, Sendable { case hide, keep }
    public struct Decision: Sendable { public let verdict: Verdict; public let why: String }

    /// `inSubscriptions` false (a playlist) always keeps.
    public func decide(_ item: Item, inSubscriptions: Bool) -> Decision {
        guard inSubscriptions else { return .init(verdict: .keep, why: "playlists are never filtered") }
        if let cid = item.creatorID, let o = overrides[cid] { return .init(verdict: o ? .hide : .keep, why: "your override") }
        if let cid = item.creatorID {
            if rules.hideChannels[cid] != nil { return .init(verdict: .hide, why: "Québec channel rule") }
            if rules.keepChannels[cid] != nil { return .init(verdict: .keep, why: "English Québec channel") }
        }
        if let lang = item.language, lang.hasPrefix("fr") { return .init(verdict: .hide, why: "YouTube says French") }
        let (lang, conf) = Self.titleLanguage(item.title)
        if lang == "fr", conf >= rules.frenchHintThreshold { return .init(verdict: .hide, why: "title reads French (\(Int(conf * 100))%)") }
        return .init(verdict: .keep, why: "no French signal")
    }

    public static func titleLanguage(_ text: String) -> (String?, Double) {
        let r = NLLanguageRecognizer()
        r.languageConstraints = [.french, .english, .german, .spanish, .italian]
        r.processString(text)
        guard let best = r.dominantLanguage else { return (nil, 0) }
        return (best.rawValue, r.languageHypotheses(withMaximum: 1)[best] ?? 0)
    }
}
