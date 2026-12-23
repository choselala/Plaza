import Foundation
import AppKit
import AVKit
import PlazaCore

// plaza-spike — proves each source on a real Mac before any screen is built (docs/PLAN.md, Session 1).
// Every line it prints is redacted: titles and counts are fine, URLs, cookies and tokens never are.

let args = Array(CommandLine.arguments.dropFirst())
let repoRoot = URL(fileURLWithPath: FileManager.default.currentDirectoryPath)

func say(_ s: String) { print(Redact.text(s)); fflush(stdout) }
func pass(_ s: String) { say("PASS  \(s)") }
func fail(_ s: String) { say("FAIL  \(s)") }

let usage = """
plaza-spike <command>
  engine install            download latest stable yt-dlp + Deno, verify SHA-256, install
  engine status             show the installed engine
  youtube session           import Safari cookies, count Watch Later, list saved playlists
  youtube resolve <id>…     resolve videos (uses the Safari cookie jar if present)
  youtube api               Google consent (first time), then subscriptions, playlists, one UULF list
  play <id>                 resolve and play ~40 s in an AVPlayer window
  sponsorblock <id>         segments + chapters via the hash-prefix route
  vimeo list                follows, likes, watch later (token in Keychain)
  feeds list [url]          Supercast feed from Keychain, or any RSS url
  substack list <pub>       media posts from a publication's public feed
  quebec "<title>"          title language hint
  rules check               load rules/*.json and classify sample errors
"""

