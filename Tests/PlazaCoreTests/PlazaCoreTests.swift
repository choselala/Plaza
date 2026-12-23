import AdonisKit
import XCTest
@testable import PlazaCore

final class PlazaCoreTests: XCTestCase {

    func fixture(_ name: String) throws -> Data {
        let url = try XCTUnwrap(Bundle.module.url(forResource: name, withExtension: nil, subdirectory: "Fixtures"))
        return try Data(contentsOf: url)
    }

    func testSponsorBlockPrefixIsFourHex() {
        let p = SponsorBlock.prefix(for: "dQw4w9WgXcQ")
        XCTAssertEqual(p.count, 4)
        XCTAssertTrue(p.allSatisfy(\.isHexDigit))
    }

    func testSponsorBlockParsePicksOwnVideo() throws {
        let segs = SponsorBlock.parse(try fixture("sponsorblock.json"), videoID: "abcdefghijk")
        XCTAssertEqual(segs.count, 2)
        XCTAssertEqual(segs.first?.category, "sponsor")
        XCTAssertEqual(segs.last?.actionType, "chapter")
    }

    func testFeedParserRSSPodcast() throws {
        let f = FeedParser.parse(try fixture("podcast.xml"))
        XCTAssertEqual(f.channelTitle, "Example Show")
        XCTAssertEqual(f.entries.count, 2)
        XCTAssertEqual(f.entries[0].duration, 3723)
        XCTAssertEqual(f.entries[0].enclosureType, "audio/mpeg")
        XCTAssertNotNil(f.entries[0].published)
    }

    func testFeedParserYouTubeAtom() throws {
        let f = FeedParser.parse(try fixture("youtube-atom.xml"))
        XCTAssertEqual(f.entries.first?.videoID, "abcdefghijk")
        let items = Feeds.items(f, source: .youtube)
        XCTAssertEqual(items.first?.sourceID, "abcdefghijk")
    }

    func testRedactRemovesURLsAndTokens() {
        let s = Redact.text("ERROR fetching https://rr3---sn.googlevideo.com/videoplayback?sig=AAA&expire=1 token=abc123 ya29.a0Aabc")
        XCTAssertFalse(s.contains("googlevideo"))
        XCTAssertFalse(s.contains("abc123"))
        XCTAssertFalse(s.contains("ya29.a0"))
    }

    func testSignaturesClassify() throws {
        let sig = try Signatures.load(URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("rules/signatures.json"))
        XCTAssertEqual(sig.classify("Sign in to confirm you're not a bot", source: .youtube).id, "yt-bot-check")
        XCTAssertEqual(sig.classify("ERROR: The playlist does not exist", source: .youtube).kind, .session)
        XCTAssertEqual(sig.classify("something new", source: .vimeo).id, "unknown")
        XCTAssertFalse(sig.classify("Sign in to confirm you're not a bot", source: .youtube).steps.contains(.retry),
                       "a bot check is never simply retried")
    }

    func testDedupePrefersPaidCopy() {
        let yt = Item(source: .youtube, sourceID: "a", title: "You Can See Everything!", creator: "Some Creator")
        let pat = Item(source: .patreon, sourceID: "b", title: "You can see everything", creator: "Some Creator")
        let merged = Dedupe.merge([yt, pat])
        XCTAssertEqual(merged.count, 1)
        XCTAssertEqual(merged.first?.source, .patreon)
    }

    func testSponsorBlockOnlyOnMatchingLength() {
        var pat = Item(source: .patreon, sourceID: "b", title: "x", creator: "y")
        pat.duration = 1000
        XCTAssertTrue(Dedupe.sponsorBlockApplies(playing: pat, youtubeCopyDuration: 1000.6))
        XCTAssertFalse(Dedupe.sponsorBlockApplies(playing: pat, youtubeCopyDuration: 1030))
    }

    func testQuebecFilterNeverTouchesPlaylists() {
        let f = QuebecFilter(rules: .init(hideChannels: ["UCrc": "Radio-Canada Archives"], keepChannels: [:], frenchHintThreshold: 0.8))
        let item = Item(source: .youtube, sourceID: "v", title: "Quelques traditions de Noël expliquées",
                        creator: "Radio-Canada Archives", creatorID: "UCrc")
        XCTAssertEqual(f.decide(item, inSubscriptions: true).verdict, .hide)
        XCTAssertEqual(f.decide(item, inSubscriptions: false).verdict, .keep)
    }

