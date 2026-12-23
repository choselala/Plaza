import AppKit
import PlazaCore
import SwiftUI
import WebKit

/// Blocks Google's ad loader and trackers on PBS, as an ad blocker in a browser does. Without the loader, PBS's player
/// goes straight to the programme.
@MainActor
enum PBSBlocker {
    /// WebKit's plain name doesn't say Safari, and PBS then picks a fallback player that stalls after six seconds.
    static let browserName = "Version/26.0 Safari/605.1.15"

    private static var list: WKContentRuleList?
    private static let hosts = ["imasdk\\.googleapis\\.com", "([^/]*\\.)?doubleclick\\.net", "([^/]*\\.)?googlesyndication\\.com",
                                "([^/]*\\.)?googletagmanager\\.com", "([^/]*\\.)?google-analytics\\.com"]

    static func rules() async -> WKContentRuleList? {
        if let list { return list }
        let json = try? JSONSerialization.data(withJSONObject: hosts.map {
            ["trigger": ["url-filter": "^https?://\($0)[:/]"], "action": ["type": "block"]] })
        guard let json, let store = WKContentRuleListStore.default() else { return nil }
        list = try? await store.compileContentRuleList(forIdentifier: "pbs-ads-1", encodedContentRuleList: String(decoding: json, as: UTF8.self))
        return list
    }
}

/// A PBS video in Plaza's viewer. PBS's own video page is loaded in Adam's session, so PBS decides what he may watch;
/// Plaza only makes the page's player fill the window. The position is read from the player, so Resume works.
struct PBSPlayerScreen: View {
    @Environment(AppModel.self) private var app
    let item: Item
    @State private var pm = SitePlayerModel()
    @State private var rules: WKContentRuleList?
    @State private var opened = false

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()
            if opened, let page = PBS.videoURL(item.sourceID) {
                PBSWebView(page: page, startAt: app.resumePoint(item), gain: app.gain, rules: rules, model: pm).opacity(pm.playing && pm.problem == nil ? 1 : 0).ignoresSafeArea()
            }
            if let why = pm.problem {
                VStack(spacing: 14) {
                    Image(systemName: "exclamationmark.triangle").font(.system(size: 30)).foregroundStyle(Theme.accent)
                    Text(why).font(Theme.body(14)).foregroundStyle(Theme.text).multilineTextAlignment(.center).frame(maxWidth: 520)
                    PillButton(title: "Open PBS's page", symbol: "tv") { openPage() }
                }
            } else if !pm.playing {
                ProgressView().controlSize(.large).tint(Theme.accent)
            }
            PlayerChrome(item: item, pm: pm, bar: pm.problem == nil, close: { app.playing = nil })
        }
        .task {
            rules = await PBSBlocker.rules()
            opened = true
            try? await Task.sleep(for: .seconds(25))
            if !Task.isCancelled, !pm.playing, pm.problem == nil {
                pm.problem = "PBS's player didn't start. Its page may say why (a U.S. or Canada connection, Passport, or a sign-in)"
            }
        }
        .task {
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(10))
                save()
            }
        }
        .onChange(of: pm.ended) { if pm.ended { save(); app.playing = nil } }       // before PBS starts its next video
        .onDisappear { save() }
    }

    private func openPage() { app.sitePage = PBS.videoURL(item.sourceID); app.site = .pbs; app.playing = nil }
    private func save() { if pm.position > 0 { app.record(item, position: pm.position, duration: pm.duration) } }
}

/// Follows a site's own player: PBS's or Kanopy's.
@MainActor @Observable
final class SitePlayerModel: Playback {
    var playing = false
    var isPlaying = false
    var started: Bool { playing }
    var chapters: [YtDlp.Chapter] = []
    var scrub: Double?
    var subtitles: Bool?
    var aspect: Double?
    var ended = false
    var position: Double = 0
    var duration: Double = 0
    var problem: String?
    /// Runs one of Plaza's functions in the site's player.
    var command: ((String) -> Void)?

    func toggle() { command?("plazaToggle()") }
    func seek(to s: Double) { position = clamped(s); command?("plazaSeek(\(position))") }
    func toggleSubtitles() {
        guard let on = subtitles else { return }
        command?("plazaSubtitles(\(!on))")
        subtitles = !on
    }
}

