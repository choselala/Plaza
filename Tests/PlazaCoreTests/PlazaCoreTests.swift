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
        XCTAssertNil(m.ytdlp.sha256, "the repo placeholder must never carry an unverified hash")
    }
}
