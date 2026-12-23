import AppKit
import PlazaCore
import SwiftUI
import WebKit

/// A Kanopy film in Plaza's viewer. A play spends tickets from Adam's library card, so nothing of Kanopy's player is loaded
/// until he says so here, or Kanopy says the film is still open from an earlier play. Kanopy's own watch page then plays
/// it (FairPlay), from the position Kanopy remembers.
struct KanopyPlayerScreen: View {
    private enum Step: Equatable { case checking, ask(String), open }

    @Environment(AppModel.self) private var app
    @Environment(\.openSettings) private var openSettings
    let item: Item
    @State private var pm = SitePlayerModel()
    @State private var step = Step.checking
    @State private var signedOut = false

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()
            if step == .open, pm.problem == nil, let page = Kanopy.watchURL(item) {
                KanopyWebView(page: page, gain: app.gain, model: pm).opacity(pm.playing ? 1 : 0).ignoresSafeArea()
            }
            if let why = pm.problem {
                VStack(spacing: 14) {
                    Image(systemName: "exclamationmark.triangle").font(.system(size: 30)).foregroundStyle(Theme.accent)
                    message(why)
                    if signedOut {
                        PillButton(title: "Sign in", symbol: "person.crop.circle") {
                            UserDefaults.standard.set("accounts", forKey: "settingsTab"); openSettings()
                        }
                    } else {
                        PillButton(title: "Open Kanopy's page", symbol: "film") { app.sitePage = item.pageURL; app.site = .kanopy; app.playing = nil }
                    }
                }
            } else if case .ask(let tickets) = step {
                VStack(spacing: 18) {
                    SourceLogo(source: .kanopy)
                    Text(item.title).font(Theme.display(22)).foregroundStyle(Theme.text).multilineTextAlignment(.center).frame(maxWidth: 620)
                    message(tickets)
                    PillButton(title: "Play", symbol: "play.fill", prominent: true) { step = .open }.keyboardShortcut(.defaultAction)
                }
            } else if !pm.playing {
                ProgressView().controlSize(.large).tint(Theme.accent)
            }
            PlayerChrome(item: item, pm: pm, bar: step == .open && pm.problem == nil, close: { app.playing = nil })
        }
        .task { await check() }
        .task(id: step) {
            guard step == .open else { return }
            try? await Task.sleep(for: .seconds(45))
            if !Task.isCancelled, !pm.playing, pm.problem == nil { pm.problem = "Kanopy's player didn't start. Its page may say why" }
        }
        .task {
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(10))
                save()
            }
        }
        .onChange(of: pm.ended) { if pm.ended { save(); app.playing = nil } }       // before Kanopy starts the next episode
        .onDisappear {
            save()
            if pm.playing { Task { await app.refreshMember(.kanopy, olderThan: 60) } }      // Continue Watching has changed
        }
    }

    private func message(_ s: String) -> some View {
        Text(s).font(Theme.body(14)).foregroundStyle(Theme.text).multilineTextAlignment(.center).frame(maxWidth: 520)
    }

    private func check() async {
        do {
            let card = try await MemberLibrary.kanopyCard()
            let open = await MemberLibrary.kanopyStillOpen(item, card)
            guard step == .checking else { return }
            if open { step = .open; return }
            let left = card.tickets.map { n in "\(n)\(card.monthly.map { " of \($0)" } ?? "") left this month" }
            step = .ask("Playing this uses tickets from your library card" + (left.map { " · \($0)" } ?? ""))
        } catch SiteSession.Problem.signedOut {
            signedOut = true
            pm.problem = "Kanopy is signed out"
        } catch { step = .ask("Playing this uses tickets from your library card") }
    }

    private func save() { if pm.position > 0 { app.record(item, position: pm.position, duration: pm.duration) } }
}

private struct KanopyWebView: NSViewRepresentable {
    let page: URL
    let gain: Double
    let model: SitePlayerModel

    func makeCoordinator() -> Coordinator { Coordinator(model) }