    func testQuebecTitleHint() {
        let (lang, _) = QuebecFilter.titleLanguage("L'esprit impressionniste de la maison et des jardins de Monet")
        XCTAssertEqual(lang, "fr")
        let (en, _) = QuebecFilter.titleLanguage("The Absolute Debacle of Person of the Century")
        XCTAssertEqual(en, "en")
    }

    func testLongFormPlaylistPrefix() {
        XCTAssertEqual(YouTubeAPI.longFormPlaylist(channelID: "UCabc123"), "UULFabc123")
    }

    func testDownloadsNeverYouTube() {
        XCTAssertFalse(Source.youtube.allowsDownload)
        XCTAssertTrue(Source.patreon.allowsDownload)
    }

    func testManifestRoundTrip() throws {
        let m = EngineManifest(approvedAt: Date(timeIntervalSince1970: 1_800_000_000), approvedBy: "test",
                               ytdlp: .init(version: "2026.11.23", asset: "yt-dlp_macos.zip",
                                            url: URL(string: "https://example.com/y.zip")!, sha256: "00"),
                               deno: .init(version: "v2.5.0", asset: "deno.zip", url: URL(string: "https://example.com/d.zip")!, sha256: nil),
                               youtube: .init(clientOrder: ["tv", "web_safari"]), notes: nil)
        let u = FileManager.default.temporaryDirectory.appendingPathComponent("m-\(UUID()).json")
        try m.write(to: u)
        XCTAssertEqual(try EngineManifest.load(u), m)
    }

    func testRepoPlaceholderManifestLoads() throws {
        let u = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent().appendingPathComponent("engine/approved.json")
        let m = try EngineManifest.load(u)
        if m.approvedBy == "placeholder" { XCTAssertFalse(m.isApproved, "a placeholder must never carry a hash") }
        else {
            XCTAssertTrue(m.isApproved, "an approval needs both hashes")
            XCTAssertFalse(m.deno.url.path.contains("latest"), "a hash only fits a fixed version")
        }
    }

    /// What the adapters and the screen see for each refusal, over the shared client.
    func testNetFailuresKeepTheirMeaning() async throws {
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [NetStub.self]
        let net = Net(configuration: config)
        func failure(_ host: String, _ path: String) async -> Net.Failure? {
            do { _ = try await net.get(URL(string: "https://\(host)/\(path)")!); return nil } catch { return error as? Net.Failure }
        }
        // A sign-out doesn't pause the site; a check does.
        var got = await failure("a.invalid", "401")
        XCTAssertEqual(got, .signedOut(host: "a.invalid"))
        got = await failure("a.invalid", "page")
        XCTAssertEqual(got, .challenge(host: "a.invalid"))
        got = await failure("a.invalid", "200")
        guard case .paused(host: "a.invalid", _)? = got else { return XCTFail("should be paused") }
        got = await failure("b.invalid", "429")
        XCTAssertEqual(got, .rateLimited(host: "b.invalid", retryAfter: 60))
        got = await failure("c.invalid", "400")
        XCTAssertEqual(got, .http(400, host: "c.invalid"))
        XCTAssertEqual(got?.errorDescription, "c.invalid answered 400")
        // Feeds: a page is just data, and "not modified" is an answer.
        let (_, r) = try await net.get(URL(string: "https://d.invalid/304")!, expectJSON: false)
        XCTAssertEqual(r.statusCode, 304)
    }
}

/// Answers with the status named by the path; `/page` is an HTML page.
private final class VimeoStub: URLProtocol {
    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func startLoading() {
        client?.urlProtocol(self, didReceive: HTTPURLResponse(url: request.url!, statusCode: 401, httpVersion: nil,
                                                              headerFields: ["Content-Type": "application/json"])!, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: Data("{}".utf8))
        client?.urlProtocolDidFinishLoading(self)
    }
    override func stopLoading() {}
}

final class VimeoTests: XCTestCase {
    private var vimeo: Vimeo {
        let c = URLSessionConfiguration.ephemeral; c.protocolClasses = [VimeoStub.self]
        return Vimeo(net: Net(configuration: c))
    }

    func testRefusedTokenIsNamed() async {
        do { _ = try await vimeo.accountName(token: "x"); XCTFail("should refuse") }
        catch Vimeo.Problem.badToken {} catch { XCTFail("\(error)") }
    }

