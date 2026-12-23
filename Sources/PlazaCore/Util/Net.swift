import AdonisKit
import Foundation

/// Every HTTP request Plaza makes (except stream bytes, which AVPlayer/libmpv fetch) goes through here: AdonisKit's
/// `PoliteNet` with Plaza's name and rates. `.signedIn` means each request is sent once, cookies are only ever added
/// explicitly per call, and an HTML page where data was expected is a check for Adam (or a sign-out), never retried.
public struct Net: Sendable {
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

        init(_ e: PoliteNet.NetError) {
            switch e {
            case .http(let c, let h): self = .http(c, host: h)
            case .slowDown(let h, let after, _): self = .rateLimited(host: h, retryAfter: after)
            case .botCheck(let h, _): self = .challenge(host: h)
            case .signedOut(let h, _): self = .signedOut(host: h)
            case .paused(let h, let secs, _): self = .paused(host: h, until: Date().addingTimeInterval(TimeInterval(secs)))
            }
        }
    }

    /// Requests per second to one host; 1 for any other. Conservative on purpose (one viewer).
    public static let rates: [String: Double] = [
        "www.googleapis.com": 5,
        "youtube.googleapis.com": 5,
        "sponsor.ajay.app": 3,
        "api.vimeo.com": 1,
        "www.patreon.com": 0.5,
        "substack.com": 1,
        "www.youtube.com": 0.5,
        "api.github.com": 1,
    ]

    private let client: PoliteNet

    public init(configuration: URLSessionConfiguration = .default) {
        client = PoliteNet(appName: "Plaza", userAgent: Self.userAgent, rates: Self.rates, cacheDir: nil,
                           behavior: .signedIn, configuration: configuration)
    }

    /// `expectJSON`: an HTML body is treated as a challenge or login wall, not as data. A 304 is returned, not thrown.
    public func data(_ request: URLRequest, expectJSON: Bool = true) async throws -> (Data, HTTPURLResponse) {
        do { return try await client.response(request, expectJSON: expectJSON) }
        catch let e as PoliteNet.NetError { throw Failure(e) }
    }

    public func json(_ request: URLRequest) async throws -> JSONValue {
        try JSONValue.parse(try await data(request).0)
    }

    public func get(_ url: URL, headers: [String: String] = [:], expectJSON: Bool = true) async throws -> (Data, HTTPURLResponse) {
        var r = URLRequest(url: url)
        for (k, v) in headers { r.setValue(v, forHTTPHeaderField: k) }
        return try await data(r, expectJSON: expectJSON)
    }
}