@MainActor
func run() async -> Int32 {
    guard let cmd = args.first else { print(usage); return 2 }
    let sub = args.dropFirst().first ?? ""
    let rest = Array(args.dropFirst(2))
    do {
        switch (cmd, sub) {

        case ("engine", "install"):
            let m = EngineManager.shared
            let y = try await m.latestYtdlp()
            let d = try await m.latestDeno()
            let manifest = EngineManifest(approvedAt: Date(), approvedBy: "spike", ytdlp: y, deno: d,
                                          youtube: .init(clientOrder: []), notes: "installed by plaza-spike")
            let inst = try await m.install(manifest, log: { say("  \($0)") })
            try manifest.write(to: Paths.support.appendingPathComponent("approved.local.json"))
            let v = try await YtDlp.current().version()
            pass("engine install — yt-dlp \(inst.ytdlpVersion) (reports \(v)), Deno \(inst.denoVersion)")

        case ("engine", "status"):
            let i = try await EngineManager.shared.installed()
            say("yt-dlp \(i.ytdlpVersion) · Deno \(i.denoVersion) · clients \(i.clientOrder.isEmpty ? "default" : i.clientOrder.joined(separator: ","))")
            let onDisk = await EngineManager.shared.versionsOnDisk().map(\.lastPathComponent)
            say("versions on disk: \(onDisk.joined(separator: ", "))")

        case ("youtube", "session"):
            let y = try await YtDlp.current()
            let jar = YtDlp.youtubeJar
            say("Importing Safari cookies (needs Full Disk Access for Terminal)…")
            try await y.importSafariCookies(to: jar)
            pass("Safari cookie import")
            let wl = try await y.flatPlaylist(":ytwatchlater", cookies: jar)
            if wl.isEmpty { fail("Watch Later returned nothing — signed out in Safari, or yt-dlp's 'playlist does not exist' auth error") }
            else { pass("Watch Later: \(wl.count) videos (first: \(wl.first!.title))") }
            try await Task.sleep(for: .seconds(3))
            let saved = try await y.flatPlaylist("https://www.youtube.com/feed/playlists", cookies: jar, limit: 60)
            pass("Saved/own playlists page: \(saved.count) entries")
            for e in saved.prefix(12) { say("   · \(e.title)") }

        case ("youtube", "resolve"):
            let y = try await YtDlp.current()
            let jar = FileManager.default.fileExists(atPath: YtDlp.youtubeJar.path) ? YtDlp.youtubeJar : nil
            say("cookies: \(jar == nil ? "none (anonymous)" : "Safari jar") · VPN: check the NordVPN menu yourself")
            for (n, id) in (rest.isEmpty ? ["dQw4w9WgXcQ"] : rest).enumerated() {
                if n > 0 { try await Task.sleep(for: .seconds(3)) }       // rate cap: 2–5 s between engine calls
                do {
                    let r = try await y.resolve(id, cookies: jar)
                    let kind: String
                    switch r.stream { case .hls: kind = "HLS"; case .progressive: kind = "progressive"; case .split: kind = "split (libmpv)" }
                    pass("\(id) — \(r.title.prefix(50)) · \(kind) · top \(r.height.map { "\($0)p" } ?? "?") · chapters \(r.chapters.count) · \(r.clientNote)")
                } catch {
                    let rule = try? Signatures.load(repoRoot.appendingPathComponent("rules/signatures.json"))
                        .classify(error.localizedDescription, source: .youtube)
                    fail("\(id) — \(error.localizedDescription) → \(rule?.id ?? "?") \(rule?.steps.map(\.rawValue).joined(separator: ">") ?? "")")
                }
            }

        case ("youtube", "api"):
            let api = YouTubeAPI()
            if Secrets.get(.googleRefresh) == nil { try await api.connect(log: { say($0) }) }
            let subs = try await api.subscriptions()
            pass("Subscriptions: \(subs.count) channels (e.g. \(subs.prefix(5).map(\.title).joined(separator: ", ")))")
            let pls = try await api.myPlaylists()
            pass("Own playlists: \(pls.count) (\(pls.prefix(6).map { "\($0.title) \($0.count)" }.joined(separator: " · ")))")
            if let ch = subs.first {
                let items = try await api.playlistItems(YouTubeAPI.longFormPlaylist(channelID: ch.id), max: 5)
                pass("UULF long-form for \(ch.title): \(items.count) items")
            }

        case ("play", _):
            let id = sub.isEmpty ? "dQw4w9WgXcQ" : sub
            let y = try await YtDlp.current()
            let jar = FileManager.default.fileExists(atPath: YtDlp.youtubeJar.path) ? YtDlp.youtubeJar : nil
            let r = try await y.resolve(id, cookies: jar)
            let url: URL
            switch r.stream {
            case .hls(let u), .progressive(let u): url = u
            case .split:
                fail("\(id) only has split streams — needs libmpv (milestone 4)"); return 1
            }
            let player = AVPlayer(url: url)
            let view = AVPlayerView(); view.player = player; view.allowsPictureInPicturePlayback = true
            let w = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 960, height: 540), styleMask: [.titled, .closable, .resizable], backing: .buffered, defer: false)
            w.title = "plaza-spike · \(r.title)"
            w.contentView = view
            w.center(); w.makeKeyAndOrderFront(nil)
            NSApp.activate()
            player.play()
            try await Task.sleep(for: .seconds(40))
            let t = player.currentTime().seconds
            if t > 20 { pass("played \(Int(t)) s of \(r.title.prefix(50))") } else { fail("only \(Int(t)) s played (status \(player.status.rawValue))") }

        case ("sponsorblock", _):
            let id = sub.isEmpty ? "dQw4w9WgXcQ" : sub
            let segs = await SponsorBlock().segments(for: id)
            pass("SponsorBlock \(id): \(segs.filter { $0.actionType != "chapter" }.count) skip segments, \(segs.filter { $0.actionType == "chapter" }.count) chapters (prefix \(SponsorBlock.prefix(for: id)))")
            for s in segs.prefix(10) { say(String(format: "   · %@ %@ %.0f–%.0f %@", s.actionType, s.category, s.start, s.end, s.description ?? "")) }

        case ("vimeo", "list"):
            let v = Vimeo()
            for which in ["feed", "likes", "watchlater"] {
                do { let items = try await v.list(which); pass("Vimeo \(which): \(items.count) (\(items.prefix(3).map(\.title).joined(separator: " · ")))") }
                catch { fail("Vimeo \(which): \(error.localizedDescription)") }
            }

        case ("feeds", "list"):
            guard let url = (rest.first ?? Secrets.get(.supercastFeed)).flatMap(URL.init(string:)) else {
                fail("no feed URL (Session 0, step 5) — or pass one"); return 1
            }
            let (feed, _) = try await Feeds.fetch(url)
            guard let feed else { fail("feed unchanged (304)"); return 1 }
            pass("Feed '\(feed.channelTitle)': \(feed.entries.count) episodes; \(feed.entries.filter { $0.enclosure != nil }.count) with media")
            for e in feed.entries.prefix(5) { say("   · \(e.title)") }

        case ("substack", "list"):
            guard let pub = rest.first ?? (sub == "list" ? nil : sub) else { fail("usage: substack list <publication>"); return 2 }
            let items = try await Substack().mediaPosts(.init(id: pub, name: pub, subdomain: pub, paid: false))
            pass("Substack \(pub): \(items.count) media posts (\(items.prefix(3).map(\.title).joined(separator: " · ")))")

        case ("quebec", _):
            let title = ([sub] + rest).joined(separator: " ")
            let (lang, conf) = QuebecFilter.titleLanguage(title)
            say("\(lang ?? "?") \(Int(conf * 100))% — \(title)")

        case ("rules", "check"):
            let sig = try Signatures.load(repoRoot.appendingPathComponent("rules/signatures.json"))
            for sample in ["ERROR: [youtube] abc: Sign in to confirm you're not a bot",
                           "ERROR: [youtube] n challenge solving failed",
                           "ERROR: [youtube:tab] The playlist does not exist",
                           "HTTP Error 403: Forbidden"] {
                let r = sig.classify(sample, source: .youtube)
                say("\(r.id) [\(r.kind.rawValue)] \(r.steps.map(\.rawValue).joined(separator: " > ")) ← \(sample)")
            }
            _ = try QuebecFilter.load(repoRoot.appendingPathComponent("rules/quebec-channels.json"))
            pass("rules load")

        default:
            print(usage); return 2
        }
        return 0
    } catch {
        fail("\(cmd) \(sub): \(error.localizedDescription)")
        return 1
    }
}

let app = NSApplication.shared
app.setActivationPolicy(args.first == "play" ? .regular : .accessory)
Task { @MainActor in
    let code = await run()
    exit(code)
}
app.run()
