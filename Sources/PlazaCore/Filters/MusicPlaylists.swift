import Foundation

/// Which of the owner's YouTube playlists belong in the Music view, from the way they are named: "Music - HAIM",
/// "MUSIC RECORDED", "----- SORT Music - Liked". "RESEARCH - Music Production" is about music, not music.
public enum MusicPlaylists {
    private static func rest(_ title: String) -> String? {
        guard let r = title.range(of: #"^[^\p{L}\p{N}]*(sort\s+)?music\b[\s\-–—:|]*"#, options: [.regularExpression, .caseInsensitive]) else { return nil }
        return String(title[r.upperBound...]).trimmingCharacters(in: .whitespaces)
    }

    /// The default; the owner can add or remove any playlist.
    public static func isMusic(_ title: String) -> Bool {
        guard let r = rest(title)?.lowercased() else { return false }
        return !r.contains("interview") && !r.contains("documentar")
    }

    /// "Music - HAIM" → "HAIM".
    public static func shortTitle(_ title: String) -> String {
        guard let r = rest(title), !r.isEmpty else { return title }
        return r
    }

    /// Live and recorded music first, then by name.
    public static func sorted(_ titles: [String]) -> [String] {
        func rank(_ t: String) -> Int {
            let s = shortTitle(t).lowercased()
            return s.hasPrefix("live") ? 0 : s.hasPrefix("recorded") ? 1 : 2
        }
        return titles.sorted { (rank($0), shortTitle($0).lowercased()) < (rank($1), shortTitle($1).lowercased()) }
    }
}
