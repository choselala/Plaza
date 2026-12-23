import Foundation

/// Cuts an HLS master playlist down to its highest resolution. AVPlayer otherwise picks a version to suit the window's
/// size and its own guess at the connection: a 4K video played at 1080p or 720p (measured 2026-12-23).
public enum TopQuality {
    /// The master with only its tallest playable versions and full addresses, or nil when there is nothing to choose
    /// (not a master, no resolutions, or none that this Mac can play). `canPlay` gets a codec's first part, like "vp09".
    public static func master(_ text: String, base: URL, canPlay: (String) -> Bool) -> (text: String, height: Int)? {
        guard text.hasPrefix("#EXTM3U") else { return nil }
        let lines = text.split(whereSeparator: \.isNewline).map(String.init)
        var out: [String] = [], versions: [(info: String, uri: String, height: Int)] = []
        var pending: String?
        for line in lines {
            if line.hasPrefix("#EXT-X-STREAM-INF:") { pending = line; continue }
            if line.hasPrefix("#EXT-X-I-FRAME-STREAM-INF:") { continue }
            if let info = pending {
                if line.hasPrefix("#") { continue }
                pending = nil
                guard let h = height(info), playable(info, canPlay), let u = URL(string: line, relativeTo: base) else { continue }
                versions.append((info, u.absoluteString, h))
            } else if line.hasPrefix("#") {
                guard let full = absolute(line, base) else { return nil }
                out.append(full)
            }
        }
        guard let top = versions.map(\.height).max() else { return nil }
        for v in versions where v.height == top { out += [v.info, v.uri] }
        return (out.joined(separator: "\n") + "\n", top)
    }

    private static func attribute(_ name: String, _ line: String) -> String? {
        guard let r = line.range(of: "[:,]\(name)=(\"[^\"]*\"|[^,]*)", options: .regularExpression) else { return nil }
        return line[r].drop { $0 != "=" }.dropFirst().trimmingCharacters(in: CharacterSet(charactersIn: "\""))
    }
    private static func height(_ info: String) -> Int? { attribute("RESOLUTION", info)?.split(separator: "x").last.flatMap { Int($0) } }
    private static func playable(_ info: String, _ canPlay: (String) -> Bool) -> Bool {
        (attribute("CODECS", info) ?? "").split(separator: ",").allSatisfy {
            canPlay(String($0.trimmingCharacters(in: .whitespaces).prefix { $0 != "." }).lowercased())
        }
    }
    /// Sound and subtitle lines carry their own address, which may be relative to the master.
    private static func absolute(_ line: String, _ base: URL) -> String? {
        guard let r = line.range(of: "[:,]URI=\"[^\"]*\"", options: .regularExpression) else { return line }
        let old = line[r].dropFirst(6).dropLast()
        guard let u = URL(string: String(old), relativeTo: base) else { return nil }
        return line.replacingCharacters(in: r, with: "\(line[r].first!)URI=\"\(u.absoluteString)\"")
    }
}
