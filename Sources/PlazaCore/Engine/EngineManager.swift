import AdonisKit
import Foundation

/// Installs yt-dlp + Deno under ~/Library/Application Support/Plaza/engine/<yt-dlp version>/, flips the `current`
/// symlink, keeps the two previous versions for instant rollback. Never runs `yt-dlp -U`.
public actor EngineManager {
    public static let shared = EngineManager()

    public struct Installed: Codable, Sendable {
        public var ytdlpVersion: String
        public var ytdlpBinary: String     // path relative to the version folder
        public var denoVersion: String
        public var denoBinary: String
        public var clientOrder: [String]
    }

    public enum Problem: LocalizedError {
        case hashMismatch(String), noHash(String), missingBinary(String), notInstalled
        public var errorDescription: String? {
            switch self {
            case .hashMismatch(let a): return "\(a): SHA-256 doesn't match the approved value — not installed"
            case .noHash(let a): return "\(a): no approved SHA-256 — not installed"
            case .missingBinary(let a): return "\(a): archive didn't contain the expected program"
            case .notInstalled: return "The YouTube engine isn't installed yet (Settings → Accounts)"
            }
        }
    }

    private let fm = FileManager.default

    // MARK: Reading the installed engine

    public func installed() throws -> Installed {
        let f = Paths.currentEngine.appendingPathComponent("installed.json")
        guard fm.fileExists(atPath: f.path) else { throw Problem.notInstalled }
        return try JSONDecoder().decode(Installed.self, from: Data(contentsOf: f))
    }

    public func ytdlpURL() throws -> URL {
        let i = try installed()
        return Paths.currentEngine.appendingPathComponent(i.ytdlpBinary)
    }

    public func denoURL() throws -> URL {
        let i = try installed()
        return Paths.currentEngine.appendingPathComponent(i.denoBinary)
    }

    /// Installs what the repo's approved.json names; the copy inside the app is used offline, or while the online one
    /// has no hashes.
    public func installApproved(bundled: URL?) async throws -> Installed {
        var manifest = bundled.flatMap { try? EngineManifest.load($0) }
        if let (d, _) = try? await Net.shared.get(EngineManifest.remote, expectJSON: false) {
            let dec = JSONDecoder(); dec.dateDecodingStrategy = .iso8601
            if let online = try? dec.decode(EngineManifest.self, from: d), online.isApproved { manifest = online }
        }
        guard let manifest, manifest.isApproved else { throw Problem.noHash("approved.json") }
        return try await install(manifest)
    }

    // MARK: Installing

    /// Installs exactly what `manifest` names. With `trustUpstream` (spike only), a missing hash is filled from the
    /// project's own published checksums instead of refusing.
    public func install(_ manifest: EngineManifest, trustUpstream: Bool = false,
                        log: @Sendable (String) -> Void = { _ in }) async throws -> Installed {
        try Paths.ensure(Paths.engineRoot)
        let dir = Paths.engineRoot.appendingPathComponent(manifest.ytdlp.version, isDirectory: true)
        if fm.fileExists(atPath: dir.appendingPathComponent("installed.json").path) {
            log("yt-dlp \(manifest.ytdlp.version) already installed; switching to it")
            try flipCurrent(to: dir)
            return try installed()
        }
        let work = Paths.scratch.appendingPathComponent("engine-\(UUID().uuidString)", isDirectory: true)
        try fm.createDirectory(at: work, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: work) }

        // yt-dlp
        var y = manifest.ytdlp
        if y.sha256 == nil, trustUpstream { y.sha256 = try await upstreamYtdlpHash(version: y.version, asset: y.asset) }
        let yZip = try await download(y, into: work, log: log)
        let yDir = dir.appendingPathComponent("ytdlp", isDirectory: true)
        try fm.createDirectory(at: yDir, withIntermediateDirectories: true)
        let ytBin: URL
        if y.asset.hasSuffix(".zip") {
            _ = try await Shell.checked(URL(fileURLWithPath: "/usr/bin/ditto"), ["-x", "-k", yZip.path, yDir.path])
            guard let found = findExecutable(named: "yt-dlp_macos", under: yDir) else { throw Problem.missingBinary(y.asset) }
            ytBin = found
        } else {
            ytBin = yDir.appendingPathComponent("yt-dlp_macos")
            try fm.moveItem(at: yZip, to: ytBin)
        }
        try fm.setAttributes([.posixPermissions: 0o755], ofItemAtPath: ytBin.path)

        // Deno
        var dn = manifest.deno
        if dn.sha256 == nil, trustUpstream { dn.sha256 = try await upstreamDenoHash(dn) }
        let dZip = try await download(dn, into: work, log: log)
        let dDir = dir.appendingPathComponent("deno", isDirectory: true)
        try fm.createDirectory(at: dDir, withIntermediateDirectories: true)
        _ = try await Shell.checked(URL(fileURLWithPath: "/usr/bin/ditto"), ["-x", "-k", dZip.path, dDir.path])
        guard let denoBin = findExecutable(named: "deno", under: dDir) else { throw Problem.missingBinary(dn.asset) }
        try fm.setAttributes([.posixPermissions: 0o755], ofItemAtPath: denoBin.path)

        // Downloads from the internet carry quarantine; these were hash-verified above.
        _ = try? await Shell.run(URL(fileURLWithPath: "/usr/bin/xattr"), ["-dr", "com.apple.quarantine", dir.path])

        let rel: (URL) -> String = { String($0.path.dropFirst(dir.path.count + 1)) }
        let inst = Installed(ytdlpVersion: y.version, ytdlpBinary: rel(ytBin), denoVersion: dn.version,
                             denoBinary: rel(denoBin), clientOrder: manifest.youtube.clientOrder)
        let enc = JSONEncoder(); enc.outputFormatting = [.prettyPrinted, .sortedKeys]
        try enc.encode(inst).write(to: dir.appendingPathComponent("installed.json"))
        try flipCurrent(to: dir)
        try prune(keep: 3)
        log("Installed yt-dlp \(y.version) + Deno \(dn.version)")
        return inst
    }

    /// Point `current` at a version already on disk (rollback needs no download).
    public func flipCurrent(to dir: URL) throws {
        let link = Paths.currentEngine
        let tmp = Paths.engineRoot.appendingPathComponent("current.tmp")
        try? fm.removeItem(at: tmp)
        try fm.createSymbolicLink(at: tmp, withDestinationURL: dir)
        _ = rename(tmp.path, link.path)       // atomic replace of the symlink
    }

    public func versionsOnDisk() -> [URL] {
        let items = (try? fm.contentsOfDirectory(at: Paths.engineRoot, includingPropertiesForKeys: [.contentModificationDateKey])) ?? []
        return items.filter { $0.lastPathComponent != "current" && $0.lastPathComponent != "current.tmp" && $0.hasDirectoryPath }
            .sorted { (a, b) in
                let da = (try? a.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? .distantPast
                let db = (try? b.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? .distantPast
                return da > db
            }
    }

    private func prune(keep: Int) throws {
        let current = (try? fm.destinationOfSymbolicLink(atPath: Paths.currentEngine.path)) ?? ""
        for old in versionsOnDisk().dropFirst(keep) where old.path != current {
            try? fm.removeItem(at: old)
        }
    }

    // MARK: Download + verify

    private func download(_ a: EngineManifest.Artifact, into work: URL, log: @Sendable (String) -> Void) async throws -> URL {
        guard let expected = a.sha256?.lowercased() else { throw Problem.noHash(a.asset) }
        log("Downloading \(a.asset) \(a.version)…")
        var req = URLRequest(url: a.url)
        req.setValue(Net.userAgent, forHTTPHeaderField: "User-Agent")
        let (tmp, resp) = try await URLSession.shared.download(for: req)
        guard (resp as? HTTPURLResponse)?.statusCode == 200 else { throw Net.Failure.http((resp as? HTTPURLResponse)?.statusCode ?? 0, host: a.url.host ?? "?") }
        let dest = work.appendingPathComponent(a.asset)
        try? fm.removeItem(at: dest)
        try fm.moveItem(at: tmp, to: dest)
        let got = try SHA256File.hex(of: dest)
        guard got == expected else { throw Problem.hashMismatch(a.asset) }
        log("  SHA-256 ok")
        return dest
    }

    private func findExecutable(named name: String, under root: URL) -> URL? {
        guard let e = fm.enumerator(at: root, includingPropertiesForKeys: [.isRegularFileKey]) else { return nil }
        for case let u as URL in e where u.lastPathComponent == name {
            if (try? u.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile) == true { return u }
        }
        return nil
    }

    // MARK: Upstream metadata (canary + spike)

    /// Latest stable yt-dlp release → manifest artifact (hash from its SHA2-256SUMS).
    public func latestYtdlp(asset: String = "yt-dlp_macos.zip") async throws -> EngineManifest.Artifact {
        let rel = try await Net.shared.json(URLRequest(url: URL(string: "https://api.github.com/repos/yt-dlp/yt-dlp/releases/latest")!))
        let tag = rel["tag_name"]?.string ?? ""
        let url = URL(string: "https://github.com/yt-dlp/yt-dlp/releases/download/\(tag)/\(asset)")!
        let hash = try await upstreamYtdlpHash(version: tag, asset: asset)
        return .init(version: tag, asset: asset, url: url, sha256: hash)
    }

    public func latestDeno(asset: String = "deno-aarch64-apple-darwin.zip") async throws -> EngineManifest.Artifact {
        let rel = try await Net.shared.json(URLRequest(url: URL(string: "https://api.github.com/repos/denoland/deno/releases/latest")!))
        let tag = rel["tag_name"]?.string ?? ""
        let url = URL(string: "https://github.com/denoland/deno/releases/download/\(tag)/\(asset)")!
        var a = EngineManifest.Artifact(version: tag, asset: asset, url: url, sha256: nil)
        a.sha256 = try await upstreamDenoHash(a)
        return a
    }

    private func upstreamYtdlpHash(version: String, asset: String) async throws -> String {
        let u = URL(string: "https://github.com/yt-dlp/yt-dlp/releases/download/\(version)/SHA2-256SUMS")!
        let (d, _) = try await Net.shared.get(u, expectJSON: false)
        guard let h = SHA256File.sums(String(decoding: d, as: UTF8.self))[asset] else { throw Problem.noHash(asset) }
        return h
    }

    private func upstreamDenoHash(_ a: EngineManifest.Artifact) async throws -> String {
        let u = URL(string: a.url.absoluteString + ".sha256sum")!
        let (d, _) = try await Net.shared.get(u, expectJSON: false)
        let text = String(decoding: d, as: UTF8.self)
        guard let hex = text.split(whereSeparator: { $0 == " " || $0 == "\n" || $0 == "\t" })
            .map(String.init).first(where: { $0.count == 64 && $0.allSatisfy(\.isHexDigit) }) else { throw Problem.noHash(a.asset) }
        return hex.lowercased()
    }
}