    func makeNSView(context: Context) -> WKWebView {
        let c = WKWebViewConfiguration()
        c.websiteDataStore = SiteSession.kanopy.store
        c.applicationNameForUserAgent = PBSBlocker.browserName      // Kanopy gives Safari the kind of stream WebKit can play
        c.mediaTypesRequiringUserActionForPlayback = []
        c.userContentController.add(context.coordinator, contentWorld: .page, name: "kanopy")
        c.userContentController.addUserScript(WKUserScript(source: Self.follow(gain), injectionTime: .atDocumentStart, forMainFrameOnly: true, in: .page))
        let v = WKWebView(frame: .zero, configuration: c)
        v.navigationDelegate = context.coordinator
        v.uiDelegate = context.coordinator
        v.underPageBackgroundColor = .black
        context.coordinator.gain = gain
        context.coordinator.watch(v)
        model.command = { [weak v] in v?.evaluateJavaScript($0) }
        v.load(URLRequest(url: page))
        return v
    }
    func updateNSView(_ v: WKWebView, context: Context) {
        guard context.coordinator.gain != gain else { return }
        context.coordinator.gain = gain
        v.evaluateJavaScript("window.plazaVolume && plazaVolume(\(gain))")
    }

    static func dismantleNSView(_ v: WKWebView, coordinator: Coordinator) {
        coordinator.watching = nil
        coordinator.model.command = nil
        v.configuration.userContentController.removeAllScriptMessageHandlers()
        v.navigationDelegate = nil
        v.loadHTMLString("", baseURL: nil)          // stops the sound at once
    }

    /// On the watch page only, never on a sign-in page: show nothing but the picture and its subtitles, press play, and
    /// report where it is. It runs in the page's own world because Kanopy's subtitles live in its player (video.js).
    private static func follow(_ gain: Double) -> String {
        """
        (() => {
          if (location.host !== "www.kanopy.com" || !location.pathname.includes("/watch/video/")) return;
          const style = document.createElement("style");
          style.textContent = `html,body{background:#000!important;overflow:hidden!important}
            body *{visibility:hidden!important}
            :has(.vjs-tech){transform:none!important;translate:none!important;rotate:none!important;scale:none!important;filter:none!important;perspective:none!important;contain:none!important;backdrop-filter:none!important;will-change:auto!important;container-type:normal!important;overflow:visible!important}
            .vjs-tech,.vjs-text-track-display{position:fixed!important;inset:0!important;width:100vw!important;height:100vh!important;max-width:none!important;max-height:none!important}
            .vjs-tech{visibility:visible!important;object-fit:contain!important;z-index:2147483646!important}
            .vjs-text-track-display{z-index:2147483647!important;pointer-events:none!important}
            .vjs-text-track-display,.vjs-text-track-display *{visibility:visible!important}`;
          document.documentElement.append(style);
          const film = () => document.querySelector("video.vjs-tech");
          const texts = () => { const t = document.querySelector(".video-js")?.player?.textTracks?.(); return t ? Array.from(t).filter(x => x.kind === "captions" || x.kind === "subtitles") : []; };
          const say = event => {
            const v = film(), t = texts();
            webkit.messageHandlers.kanopy.postMessage({event, paused: !v || v.paused, subtitles: t.length ? t.some(x => x.mode === "showing") : null, position: v ? v.currentTime : 0, duration: v && isFinite(v.duration) ? v.duration : 0, shape: v && v.videoHeight ? v.videoWidth / v.videoHeight : 0});
          };
          let gain = \(gain), seen = null, moved = false, tries = 0, over = false;
          window.plazaVolume = g => { gain = g; const v = film(); if (v) { v.volume = g; v.muted = g === 0; } };
          window.plazaToggle = () => { const v = film(); if (v) v.paused ? v.play().catch(() => {}) : v.pause(); };
          window.plazaSeek = s => { const v = film(); if (v) v.currentTime = s; };
          window.plazaSubtitles = on => { const t = texts(); t.forEach(x => x.mode = "disabled"); if (on && t.length) (t.find(x => (x.language || "").startsWith(navigator.language.slice(0, 2))) || t[0]).mode = "showing"; };
          // At the end Kanopy would open the next episode, which is another play. Plaza stops there instead.
          document.addEventListener("ended", e => { const v = film(); if (e.target !== v || v.duration < 60) return; e.stopImmediatePropagation(); over = true; say("ended"); }, true);
          const timer = setInterval(() => {
            if (over) return clearInterval(timer);
            const trouble = document.querySelector(".video-player-error-container");
            if (trouble) { webkit.messageHandlers.kanopy.postMessage({event: "error", why: [...trouble.querySelectorAll("h5,p")].map(x => x.textContent.trim()).filter(Boolean).join(". ").slice(0, 300)}); return clearInterval(timer); }
            const v = film();
            if (!v) return;
            // Opened directly, Kanopy waits for a click on its own play button. Adam has already pressed Plaza's.
            if (!moved && v.paused && v.readyState > 0 && tries++ < 40) v.play().catch(() => {});
            if (v === seen) return;
            seen = v;
            v.addEventListener("playing", () => { moved = true; window.plazaVolume(gain); say("playing"); });
            v.addEventListener("timeupdate", () => { if (!v.paused) say("time"); });
            for (const e of ["pause", "play"]) v.addEventListener(e, () => say(e));
          }, 300);
        })();
        """
    }

