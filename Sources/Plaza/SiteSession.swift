import AdonisKit
import Foundation
import PlazaCore
import WebKit

/// One site's signed-in session: its own WebKit store (audit section 2), used by the sign-in window and by a hidden
/// page that asks the site for Adam's lists. The hidden page only ever opens the site's robots.txt, so nothing here
/// runs on a sign-in page.
@MainActor
final class SiteSession {
    enum Problem: LocalizedError, Equatable {
        case signedOut(String), check(String), answered(String, Int), unreadable(String)
        var errorDescription: String? {
            switch self {
            case .signedOut(let n): return "\(n) is signed out. Sign in again"
            case .check(let n): return "\(n) wants to check it's you. Open Sign In and answer it there"
            case .answered(let n, let code): return "\(n) answered \(code)"
            case .unreadable(let n): return "\(n) changed its answer. Plaza needs an update"
            }
        }
    }

    static let patreon = SiteSession(.patreon, id: "6B0B6B0E-3C1D-4E55-9C0A-504154524E01", origin: "https://www.patreon.com",
                                     signIn: "https://www.patreon.com/login")
    static let substack = SiteSession(.substack, id: "6B0B6B0E-3C1D-4E55-9C0A-535542535401", origin: "https://substack.com",
                                      signIn: "https://substack.com/sign-in")
    static let pbs = SiteSession(.pbs, id: "6B0B6B0E-3C1D-4E55-9C0A-504253504201", origin: "https://www.pbs.org",
                                 signIn: "https://account.pbs.org/accounts/")
    /// Only its own site inside Plaza (`SiteScreen`): Kanopy's terms rule out automated reading, and every play spends a
    /// ticket, so Plaza never asks it for lists and never starts a film.
    static let kanopy = SiteSession(.kanopy, id: "6B0B6B0E-3C1D-4E55-9C0A-4B414E4F5001", origin: "https://www.kanopy.com",
                                    signIn: "https://www.kanopy.com/en/banq/login")      // Adam's library, BAnQ
    static func of(_ s: Source) -> SiteSession? {
        switch s { case .patreon: return patreon; case .substack: return substack; case .pbs: return pbs; case .kanopy: return kanopy; default: return nil }
    }

    let source: Source
    let signInURL: URL
    let store: WKWebsiteDataStore
    private let origin: URL
    private var page: WKWebView?
    private var waiter: PageWaiter?
    private var last = Date.distantPast
    private var queue: Task<Void, Never>?

    private init(_ s: Source, id: String, origin: String, signIn: String) {
        source = s; signInURL = URL(string: signIn)!; self.origin = URL(string: origin)!
        store = WKWebsiteDataStore(forIdentifier: UUID(uuidString: id)!)
    }

    /// Set once the site has confirmed the sign-in; cleared by Sign Out. No secret in it.
    var isConnected: Bool {
        get { UserDefaults.standard.bool(forKey: "signedIn.\(source.rawValue)") }
        set { UserDefaults.standard.set(newValue, forKey: "signedIn.\(source.rawValue)") }
    }

    /// JSON from the site's own address, asked one at a time and at most one a second.
    func json(_ url: URL) async throws -> JSONValue {
        let before = queue
        let work = Task { () async throws -> JSONValue in
            await before?.value
            let wait = 1 - Date().timeIntervalSince(last)
            if wait > 0 { try await Task.sleep(for: .seconds(wait)) }
            defer { last = Date() }
            return try await ask(url)
        }
        queue = Task { _ = try? await work.value }
        return try await work.value
    }

    private func ask(_ url: URL) async throws -> JSONValue {
        let name = source.displayName
        guard url.scheme == "https", url.host == origin.host else { throw Problem.unreadable(name) }
        let view = try await ready()
        let answer = try await view.callAsyncJavaScript(
            "const r = await fetch(u, {credentials: 'include', headers: {Accept: 'application/json'}, signal: AbortSignal.timeout(20000)});"
            + "return {status: r.status, type: r.headers.get('content-type') || '', body: await r.text()};",
            arguments: ["u": url.absoluteString], in: nil, contentWorld: .defaultClient) as? [String: Any]
        guard let answer, let status = answer["status"] as? Int, let body = answer["body"] as? String else { throw Problem.unreadable(name) }
        // PBS labels its JSON as plain text, so a 200 is judged by whether it reads as JSON.
        let isJSON = (answer["type"] as? String ?? "").contains("json")
        if status == 401 { throw Problem.signedOut(name) }
        if !isJSON, status == 403 || status == 503 || status == 429 { throw Problem.check(name) }
        guard status == 200 else { throw Problem.answered(name, status) }
        guard let j = try? JSONValue.parse(Data(body.utf8)), j.object != nil || j.array != nil else { throw Problem.unreadable(name) }
        return j
    }

    private func ready() async throws -> WKWebView {
        if let page { return page }
        let c = WKWebViewConfiguration()
        c.websiteDataStore = store
        let v = WKWebView(frame: .init(x: 0, y: 0, width: 400, height: 300), configuration: c)
        let w = PageWaiter()
        v.navigationDelegate = w; waiter = w
        try await w.load(v, origin.appendingPathComponent("robots.txt"))
        guard v.url?.host == origin.host else { throw Problem.check(source.displayName) }
        page = v
        return v
    }

    /// This site's cookies, for the player's request for one stream. Kept in memory only.
    func cookies() async -> [HTTPCookie] { await store.httpCookieStore.allCookies() }

    func signOut() async {
        isConnected = false
        page = nil; waiter = nil
        await store.removeData(ofTypes: WKWebsiteDataStore.allWebsiteDataTypes(), modifiedSince: .distantPast)
    }
}

/// Waits for one page load, for at most 20 seconds.
@MainActor
private final class PageWaiter: NSObject, WKNavigationDelegate {
    private var done: CheckedContinuation<Void, Error>?
    func load(_ v: WKWebView, _ u: URL) async throws {
        let limit = Task { try await Task.sleep(for: .seconds(20)); finish(URLError(.timedOut)) }
        defer { limit.cancel() }
        try await withCheckedThrowingContinuation { c in done = c; v.load(URLRequest(url: u)) }
    }
    private func finish(_ e: Error?) {
        guard let c = done else { return }
        done = nil
        if let e { c.resume(throwing: e) } else { c.resume() }
    }
    func webView(_ v: WKWebView, didFinish n: WKNavigation!) { finish(nil) }
    func webView(_ v: WKWebView, didFail n: WKNavigation!, withError e: Error) { finish(e) }
    func webView(_ v: WKWebView, didFailProvisionalNavigation n: WKNavigation!, withError e: Error) { finish(e) }
}
