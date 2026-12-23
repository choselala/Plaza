import AppKit
import PlazaCore
import SwiftUI
import WebKit

/// Vimeo videos play in Vimeo's own embedded player, filling Plaza's window: Vimeo refuses stream lookups from
/// anything else (found 2026-12-23), and the embed is its supported way. The player's messages report the position, so
/// Resume works. Its own controls are off (`controls=0`): Plaza's bar sends it commands instead. A copy-protected video may not start; then a button
/// offers Vimeo's page.
struct VimeoPlayerScreen: View {
    @Environment(AppModel.self) private var app
    let item: Item
    @State private var vm = VimeoPlayerModel()

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()
            if let page = Vimeo.embedURL(item.sourceID, startAt: vm.startAt), let start = vm.opened {
                VimeoWebView(page: page, gain: app.gain, model: vm).id(start).opacity(vm.problem == nil ? 1 : 0).ignoresSafeArea()
            }
            if let why = vm.problem {
                VStack(spacing: 14) {
                    Image(systemName: "exclamationmark.triangle").font(.system(size: 30)).foregroundStyle(Theme.accent)
                    Text(why).font(Theme.body(14)).foregroundStyle(Theme.text).multilineTextAlignment(.center).frame(maxWidth: 520)
                    PillButton(title: "Open on Vimeo", symbol: "arrow.up.right.square") { if let u = item.pageURL { NSWorkspace.shared.open(u) } }
                }
            } else if !vm.ready {
                ProgressView().controlSize(.large).tint(Theme.accent)
            }
            PlayerChrome(item: item, pm: vm, bar: vm.problem == nil, close: { app.playing = nil }) {
                if vm.slow && vm.position == 0 && vm.problem == nil {
                    PillButton(title: "Not starting? Open on Vimeo", symbol: "arrow.up.right.square") {
                        if let u = item.pageURL { NSWorkspace.shared.open(u) }
                    }
                    .background(Theme.bg.opacity(0.85), in: Capsule())
                }
            }
        }
        .onAppear {
            vm.startAt = app.resumePoint(item)
            vm.opened = Date()
            if Vimeo.embedURL(item.sourceID) == nil { vm.problem = Vimeo.Problem.gone.localizedDescription }
        }
        .task { try? await Task.sleep(for: .seconds(15)); if !Task.isCancelled { vm.slow = true } }
        .task {
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(10))
                save()
            }
        }
        .onDisappear { save() }
    }

    private func save() { if vm.position > 0 { app.record(item, position: vm.position, duration: vm.duration) } }
}

@MainActor @Observable
final class VimeoPlayerModel: Playback {
    var startAt: Double?
    var opened: Date?
    var ready = false
    var isPlaying = false
    var started: Bool { position > 0 }
    var chapters: [YtDlp.Chapter] = []
    var scrub: Double?
    var subtitles: Bool?
    var aspect: Double?
    var slow = false
    var position: Double = 0
    var duration: Double = 0
    var problem: String?
    /// Runs one of the page's own functions.
    var command: ((String) -> Void)?

    func toggle() { command?(isPlaying ? "send('pause')" : "send('play')") }
    func seek(to s: Double) { position = clamped(s); command?("send('setCurrentTime', \(position))") }
    func toggleSubtitles() {
        guard let on = subtitles else { return }
        command?(on ? "send('disableTextTrack')" : "subtitlesOn()")
        subtitles = !on
    }

    /// One message from Vimeo's player, already checked to come from player.vimeo.com.
    func receive(_ m: [String: Any]) {
        let data = m["data"] as? [String: Any] ?? [:]
        switch m["event"] as? String {
        case "ready": ready = true
        case "play", "playing": isPlaying = true
        case "pause", "ended": isPlaying = false
        case "shape": if let w = data["w"] as? Double, let h = data["h"] as? Double, w > 0, h > 0 { aspect = w / h }
        case "subtitles": subtitles = data["on"] as? Bool
        case "chapters":
            let found = (data["list"] as? [[String: Any]] ?? []).compactMap { c in (c["startTime"] as? Double).map { ($0, c["title"] as? String ?? "") } }
            chapters = found.enumerated().map { i, c in
                YtDlp.Chapter(title: c.1, start: c.0, end: i + 1 < found.count ? found[i + 1].0 : max(duration, c.0))
            }
        case "timeupdate":
            ready = true
            position = data["seconds"] as? Double ?? position
            duration = data["duration"] as? Double ?? duration
        case "error":
            // Refused autoplay and the like can also arrive here; only errors that stop the player from loading count.
            guard data["method"] as? String == "ready" else { return }
            problem = (data["name"] as? String == "NotFoundError" ? Vimeo.Problem.gone : .embedOff).localizedDescription
        default: break
        }
    }
}

private struct VimeoWebView: NSViewRepresentable {
    let page: URL
    let gain: Double
    let model: VimeoPlayerModel

    /// Vimeo's own store, separate from every other site's (audit section 2).
    private static let store = WKWebsiteDataStore(forIdentifier: UUID(uuidString: "6B0B6B0E-3C1D-4E55-9C0A-56494D454F01")!)