    final class Coordinator: NSObject, WKScriptMessageHandler, WKNavigationDelegate, WKUIDelegate {
        let model: SitePlayerModel
        var gain = 1.0
        var watching: NSKeyValueObservation?
        init(_ m: SitePlayerModel) { model = m }

        /// Kanopy moves between its pages without loading them, so its address is followed too.
        func watch(_ v: WKWebView) {
            watching = v.observe(\.url, options: [.new]) { [weak self] v, _ in
                MainActor.assumeIsolated {
                    guard let self, let u = v.url, u.host == "www.kanopy.com", !u.path.contains("/watch/"), self.model.problem == nil, !self.model.ended else { return }
                    if self.model.playing { self.model.ended = true }       // its player closed itself
                    else { self.model.problem = u.path.contains("/login") ? "Kanopy asks you to sign in again: Settings → Accounts → Kanopy" : "Kanopy didn't open this film. Its page may say why" }
                }
            }
        }

        func userContentController(_ c: WKUserContentController, didReceive message: WKScriptMessage) {
            guard message.frameInfo.isMainFrame, message.frameInfo.securityOrigin.host == "www.kanopy.com",
                  let m = message.body as? [String: Any], !model.ended else { return }
            if m["event"] as? String == "error" {
                let why = m["why"] as? String ?? ""
                model.problem = why.isEmpty ? "Kanopy couldn't play this film" : "Kanopy: \(why)"
                return
            }
            model.position = m["position"] as? Double ?? model.position
            if let p = m["paused"] as? Bool { model.isPlaying = !p }
            model.subtitles = m["subtitles"] as? Bool
            if let a = m["shape"] as? Double, a > 0, abs(a - (model.aspect ?? 0)) > 0.005 { model.aspect = a }
            if let d = m["duration"] as? Double, d > 0 { model.duration = d }
            switch m["event"] as? String {
            case "playing", "time": model.playing = true
            case "ended": model.ended = true
            default: break
            }
        }
        /// The window stays on this film: a sign-in page belongs in the sign-in window, never here.
        func webView(_ w: WKWebView, decidePolicyFor a: WKNavigationAction, decisionHandler: @escaping @MainActor (WKNavigationActionPolicy) -> Void) {
            guard a.targetFrame?.isMainFrame == true, let u = a.request.url, u.scheme == "https" else { return decisionHandler(.allow) }
            decisionHandler(u.host == "www.kanopy.com" && !u.path.contains("/login") ? .allow : .cancel)
        }
        func webView(_ w: WKWebView, didFailProvisionalNavigation n: WKNavigation!, withError e: Error) {
            if (e as NSError).code != NSURLErrorCancelled, model.problem == nil, !model.playing { model.problem = "Kanopy didn't load: \(e.localizedDescription)" }
        }
        func webView(_ w: WKWebView, createWebViewWith c: WKWebViewConfiguration, for a: WKNavigationAction, windowFeatures: WKWindowFeatures) -> WKWebView? { nil }
    }
}