private struct PBSWebView: NSViewRepresentable {
    let page: URL
    let startAt: Double?
    let gain: Double
    let rules: WKContentRuleList?
    let model: SitePlayerModel

    func makeCoordinator() -> Coordinator { Coordinator(page, model) }

    func makeNSView(context: Context) -> WKWebView {
        let c = WKWebViewConfiguration()
        c.websiteDataStore = SiteSession.pbs.store
        c.applicationNameForUserAgent = PBSBlocker.browserName
        c.mediaTypesRequiringUserActionForPlayback = []
        c.preferences.isElementFullscreenEnabled = true
        if let rules { c.userContentController.add(rules) }
        c.userContentController.add(context.coordinator, contentWorld: .defaultClient, name: "pbs")
        c.userContentController.addUserScript(WKUserScript(source: Self.fill, injectionTime: .atDocumentStart, forMainFrameOnly: true, in: .defaultClient))
        c.userContentController.addUserScript(WKUserScript(source: Self.follow(startAt ?? 0, gain), injectionTime: .atDocumentEnd, forMainFrameOnly: false, in: .defaultClient))
        let v = WKWebView(frame: .zero, configuration: c)
        v.navigationDelegate = context.coordinator
        v.uiDelegate = context.coordinator
        v.underPageBackgroundColor = .black
        v.load(URLRequest(url: page))
        return v
    }
    func updateNSView(_ v: WKWebView, context: Context) {
        context.coordinator.gain = gain
        context.coordinator.applyVolume(v)
    }

    static func dismantleNSView(_ v: WKWebView, coordinator: Coordinator) {
        v.configuration.userContentController.removeAllScriptMessageHandlers()
        v.navigationDelegate = nil
        v.loadHTMLString("", baseURL: nil)          // stops the sound at once
    }

    /// On PBS's video page: hide everything but the player and let it fill the window.
    private static let fill = """
    if (location.host === "www.pbs.org" && location.pathname.startsWith("/video/")) {
      const s = document.createElement("style");
      s.textContent = `html,body{background:#000!important;overflow:hidden!important}
        body *{visibility:hidden!important}
        :has(iframe[name="player"]){transform:none!important;translate:none!important;rotate:none!important;scale:none!important;filter:none!important;perspective:none!important;contain:none!important;backdrop-filter:none!important;will-change:auto!important;container-type:normal!important;overflow:visible!important}
        iframe[name="player"]{visibility:visible!important;position:fixed!important;inset:0!important;width:100vw!important;height:100vh!important;max-width:none!important;max-height:none!important;border:0!important;z-index:2147483647!important}`;
      document.documentElement.append(s);
    }
    """

    /// In PBS's player: hide its bar (Plaza's does the same), start it, go to Plaza's saved position, and report where it is.
    private static func follow(_ start: Double, _ gain: Double) -> String {
        """
        if (location.host === "player.pbs.org" && window !== window.top) {
          const texts = v => v ? [...v.textTracks].filter(t => t.kind === "captions" || t.kind === "subtitles") : [];
          const say = (event, v) => webkit.messageHandlers.pbs.postMessage({event, paused: !v || v.paused, subtitles: texts(v).length ? texts(v).some(t => t.mode === "showing") : null, position: v ? v.currentTime : 0, duration: v && isFinite(v.duration) ? v.duration : 0, shape: v && v.videoHeight ? v.videoWidth / v.videoHeight : 0});
          const s = document.createElement("style");
          s.textContent = ".vjs-control-bar,.vjs-big-play-button,.vjs-title-bar,.vjs-dock-text,.vjs-dock-shelf{display:none!important}";
          document.documentElement.append(s);
          window.plazaGain = \(gain);
          window.plazaVolume = g => { window.plazaGain = g; const v = document.querySelector("video"); if (v) { v.volume = g; v.muted = g === 0; } };
          window.plazaToggle = () => { const v = document.querySelector("video"); if (v) v.paused ? v.play().catch(() => {}) : v.pause(); };
          window.plazaSeek = s => { const v = document.querySelector("video"); if (v) v.currentTime = s; };
          window.plazaSubtitles = on => { const v = document.querySelector("video"), t = texts(v); t.forEach(x => x.mode = "disabled"); if (on && t.length) (t.find(x => x.language.startsWith(navigator.language.slice(0, 2))) || t[0]).mode = "showing"; };
          let seen = null, moved = false, tries = 0;
          setInterval(() => {
            const v = document.querySelector("video");
            // The player adds its stream a moment after the video element, so ask again until it has started once.
            if (v && !moved && v.paused && tries++ < 80) v.play().catch(() => {});
            if (!v || v === seen) return;
            seen = v;
            v.addEventListener("playing", () => {
              plazaVolume(window.plazaGain);
              if (!moved) { moved = true; if (\(start) > 20 && Math.abs(v.currentTime - \(start)) > 15) v.currentTime = \(start); }
              say("playing", v);
            });
            v.addEventListener("timeupdate", () => { if (!v.paused) say("time", v); });
            for (const e of ["pause", "play"]) v.addEventListener(e, () => say(e, v));
            v.textTracks.addEventListener("addtrack", () => say("tracks", v));
            v.addEventListener("ended", () => { if (v.duration > 60) say("ended", v); });
          }, 300);
        }
        """
    }

