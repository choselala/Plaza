import Foundation

/// Everything that goes to a log, a fixture or the m1 passes through here first.
/// Rule: no cookies, tokens, feed URLs or full request URLs ever leave the Mac in clear.
public enum Redact {
    /// Keeps scheme + host + first path segment; drops query strings and the rest of the path.
    public static func url(_ u: URL) -> String {
        let host = u.host ?? "?"
        let first = u.pathComponents.dropFirst().first.map { "/" + $0 } ?? ""
        return "\(u.scheme ?? "https")://\(host)\(first)/…"
    }

    public static func url(_ s: String) -> String {
        URL(string: s).map(url) ?? "‹url›"
    }

    private static let patterns: [(NSRegularExpression, String)] = {
        let raw: [(String, String)] = [
            (#"https?://[^\s"'<>]+"#, "‹url›"),
            (#"(?i)(access_token|refresh_token|id_token|client_secret|token|key|sig|signature|session[_-]?id|cookie)=([^&\s"']+)"#, "$1=‹redacted›"),
            (#"(?i)"(access_token|refresh_token|id_token|client_secret|token|session_id)"\s*:\s*"[^"]*""#, "\"$1\":\"‹redacted›\""),
            (#"(?i)authorization:\s*\S+(\s+\S+)?"#, "Authorization: ‹redacted›"),
            (#"\bya29\.[A-Za-z0-9_\-\.]+"#, "‹google-token›"),
            (#"\b1//[A-Za-z0-9_\-]{20,}"#, "‹google-refresh›"),
            (#"\b[0-9a-f]{32,}\b"#, "‹hex›"),
        ]
        return raw.compactMap { p, r in (try? NSRegularExpression(pattern: p)).map { ($0, r) } }
    }()

    /// Scrubs free text (engine stderr, error bodies) before it is logged or reported.
    public static func text(_ s: String) -> String {
        var out = s
        for (re, rep) in patterns {
            out = re.stringByReplacingMatches(in: out, range: NSRange(out.startIndex..., in: out), withTemplate: rep)
        }
        return out
    }
}
