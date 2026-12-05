import Foundation

/// Every HTTP request Plaza makes (except stream bytes, which AVPlayer/libmpv fetch) goes through here:
/// honest User-Agent, per-host pacing, back-off on 429/503, and challenge detection that never retries a bot check.
public actor Net {
    public static let shared = Net()
    public static let userAgent = "Plaza/0.1 (personal macOS app; +https://github.com/choselala/Plaza)"

    public enum Failure: LocalizedError, Equatable {
        case http(Int, host: String)
        case rateLimited(host: String, retryAfter: TimeInterval?)
        case challenge(host: String)      // HTML/captcha page where data was expected: goes to Adam, never retried
        case signedOut(host: String)      // 401, or redirected to a login page
        case paused(host: String, until: Date)

        public var errorDescription: String? {
            switch self {
            case .http(let c, let h): return "\(h) answered \(c)"
            case .rateLimited(let h, _): return "\(h) asked Plaza to slow down"
            case .challenge(let h): return "\(h) is showing a check that needs you"
            case .signedOut(let h): return "\(h) signed Plaza out"
            case .paused(let h, let until): return "\(h) paused until \(until.formatted(date: .omitted, time: .shortened))"
            }
        }
    }

    /// Minimum seconds between two requests to the same host. Conservative on purpose (one viewer).
    public static let rates: [String: TimeInterval] = [
        "www.googleapis.com": 0.2,
        "youtube.googleapis.com": 0.2,
        "sponsor.ajay.app": 0.3,
        "api.vimeo.com": 1.0,
        "www.patreon.com": 2.0,
        "substack.com": 1.0,
        "www.youtube.com": 2.0,
        "api.github.com": 1.0,
    ]

    private var last: [String: Date] = [:]
    private var pausedUntil: [String: Date] = [:]
    private let session: URLSession

    public init(session: URLSession? = nil) {
        if let session { self.session = session } else {
            let c = URLSessionConfiguration.default
            c.httpAdditionalHeaders = ["User-Agent": Net.userAgent]
            c.timeoutIntervalForRequest = 30
            c.httpCookieStorage = nil          // cookies are added explicitly per call, never shared
            c.httpShouldSetCookies = false
            self.session = URLSession(configuration: c)
        }
    }

    /// `expectJSON`: an HTML body is treated as a challenge or login wall, not as data.
    public func data(_ request: URLRequest, expectJSON: Bool = true) async throws -> (Data, HTTPURLResponse) {
        let host = request.url?.host ?? "?"
        if let until = pausedUntil[host], until > Date() { throw Failure.paused(host: host, until: until) }
        let gap = Self.rates[host] ?? 1.0
        if let prev = last[host] {
            let wait = gap - Date().timeIntervalSince(prev)
            if wait > 0 { try await Task.sleep(for: .seconds(wait)) }
        }
        last[host] = Date()

        var req = request
        if req.value(forHTTPHeaderField: "User-Agent") == nil { req.setValue(Self.userAgent, forHTTPHeaderField: "User-Agent") }
        let (data, resp) = try await session.data(for: req)
        guard let http = resp as? HTTPURLResponse else { throw Failure.http(0, host: host) }

        switch http.statusCode {
        case 200..<300, 304:
            if expectJSON, Self.looksLikeHTML(data, http) {
                if Self.looksLikeLogin(http.url) { throw Failure.signedOut(host: host) }
                pausedUntil[host] = Date().addingTimeInterval(30 * 60)
                throw Failure.challenge(host: host)
            }
            return (data, http)
        case 401:
            throw Failure.signedOut(host: host)
        case 429, 503:
            let ra = (http.value(forHTTPHeaderField: "Retry-After")).flatMap(TimeInterval.init)
            pausedUntil[host] = Date().addingTimeInterval(min(ra ?? 300, 3600))
            throw Failure.rateLimited(host: host, retryAfter: ra)
        case 403 where expectJSON && Self.looksLikeHTML(data, http):
            pausedUntil[host] = Date().addingTimeInterval(30 * 60)
            throw Failure.challenge(host: host)
        default:
            throw Failure.http(http.statusCode, host: host)
        }
    }

    public func json(_ request: URLRequest) async throws -> JSONValue {
        let (d, _) = try await data(request, expectJSON: true)
        return try JSONValue.parse(d)
    }

    public func get(_ url: URL, headers: [String: String] = [:], expectJSON: Bool = true) async throws -> (Data, HTTPURLResponse) {
        var r = URLRequest(url: url)
        for (k, v) in headers { r.setValue(v, forHTTPHeaderField: k) }
        return try await data(r, expectJSON: expectJSON)
    }

    static func looksLikeHTML(_ data: Data, _ http: HTTPURLResponse) -> Bool {
        if let ct = http.value(forHTTPHeaderField: "Content-Type")?.lowercased(), ct.contains("text/html") { return true }
        let head = String(decoding: data.prefix(256), as: UTF8.self).lowercased()
        return head.contains("<!doctype html") || head.contains("<html")
    }

    static func looksLikeLogin(_ url: URL?) -> Bool {
        let p = (url?.absoluteString ?? "").lowercased()
        return p.contains("/login") || p.contains("signin") || p.contains("accounts.google.com")
    }
}
