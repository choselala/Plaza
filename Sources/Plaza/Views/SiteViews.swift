import AppKit
import PlazaCore
import SwiftUI
import WebKit

/// A site's own pages in its own session. Plaza adds no script to them and reads nothing but the address, so it never
/// sees a password. Captchas and codes are Adam's to answer, on the page.
struct SiteWebView: NSViewRepresentable {
    let session: SiteSession
    let url: URL
    /// The address, and whether that page has finished loading (an address can still redirect before that).
    var rules: WKContentRuleList?
    var onAddress: (URL, Bool) -> Void = { _, _ in }

    func makeCoordinator() -> Coordinator { Coordinator(onAddress) }

    func makeNSView(context: Context) -> WKWebView {
        let c = WKWebViewConfiguration()
        c.websiteDataStore = session.store
        c.preferences.isElementFullscreenEnabled = true
        if let rules { c.userContentController.add(rules) }
        if session.source.usesSitePlayer { c.applicationNameForUserAgent = PBSBlocker.browserName }
        let v = WKWebView(frame: .zero, configuration: c)
        v.uiDelegate = context.coordinator
        v.navigationDelegate = context.coordinator
        v.allowsBackForwardNavigationGestures = true
        context.coordinator.watch(v)
        v.load(URLRequest(url: url))
        return v
    }
    func updateNSView(_ v: WKWebView, context: Context) { context.coordinator.onAddress = onAddress }

    static func dismantleNSView(_ v: WKWebView, coordinator: Coordinator) {
        coordinator.watching = nil
        v.loadHTMLString("", baseURL: nil)          // stops the sound at once
    }

    @MainActor final class Coordinator: NSObject, WKUIDelegate, WKNavigationDelegate {
        var onAddress: (URL, Bool) -> Void
        var watching: NSKeyValueObservation?
        init(_ f: @escaping (URL, Bool) -> Void) { onAddress = f }

        /// Follows the address, including changes a page makes without loading a new one.
        func watch(_ v: WKWebView) {
            watching = v.observe(\.url, options: [.new]) { [weak self] v, _ in
                MainActor.assumeIsolated { if let u = v.url { self?.onAddress(u, false) } }
            }
        }
        func webView(_ v: WKWebView, didFinish n: WKNavigation!) { if let u = v.url { onAddress(u, true) } }

        /// A clicked link that asks for a new window opens in this one. Pop-ups a page opens itself are ignored: Patreon's
        /// Google pop-up would otherwise replace its own sign-in form, and Google refuses embedded sign-ins.
        func webView(_ v: WKWebView, createWebViewWith c: WKWebViewConfiguration, for a: WKNavigationAction, windowFeatures: WKWindowFeatures) -> WKWebView? {
            if a.navigationType == .linkActivated, a.request.url?.scheme == "https" { v.load(a.request) }
            return nil
        }
    }
}