    final class Coordinator: NSObject, WKScriptMessageHandler, WKNavigationDelegate, WKUIDelegate {
        let page: URL
        let model: SitePlayerModel
        var gain = 1.0
        private var player: WKFrameInfo?
        private var applied: Double?
        init(_ p: URL, _ m: SitePlayerModel) { page = p; model = m }

        func userContentController(_ c: WKUserContentController, didReceive message: WKScriptMessage) {
            guard message.frameInfo.securityOrigin.host == "player.pbs.org", let m = message.body as? [String: Any], !model.ended else { return }
            if player == nil {
                let f = message.frameInfo
                player = f
                model.command = { [weak w = message.webView] in w?.evaluateJavaScript($0, in: f, in: .defaultClient) }
                if let w = message.webView { applyVolume(w) } }
            model.position = m["position"] as? Double ?? model.position
            if let p = m["paused"] as? Bool { model.isPlaying = !p }
            model.subtitles = m["subtitles"] as? Bool
            if let a = m["shape"] as? Double, a > 0, abs(a - (model.aspect ?? 0)) > 0.005 { model.aspect = a }
            if let d = m["duration"] as? Double, d > 0 { model.duration = d }
            switch m["event"] as? String {
            case "playing", "time": model.playing = true; model.problem = nil
            case "ended": model.ended = true
            default: break
            }
        }
        func applyVolume(_ w: WKWebView) {
            guard let player, applied != gain else { return }
            applied = gain
            w.evaluateJavaScript("window.plazaVolume && plazaVolume(\(gain))", in: player, in: .defaultClient)
        }
        /// The page itself stays on this video: a sign-in page belongs in the sign-in window, never here.
        func webView(_ w: WKWebView, decidePolicyFor a: WKNavigationAction, decisionHandler: @escaping @MainActor (WKNavigationActionPolicy) -> Void) {
            guard a.targetFrame?.isMainFrame == true, let u = a.request.url, u.scheme == "https" else { return decisionHandler(.allow) }
            if u.host == "www.pbs.org" { return decisionHandler(.allow) }
            decisionHandler(.cancel)
            if !model.playing { model.problem = "PBS asks you to sign in again: Settings → Accounts → PBS Passport" }
        }
        func webView(_ w: WKWebView, didFailProvisionalNavigation n: WKNavigation!, withError e: Error) {
            if (e as NSError).code != NSURLErrorCancelled, model.problem == nil, !model.playing { model.problem = "PBS didn't load: \(e.localizedDescription)" }
        }
        func webView(_ w: WKWebView, createWebViewWith c: WKWebViewConfiguration, for a: WKNavigationAction, windowFeatures: WKWindowFeatures) -> WKWebView? {
            if a.navigationType == .linkActivated, let u = a.request.url, u.scheme == "https" { NSWorkspace.shared.open(u) }
            return nil
        }
    }
}
