import Foundation

public enum Source: String, Codable, CaseIterable, Sendable {
    case youtube, patreon, substack, vimeo, pbs, podcasts, kanopy

    /// Files written before 2026-12-23 may still say "supercast".
    public init(from decoder: Decoder) throws {
        let c = try decoder.singleValueContainer(), raw = try c.decode(String.self)
        guard let s = Source(rawValue: raw == "supercast" ? "podcasts" : raw) else {
            throw DecodingError.dataCorruptedError(in: c, debugDescription: "Unknown source")
        }
        self = s
    }

    public var displayName: String {
        switch self {
        case .youtube: return "YouTube"
        case .patreon: return "Patreon"
        case .substack: return "Substack"
        case .vimeo: return "Vimeo"
        case .pbs: return "PBS Passport"
        case .podcasts: return "Podcasts"
        case .kanopy: return "Kanopy"
        }
    }

    /// Paid sources win when the same video exists on two platforms (e.g. a creator on both Patreon and YouTube).
    public var isPaid: Bool {
        switch self {
        case .patreon, .pbs: return true
        case .substack: return true        // only paid posts are shown as Substack's copy
        case .youtube, .vimeo, .podcasts, .kanopy: return false
        }
    }

    /// Download button allowed (audit flag: never YouTube).
    public var allowsDownload: Bool {
        switch self {
        case .patreon, .substack, .podcasts: return true
        case .youtube, .vimeo, .pbs, .kanopy: return false
        }
    }

    /// These play in their own player (DRM); everything else in Plaza's native player.
    public var usesSitePlayer: Bool { self == .pbs || self == .kanopy }
}

/// The four states a source can be in (P04). Only `.needsYou` asks Adam for anything.
public enum SourceHealth: String, Codable, Sendable {
    case ok
    case needsYou          // session: sign in again, or complete a check on the site's own page
    case beingFixed        // engine/adapter broke; self-heal ladder or weekly job is on it
    case membership        // paid tier lapsed, Passport inactive, or geo (PBS needs a U.S./Canada connection)
}