/// The sign-in window: the site's own page, its address in plain sight, and one hint.
struct SignInSheet: View {
    @Environment(\.dismiss) private var dismiss
    let session: SiteSession
    /// Asks the site whether the sign-in worked. Nil means yes and closes the window; otherwise it's the reason.
    let confirm: () async -> String?
    @State private var address: URL?
    @State private var checking = false
    @State private var note = ""

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 10) {
                Image(systemName: "lock.fill").font(.caption).foregroundStyle(.secondary)
                Text(address?.host ?? session.signInURL.host ?? "").font(.callout.weight(.medium)).textSelection(.enabled)
                Spacer()
                if checking { ProgressView().controlSize(.small) }
                if !note.isEmpty { Text(note).font(.caption).foregroundStyle(.secondary).lineLimit(1) }
                Button("Check Now") { Task { await check(quiet: false) } }.disabled(checking)
                Button("Close") { dismiss() }.keyboardShortcut(.cancelAction)
            }
            .padding(12)
            Divider()
            SiteWebView(session: session, url: session.signInURL) { u, loaded in
                let moved = u.host != address?.host || u.path != address?.path
                address = u
                if loaded || moved, Self.isPastSignIn(u, session.source) { Task { await check(quiet: true) } }
            }
            Divider()
            Text(Self.hint(session.source)).font(.caption).foregroundStyle(.secondary).padding(8)
        }
        .frame(width: 600, height: 620)
        .task { if session.source == .pbs { await check(quiet: true) } }      // its form asks even when he's still signed in
    }

    private func check(quiet: Bool) async {
        guard !checking else { return }
        checking = true; defer { checking = false }
        // pbs.org finishes its own sign-in a moment after its page has loaded.
        for again in (0..<(session.source == .pbs && quiet ? 3 : 1)).reversed() {
            guard let why = await confirm() else { return dismiss() }
            if !quiet { note = why }
            if again > 0 { try? await Task.sleep(for: .seconds(2)) }
        }
    }

    static func isPastSignIn(_ u: URL, _ s: Source) -> Bool {
        let path = u.path.lowercased()
        let onForm = ["login", "sign-in", "signin", "signup", "sign-up", "oauth", "auth"].contains { path.contains($0) }
        switch s {
        case .pbs: return u.host == "www.pbs.org" && !onForm
        case .patreon: return u.host == "www.patreon.com" && !onForm
        case .substack: return (u.host == "substack.com" || u.host?.hasSuffix(".substack.com") == true) && !onForm
        default: return false
        }
    }

    static func hint(_ s: Source) -> String {
        let passwords = "Saved password: right-click the field → AutoFill → Passwords."
        switch s {
        case .substack: return "Type the 6-digit code from Substack's email. Don't click the link in it."
        case .pbs: return "Use your PBS email and password, not Google. \(passwords)"
        default: return "Use your email and password, not Google. \(passwords)"
        }
    }
}

/// A source's own site inside Plaza's window: PBS (audit finding 5) and Kanopy.
struct SiteScreen: View {
    @Environment(AppModel.self) private var app
    let session: SiteSession
    @State private var address: URL?
    @State private var rules: WKContentRuleList?
    @State private var ready = false

    /// Kanopy opens on its sign-in page until its own home has been reached from there (`arrived`).
    private var first: URL {
        if session.source == .pbs { return URL(string: "https://www.pbs.org/my-list/shows/")! }
        return session.isConnected ? URL(string: "https://www.kanopy.com/en/banq/frontpage")! : session.signInURL
    }
    /// Only the address is read. The sign-in page, or BAnQ's welcome page, means Kanopy has ended the session.
    private func arrived(_ u: URL) {
        address = u
        guard session.source == .kanopy, u.host == "www.kanopy.com" else { return }
        if u.path.hasSuffix("/login") || u.path.hasSuffix("/banq") { session.isConnected = false } else if u.path.hasSuffix("/frontpage") { session.isConnected = true }
    }
    private var hint: String {
        session.source == .pbs ? "Passport plays only on a U.S. or Canada connection"
            : "Sign in with email and password, not Google · playing a film uses your library's tickets"
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 14) {
                RoundIcon(symbol: "chevron.left", size: 36) { app.site = nil; app.sitePage = nil }.help("Back to Plaza")
                Text(session.source.displayName).font(Theme.display(14)).foregroundStyle(Theme.text)
                Text(address?.host ?? "").font(Theme.body(12)).foregroundStyle(Theme.muted)
                Spacer()
                Text(hint).font(Theme.body(12)).foregroundStyle(Theme.muted)
            }
            .padding(.horizontal, 28).padding(.top, 14).frame(height: 68)
            if ready { SiteWebView(session: session, url: app.sitePage ?? first, rules: rules) { u, _ in arrived(u) } } else { Spacer() }
        }
        .task { if session.source == .pbs { rules = await PBSBlocker.rules() }; ready = true }
    }
}