    func makeCoordinator() -> Coordinator { Coordinator(model) }

    func makeNSView(context: Context) -> WKWebView {
        let c = WKWebViewConfiguration()
        c.websiteDataStore = Self.store
        c.mediaTypesRequiringUserActionForPlayback = []
        c.preferences.isElementFullscreenEnabled = true
        c.userContentController.add(context.coordinator, name: "vimeo")
        let v = WKWebView(frame: .zero, configuration: c)
        v.uiDelegate = context.coordinator
        v.underPageBackgroundColor = .black
        model.command = { [weak v] in v?.evaluateJavaScript($0) }
        v.loadHTMLString(Self.html(page, gain), baseURL: URL(string: "https://plaza.invalid/"))
        return v
    }
    func updateNSView(_ v: WKWebView, context: Context) { v.evaluateJavaScript("window.plazaVolume && plazaVolume(\(gain))") }

    static func dismantleNSView(_ v: WKWebView, coordinator: Coordinator) {
        v.configuration.userContentController.removeAllScriptMessageHandlers()
        v.loadHTMLString("", baseURL: nil)          // stops the sound at once
    }

    /// Plaza's own page around Vimeo's frame. Only messages from Vimeo's player are passed on.
    private static func html(_ page: URL, _ gain: Double) -> String {
        let src = page.absoluteString.replacingOccurrences(of: "&", with: "&amp;")
        return """
        <!doctype html><meta charset="utf-8"><style>html,body{margin:0;height:100%;background:#000;overflow:hidden}iframe{border:0;width:100%;height:100%}</style>
        <script>
        const vimeo = "https://player.vimeo.com";
        let heard = false, gain = \(gain);
        const send = (method, value) => document.querySelector("iframe").contentWindow.postMessage({method, value}, vimeo);
        // Vimeo's player starts muted; an explicit volume also turns its sound on.
        function plazaVolume(v) { gain = v; if (heard) { send("setMuted", v === 0); if (v > 0) send("setVolume", v); } }
        let track = null, wide = 0;
        function subtitlesOn() { if (track) send("enableTextTrack", {language: track.language, kind: track.kind}); }
        const say = (event, data) => webkit.messageHandlers.vimeo.postMessage({event, data});
        addEventListener("message", e => {
          const f = document.querySelector("iframe");
          if (e.origin !== vimeo || !f || e.source !== f.contentWindow) return;
          let m = e.data; if (typeof m === "string") { try { m = JSON.parse(m) } catch { return } }
          // The highest resolution, where the uploader allows choosing; elsewhere Vimeo's Auto climbs to it by itself.
          if (m && m.method === "getQualities" && Array.isArray(m.value)) {
            const best = m.value.map(q => q.id).filter(q => /^\\d+p/.test(q)).sort((a, b) => parseInt(b) - parseInt(a))[0];
            if (best) send("setQuality", best);
          }
          if (m && m.method === "getVideoWidth") wide = m.value;
          if (m && m.method === "getVideoHeight") say("shape", {w: wide, h: m.value});
          if (m && m.method === "getTextTracks" && Array.isArray(m.value) && m.value.length) {
            const mine = navigator.language.slice(0, 2);
            track = m.value.find(t => t.language.startsWith(mine)) || m.value[0];
            say("subtitles", {on: m.value.some(t => t.mode === "showing")});
          }
          if (m && m.method === "getChapters" && Array.isArray(m.value) && m.value.length > 1) say("chapters", {list: m.value.map(c => ({startTime: c.startTime, title: c.title}))});
          if (!m || !m.event) return;
          if (m.event === "ready") for (const v of ["play", "pause", "ended", "timeupdate", "error"]) send("addEventListener", v);
          if (m.event === "play" && !heard) { heard = true; plazaVolume(gain); send("getQualities"); send("getTextTracks"); send("getChapters"); send("getVideoWidth"); send("getVideoHeight"); }
          webkit.messageHandlers.vimeo.postMessage({event: m.event, data: m.data || {}});
        });
        </script>
        <iframe src="\(src)" allow="autoplay; fullscreen; picture-in-picture; encrypted-media" allowfullscreen></iframe>
        """
    }

    final class Coordinator: NSObject, WKScriptMessageHandler, WKUIDelegate {
        let model: VimeoPlayerModel
        init(_ m: VimeoPlayerModel) { model = m }
        func userContentController(_ c: WKUserContentController, didReceive message: WKScriptMessage) {
            if let m = message.body as? [String: Any] { model.receive(m) }
        }
        /// Links in the player (the Vimeo logo, the creator) open in the browser.
        func webView(_ w: WKWebView, createWebViewWith c: WKWebViewConfiguration, for a: WKNavigationAction, windowFeatures: WKWindowFeatures) -> WKWebView? {
            if let u = a.request.url, u.scheme == "https" { NSWorkspace.shared.open(u) }
            return nil
        }
    }
}
