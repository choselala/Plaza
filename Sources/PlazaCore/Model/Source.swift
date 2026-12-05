import Foundation

public enum Source: String, Codable, CaseIterable, Sendable {
    case youtube, patreon, substack, vimeo, pbs, supercast

    public var displayName: String {
        switch self {
        case .youtube: return "YouTube"
        case .patreon: return "Patreon"
        case .substack: return "Substack"
        case .vimeo: return "Vimeo"
        case .pbs: return "PBS Passport"
        case .supercast: return "Supercast"
        }
    }

    /// Paid sources win when the same video exists on two platforms (e.g. a creator on both Patreon and YouTube).
    public var isPaid: Bool {
        switch self {
        case .patreon, .pbs, .supercast: return true
        case .substack: return true        // only paid posts are shown as Substack's copy
        case .youtube, .vimeo: return false
        }
    }

    /// Download button allowed (audit flag: never YouTube).
    public var allowsDownload: Bool {
        switch self {
        case .patreon, .substack, .supercast: return true
        case .youtube, .vimeo, .pbs: return false
        }
    }

    /// PBS plays in its own player (DRM); everything else in Plaza's native player.
    public var usesSitePlayer: Bool { self == .pbs }
}

/// The four states a source can be in (P04). Only `.needsYou` asks Adam for anything.
public enum SourceHealth: String, Codable, Sendable {
    case ok
    case needsYou          // session: sign in again, or complete a check on the site's own page
    case beingFixed        // engine/adapter broke; self-heal ladder or weekly job is on it
    case membership        // paid tier lapsed, Passport inactive, or geo (PBS needs a U.S./Canada connection)
}