    func testListsReadWrappedAndUnlistedVideos() throws {
        let j = try JSONValue.parse(Data(#"{"data":[{"clip":{"uri":"/videos/5","name":"A","duration":60,"user":{"name":"U"}}},{"uri":"/videos/6:ab12","name":"B"}]}"#.utf8))
        let items = Vimeo.items(j)
        XCTAssertEqual(items.map(\.sourceID), ["5", "6:ab12"])
        XCTAssertEqual(items[0].creator, "U")
        let u = try XCTUnwrap(Vimeo.embedURL("6:ab12", startAt: 42)?.absoluteString)
        XCTAssertTrue(u.hasPrefix("https://player.vimeo.com/video/6?h=ab12&"))
        XCTAssertTrue(u.hasSuffix("#t=42s"))
        for bad in ["", "../x", "6:a\"b", "6:a/b"] { XCTAssertNil(Vimeo.embedURL(bad), bad) }
    }

    func testSafariImportNeedsASignIn() {
        func line(_ d: String, _ n: String) -> String { [d, "TRUE", "/", "TRUE", "0", n, "x"].joined(separator: "\t") }
        XCTAssertTrue(YtDlp.isSignedInJar("# Netscape\n" + line("#HttpOnly_.youtube.com", "LOGIN_INFO")))
        XCTAssertFalse(YtDlp.isSignedInJar("# Netscape\n" + line(".youtube.com", "VISITOR_INFO1_LIVE")))
        XCTAssertFalse(YtDlp.isSignedInJar(""))
    }
}

final class MemberTests: XCTestCase {
    private func j(_ s: String) throws -> JSONValue { try JSONValue.parse(Data(s.utf8)) }

    func testPatreonListsOnlyMediaAdamCanOpen() throws {
        func post(_ id: Int, _ type: String, _ view: Bool) -> String {
            #"{"id":"\#(id)","attributes":{"title":"T","post_type":"\#(type)","current_user_can_view":\#(view),"published_at":"2026-12-01T10:00:00.000+00:00"}}"#
        }
        let list = try j("[\(post(1, "video_external_file", true)),\(post(2, "video_embed", false)),\(post(3, "text_only", true)),\(post(4, "podcast", true))]")
        let items = (list.array ?? []).compactMap { Patreon.item(from: $0, creator: "C") }
        XCTAssertEqual(items.map(\.sourceID), ["1", "4"])
        XCTAssertEqual(items.map(\.kind), [.video, .audio])
        XCTAssertNotNil(items[0].published)
        XCTAssertNil(Patreon.postURL("1/../x"))
    }

    func testPatreonMedia() throws {
        func media(_ a: String, _ inc: String = "[]") throws -> Patreon.Media { Patreon.media(try j(#"{"data":{"attributes":\#(a)},"included":\#(inc)}"#)) }
        XCTAssertEqual(try media(#"{"current_user_can_view":false,"post_file":{"url":"https://x.test/a.m3u8","duration":5}}"#), .locked)
        XCTAssertEqual(try media(#"{"post_file":{"url":"https://x.test/a.m3u8","duration":5}}"#), .stream(URL(string: "https://x.test/a.m3u8")!))
        XCTAssertEqual(try media(#"{"post_file":{"url":"https://x.test/a.jpg","width":5}}"#), .none)
        XCTAssertEqual(try media("{}", #"[{"type":"media","attributes":{"download_url":"https://x.test/a.mp3"}}]"#), .stream(URL(string: "https://x.test/a.mp3")!))
        XCTAssertEqual(try media(#"{"embed":{"url":"https://youtu.be/aqz-KE-bpKQ?t=3"}}"#), .youtube("aqz-KE-bpKQ"))
        XCTAssertEqual(try media(#"{"embed":{"url":"https://vimeo.com/123/ab12"}}"#), .vimeo("123:ab12"))
        XCTAssertEqual(try media(#"{"embed":{"url":"https://notyoutube.com/watch?v=aqz-KE-bpKQ"}}"#), .none)
    }

    func testPBSLists() throws {
        let show = #"{"slug":"nova","title":"NOVA","resource_type":"show"}"#
        let list = try j("""
        {"results":[{"content":{"slug":"universe-ajw9mx","title":"Universe","legacy_tp_media_id":1,"video_type":"full_length","duration":3204,
        "premiere_date":"2026-12-16T00:00:00-05:00","images":{"asset-mezzanine-16x9":"https://image.pbs.org/a.jpg"},"parent":{"season":{"show":\(show)}}}},
        {"content":{"slug":"clip-1","title":"Clip","legacy_tp_media_id":2,"video_type":"clip"}},
        {"content":{"slug":"../x","title":"Bad","legacy_tp_media_id":3}}]}
        """)
        XCTAssertEqual(PBS.videos(list).map(\.sourceID), ["universe-ajw9mx", "clip-1"])
        XCTAssertEqual(PBS.videos(list, fullOnly: true).map(\.creator), ["NOVA"])
        XCTAssertNotNil(PBS.videos(list)[0].published)
        XCTAssertEqual(PBS.shows(try j("[{\"content\":\(show)}]")), [PBS.Show(slug: "nova", title: "NOVA")])
        let id = "f72458fd-42e6-4878-b05b-2eac9e18ad97"
        XCTAssertEqual(PBS.newestSeason(#"\"ordinal\":2,\"item_type\":\"season\",\"cid\":\"00000000-0000-0000-0000-000000000000\" \"ordinal\":53,\"item_type\":\"season\",\"cid\":\""# + id), id)
        XCTAssertNil(PBS.episodesURL(show: "a/b", season: id))
    }

    func testSubstackPages() throws {
        XCTAssertNil(Substack.nextCursor(try j(#"{"nextCursor":null}"#)))
        XCTAssertEqual(Substack.nextCursor(try j(#"{"nextCursor":"a&b"}"#)), "a&b")
        XCTAssertEqual(Substack.subscriptionsURL(cursor: "a&b").absoluteString, "https://substack.com/api/v1/subscriptions/page_v2?cursor=a%26b")
    }

    func testSubstackHidesPaidPostsOnFreePlans() throws {
        let pubs = Substack.publications(try j(#"{"subscriptions":[{"publication_id":1,"membership_state":"subscribed"},{"publication_id":2,"membership_state":"free_signup"}],"publications":[{"id":1,"name":"P","subdomain":"p"},{"id":2,"name":"F","subdomain":"f"},{"id":3,"name":"Mine","subdomain":"m"},{"id":2,"name":"Bad","subdomain":"a.b/"}]}"#))
        XCTAssertEqual(pubs.map(\.paid), [true, false])
        let posts = try j(#"{"posts":[{"id":10,"title":"A","audience":"only_paid","podcast_url":"https://x.test/a"},{"id":11,"title":"B","audience":"everyone","podcast_url":"https://x.test/b","podcast_duration":60},{"id":12,"title":"Text","audience":"everyone"}]}"#)
        XCTAssertEqual(Substack.items(posts, from: pubs[0]).map(\.sourceID), ["10", "11"])
        XCTAssertEqual(Substack.items(posts, from: pubs[1]).map(\.sourceID), ["11"])
        XCTAssertNil(Substack.media(try j(#"{"post":{"video_upload_id":"../x","podcast_url":"http://x.test/a"}}"#)))
    }

    /// A feed address must never reach an item, which is cached on disk.
    func testPrivateFeedItemsCarryNoAddress() throws {
        let xml = "<rss><channel><title>Show</title><item><title>E</title><guid>https://feeds.test/SECRET/1</guid><link>https://feeds.test/SECRET</link><enclosure url=\"https://feeds.test/SECRET/1.mp3\" type=\"audio/mpeg\"/></item></channel></rss>"
        let items = PrivateFeeds.items(FeedParser.parse(Data(xml.utf8)))
        XCTAssertEqual(items.count, 1)
        XCTAssertFalse(String(decoding: try JSONEncoder().encode(items), as: UTF8.self).contains("SECRET"))
        XCTAssertNil(PrivateFeeds.link("http://feeds.test/x")); XCTAssertNil(PrivateFeeds.link("nonsense"))
    }
}

private final class NetStub: URLProtocol {
    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func startLoading() {
        let name = request.url!.lastPathComponent
        let headers = ["Content-Type": name == "page" ? "text/html" : "application/json", "Retry-After": "60"]
        let r = HTTPURLResponse(url: request.url!, statusCode: Int(name) ?? 200, httpVersion: nil, headerFields: headers)!
        client?.urlProtocol(self, didReceive: r, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: Data((name == "page" ? "<html></html>" : "{}").utf8))
        client?.urlProtocolDidFinishLoading(self)
    }
    override func stopLoading() {}
}
