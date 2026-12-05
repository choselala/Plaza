import Foundation

/// Minimal RSS 2.0 / Atom reader (podcasts, Substack `/feed`, YouTube channel RSS fallback, Patreon audio RSS).
/// Foundation's XMLParser only: no dependency to keep pinned for something this small.
public final class FeedParser: NSObject, XMLParserDelegate {
    public struct Entry: Sendable, Equatable {
        public var guid: String = ""
        public var title: String = ""
        public var link: URL?
        public var published: Date?
        public var enclosure: URL?            // audio/video file (podcasts); never logged: private feeds embed tokens
        public var enclosureType: String?
        public var duration: TimeInterval?
        public var author: String?
        public var videoID: String?           // YouTube Atom `yt:videoId`
    }

    public private(set) var channelTitle = ""
    public private(set) var entries: [Entry] = []
    private var current: Entry?
    private var text = ""
    private var inItem = false

    public static func parse(_ data: Data) -> FeedParser {
        let p = FeedParser()
        let x = XMLParser(data: data)
        x.delegate = p
        x.shouldProcessNamespaces = false
        x.parse()
        return p
    }

    public func parser(_ parser: XMLParser, didStartElement name: String, namespaceURI: String?,
                       qualifiedName qName: String?, attributes a: [String: String] = [:]) {
        text = ""
        switch name {
        case "item", "entry":
            inItem = true; current = Entry()
        case "enclosure":
            current?.enclosure = a["url"].flatMap(URL.init); current?.enclosureType = a["type"]
        case "link" where inItem:
            if let href = a["href"], (a["rel"] ?? "alternate") == "alternate" { current?.link = URL(string: href) }
        case "media:content" where inItem:
            if current?.enclosure == nil { current?.enclosure = a["url"].flatMap(URL.init); current?.enclosureType = a["type"] }
        default: break
        }
    }

    public func parser(_ parser: XMLParser, foundCharacters string: String) { text += string }
    public func parser(_ parser: XMLParser, foundCDATA CDATABlock: Data) { text += String(decoding: CDATABlock, as: UTF8.self) }

    public func parser(_ parser: XMLParser, didEndElement name: String, namespaceURI: String?, qualifiedName qName: String?) {
        let t = text.trimmingCharacters(in: .whitespacesAndNewlines)
        defer { text = "" }
        guard inItem else {
            if name == "title", channelTitle.isEmpty { channelTitle = t }
            return
        }
        switch name {
        case "title": current?.title = t
        case "guid", "id": if current?.guid.isEmpty ?? false { current?.guid = t }
        case "link": if current?.link == nil, !t.isEmpty { current?.link = URL(string: t) }
        case "pubDate", "published", "updated":
            if current?.published == nil { current?.published = Self.date(t) }
        case "itunes:duration": current?.duration = Self.duration(t)
        case "author", "itunes:author", "dc:creator", "name": if current?.author == nil, !t.isEmpty { current?.author = t }
        case "yt:videoId": current?.videoID = t
        case "item", "entry":
            if var e = current {
                if e.guid.isEmpty { e.guid = e.link?.absoluteString ?? e.title }
                entries.append(e)
            }
            current = nil; inItem = false
        default: break
        }
    }

    static func date(_ s: String) -> Date? {
        if let d = ISO8601DateFormatter().date(from: s) { return d }
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        for fmt in ["EEE, dd MMM yyyy HH:mm:ss Z", "EEE, dd MMM yyyy HH:mm:ss zzz", "EEE, d MMM yyyy HH:mm:ss Z"] {
            f.dateFormat = fmt
            if let d = f.date(from: s) { return d }
        }
        return nil
    }

    /// "1:02:03", "62:03" or "3723".
    static func duration(_ s: String) -> TimeInterval? {
        let parts = s.split(separator: ":").compactMap { Double($0) }
        guard !parts.isEmpty else { return nil }
        return parts.reduce(0) { $0 * 60 + $1 }
    }
}

public enum Feeds {
    /// Fetches a feed with an ETag/Last-Modified memory so hourly polls cost nothing when unchanged.
    public static func fetch(_ url: URL, etag: String? = nil) async throws -> (FeedParser?, String?) {
        var r = URLRequest(url: url)
        if let etag { r.setValue(etag, forHTTPHeaderField: "If-None-Match") }
        let (d, http) = try await Net.shared.data(r, expectJSON: false)
        if http.statusCode == 304 { return (nil, etag) }
        return (FeedParser.parse(d), http.value(forHTTPHeaderField: "ETag"))
    }

    public static func items(_ feed: FeedParser, source: Source) -> [Item] {
        feed.entries.map { e in
            var i = Item(source: source, sourceID: e.videoID ?? e.guid, title: e.title,
                         creator: e.author ?? feed.channelTitle, published: e.published, duration: e.duration,
                         kind: (e.enclosureType ?? "").hasPrefix("audio") ? .audio : .video, pageURL: e.link)
            if let v = e.videoID { i.thumbnail = URL(string: "https://i.ytimg.com/vi/\(v)/mqdefault.jpg") }
            return i
        }
    }

    /// YouTube channel RSS (fallback only: 404s in bursts and mixes Shorts in).
    public static func youtubeChannel(_ channelID: String) -> URL {
        URL(string: "https://www.youtube.com/feeds/videos.xml?channel_id=\(channelID)")!
    }
}
