import AdonisKit
import SwiftUI
import Observation
import PlazaCore

enum ViewMode: String, CaseIterable, Identifiable {
    case home = "Home", creators = "Creators", topics = "Topics", length = "By length", music = "Music"
    case random = "Random 10", tonight = "Tonight's bill", oneAtATime = "One at a time"
    var id: String { rawValue }
    var symbol: String {
        switch self {
        case .home: return "rectangle.grid.1x2"
        case .creators: return "person.2"
        case .topics: return "square.stack"
        case .length: return "square.grid.3x3.middle.filled"
        case .music: return "music.note"
        case .random: return "dice"
        case .tonight: return "ticket"
        case .oneAtATime: return "rectangle.portrait"
        }
    }
    var emoji: String? { self == .music ? "🎵" : nil }
    /// Browse views first, then the "pick for me" views after a divider.
    var isPicker: Bool { self == .random || self == .tonight || self == .oneAtATime }
}

@MainActor @Observable
final class AppModel {
    var mode: ViewMode = .home
    var playing: Item? { didSet { if playing == nil { videoShape = nil } } }
    /// Width ÷ height of the video on screen; the window takes this shape.
    var videoShape: Double?
    /// A source's own site on screen (PBS, Kanopy), and a page to open there instead of its first one.
    var site: Source?
    var sitePage: URL?
    /// The row of Home shown as a full page, and the card at its top, so coming back from a video finds the same place.
    var row: HomeRow?
    var rowSpot: String?
    func open(_ r: HomeRow) { rowSpot = nil; withAnimation(.easeInOut(duration: 0.25)) { row = r } }
    func closeRow() { withAnimation(.easeInOut(duration: 0.25)) { row = nil } }

    // Search: over everything already on this Mac, on every keystroke.
    var query = "" { didSet { if query != oldValue { search() } } }
    private(set) var results: [Item] = []
    private(set) var searching = false
    var searchSpot: String?
    /// Goes up when ⌘F asks for the field.
    var searchAsked = 0
    @ObservationIgnored private var index = SearchIndex()
    @ObservationIgnored private var indexing: Task<Void, Never>?
    private func search() {
        let on = !query.trimmingCharacters(in: .whitespaces).isEmpty
        searchSpot = nil
        results = on ? index.search(query) : []
        if searching != on { searching = on }
    }
    // Creators
    private(set) var creators: [Creator] = []
    var creatorOpen: String?
    var creatorSpot: String?
    private(set) var creatorLoading: String?
    private(set) var creatorNote: String?
    private(set) var choices = CreatorChoices()
    private(set) var choicesNote = "Reading…"
    @ObservationIgnored private var creatorCache = CreatorCache.load()
    @ObservationIgnored private var keyHome: [String: Creator] = [:]
    @ObservationIgnored private var watch: FolderWatch?
    @ObservationIgnored private let files: ChoiceFiles = {
        let d = UserDefaults.standard, id = d.string(forKey: "deviceID") ?? UUID().uuidString
        d.set(id, forKey: "deviceID")
        return ChoiceFiles(root: Paths.shared, device: id)
    }()

    func creator(of i: Item) -> Creator? {
        Creators.sources.contains(i.source) ? keyHome[choices.home(of: Creators.key(i.creator))] : nil
    }
    func open(_ c: Creator) {
        creatorSpot = nil; creatorNote = nil; query = ""
        withAnimation(.easeInOut(duration: 0.25)) { mode = .creators; creatorOpen = c.id }
    }
    /// Esc while the empty search field has the cursor: the same as Esc anywhere else.
    func goBack() { if mode == .creators { closeCreator() } else if mode == .home { closeRow() } }
    func closeCreator() { withAnimation(.easeInOut(duration: 0.25)) { creatorOpen = nil } }
    func addCreator(_ i: Item) {
        let id = choices.home(of: Creators.key(i.creator))
        if choices.hidden.contains(id) { decide(.hidden, id, "0") }
        decide(.added, id, "1")
    }

    /// Saves one decision for all his Macs and shows it at once.
    func decide(_ kind: CreatorChoices.Kind, _ id: String, _ value: String) {
        do {
            choices.apply(try files.write(kind, id, value, after: choices.clock))
            if kind == .joined, creatorOpen == id { creatorOpen = nil }
            reindex(after: 0)
        } catch { choicesNote = "Couldn't save: \(error.localizedDescription)" }
    }
    @ObservationIgnored private var topicsRead = false
    private func readChoices() {
        let files = files
        Task {
            let ((events, waiting), topics) = await Task.detached { (files.read(), TopicSort.load(root: files.root)) }.value
            let news = topics.filter { sorted[$0.key] != $0.value }
            if !news.isEmpty { sorted.merge(news) { _, n in n } }
            var new = CreatorChoices(events)
            if new.clock < choices.clock { new = choices }      // his newest decision isn't on disk yet
            choicesNote = waiting > 0 ? "\(waiting) not downloaded yet" : "Up to date · \(events.count)"
            if new != choices || !news.isEmpty { choices = new; reindex(after: 0) }
            topicsRead = waiting == 0           // a playlist he left out must be known before anything is sent
            if topicsRead { sortTopics() }
        }
    }
    private func startChoices() {
        readChoices()
        watch = FolderWatch(Paths.shared) { [weak self] in MainActor.assumeIsolated { self?.readChoices() } }
    }

    /// The latest 50 or so of one creator, at most hourly, only when their page is opened.
    func loadMore(_ c: Creator) async {
        if let p = creatorCache.pages[c.id], Date().timeIntervalSince(p.fetched) < 3600 { return }
        creatorLoading = c.id; defer { if creatorLoading == c.id { creatorLoading = nil } }
        let (items, failed) = await CreatorCache.fetch(c)
        if creatorOpen == c.id { creatorNote = failed.isEmpty ? nil : failed.map(\.displayName).joined(separator: " and ") + " didn't load more" }
        guard !items.isEmpty else { return }
        // A platform that failed keeps what was loaded before, and is asked again next time.
        let kept = creatorCache.pages[c.id]?.items.filter { failed.contains($0.source) } ?? []
        creatorCache.pages[c.id] = .init(fetched: failed.isEmpty ? Date() : .distantPast, items: items + kept)
        creatorCache.save()
        reindex(after: 0)
    }
    /// Pictures of channels he doesn't follow, once each.
    func loadCreatorPictures() async {
        defer { Task { await findFaces() } }
        let ids = creators.filter { $0.picture == nil }.flatMap { $0.channelIDs.prefix(1) }
        guard !ids.isEmpty, LiveLibrary.isConnected, let found = try? await YouTubeAPI().channelPictures(ids), !found.isEmpty else { return }
        creatorCache.pictures.merge(found) { _, n in n }
        creatorCache.save()
        reindex(after: 0)
    }

    /// Faces for creators whose platforms gave no picture.
    private(set) var faces: [String: URL] = [:]
    @ObservationIgnored private var looked: Set<String> = []
    private func findFaces() async {
        for c in creators where c.picture == nil && looked.insert(c.id).inserted {
            if let u = await Task.detached(priority: .utility, operation: { await Faces.picture(for: c) }).value { faces[c.id] = u }
            if Task.isCancelled { return }
        }
    }

    // Topics
    private(set) var topicPages: [String: TopicSort.Page] = [:]
    var topic = UserDefaults.standard.string(forKey: "topic") ?? "3dprinting" { didSet { UserDefaults.standard.set(topic, forKey: "topic") } }
    var topicSpot: String?
    private(set) var sorting = false
    private(set) var topicNote: String?
    private(set) var toSort = 0
    var sortOn: Bool = UserDefaults.standard.object(forKey: "sortTopics") as? Bool ?? true {
        didSet { UserDefaults.standard.set(sortOn, forKey: "sortTopics"); if sortOn { sortTopics(now: true) } else { topicNote = nil } }
    }
    var sortModel = ModelChoices.known(UserDefaults.standard.string(forKey: "sortModel")) { didSet { UserDefaults.standard.set(sortModel, forKey: "sortModel") } }
    var sortEffort = UserDefaults.standard.string(forKey: "sortEffort") ?? ModelChoices.effort { didSet { UserDefaults.standard.set(sortEffort, forKey: "sortEffort") } }
    /// Questions asked this month on this Mac: (month, count).
    private(set) var asked = UserDefaults.standard.dictionary(forKey: "modelCalls") as? [String: Int] ?? [:]
    var askedThisMonth: Int { asked[Self.day(7)] ?? 0 }
    private static func day(_ n: Int) -> String { String(Date().ISO8601Format().prefix(n)) }
    private func countCall() {
        let keep = [Self.day(7), Self.day(10)]
        asked = asked.filter { keep.contains($0.key) }
        for k in keep { asked[k, default: 0] += 1 }
        UserDefaults.standard.set(asked, forKey: "modelCalls")
    }
    var sortedCount: Int { sorted.count }
    @ObservationIgnored private var sorted: [String: [String]] = [:]
    @ObservationIgnored private var waiting: [Item] = []
    @ObservationIgnored private var nextSort = Date.distantPast

    func showTopic(_ id: String) { topicSpot = nil; topic = id }
    var topicPlaylists: [String] { pools.map(\.title).filter { !isMusic($0) && $0 != "Watch later" }.sorted { $0.localizedStandardCompare($1) == .orderedAscending } }
    var leftOut: [String] { topicPlaylists.filter(choices.leftOut.contains) }
    func openPlaylist(_ title: String) { mode = .home; open(.playlist(title)) }
    func topics(of i: Item) -> [String] { Topic.all.map(\.id).filter { t in topicPages[t].map { $0.new.contains(i) || $0.saved.contains(i) } ?? false } }
    func setTopics(_ i: Item, _ t: [String]) { decide(.topic, TopicSort.key(i), t.isEmpty ? "-" : t.joined(separator: ",")) }
    func creatorTopics(of i: Item) -> [String] { choices.creatorTopics[choices.home(of: Creators.key(i.creator))] ?? [] }
    func setCreatorTopics(_ i: Item, _ t: [String]?) {
        decide(.creatorTopic, choices.home(of: Creators.key(i.creator)), t.map { $0.isEmpty ? "" : $0.joined(separator: ",") } ?? "")
    }

    /// Asks the model about what has no topic yet: 120 at a time, three questions at once, 80 questions a day at most.
    func sortTopics(now: Bool = false) {
        guard sortOn, topicsRead, !sorting, !waiting.isEmpty, now || Date() >= nextSort else { return }
        let batches = stride(from: 0, to: waiting.count, by: 120).map { Array(waiting[$0..<min($0 + 120, waiting.count)]) }
            .prefix(max(0, 80 - (asked[Self.day(10)] ?? 0)))
        guard !batches.isEmpty else { topicNote = "\(waiting.count) left for tomorrow"; return }
        sorting = true; topicNote = "Sorting \(waiting.count)"
        nextSort = Date().addingTimeInterval(600)
        sortQueue = Array(batches); sortProblem = nil
        Task {
            async let a: Void = sortWorker()
            async let b: Void = sortWorker()
            async let c: Void = sortWorker()
            _ = await (a, b, c)
            sorting = false
            topicNote = sortProblem
            if sortProblem != nil { nextSort = Date().addingTimeInterval(1800) }
            reindex(after: 0)
        }
    }
    @ObservationIgnored private var sortQueue: [[Item]] = []
    @ObservationIgnored private var sortProblem: String?
    private func sortWorker() async {
        while sortProblem == nil, sortOn, !sortQueue.isEmpty {
            let b = sortQueue.removeFirst()
            countCall()
            do {
                let t = TopicSort.parse(try await ModelRunner.ask(TopicSort.prompt(b), schema: TopicSort.schema, model: sortModel, effort: sortEffort), b)
                guard !t.isEmpty else { throw ModelRunner.Problem.failed("Unreadable answer") }
                sorted.merge(t) { _, n in n }
                try TopicSort.save(t, root: files.root, device: files.device)
                reindex(after: 0)
            } catch {
                sortProblem = Redact.text(error.localizedDescription)
                AppLog.error("topics", "Sorting failed: \(sortProblem!)")
            }
        }
    }

    /// Rebuilds the search index, the creators and the topics off the main thread, a moment after a list changed.
    private func reindex(after ms: Int = 100) {
        indexing?.cancel()
        indexing = Task {
            if ms > 0 { try? await Task.sleep(for: .milliseconds(ms)) }
            guard !Task.isCancelled else { return }
            let all = subscriptions + moreUploads + savedForLater + allWatchLater + vimeoFeed + Source.allCases.flatMap { members[$0]?.items ?? [] }
                + allPools.flatMap(\.items) + spots.values.map(\.item)
            let pages = creatorCache.pages.mapValues(\.items), choices = choices
            let lists = pools.map { (items: $0.items, music: isMusic($0.title)) }
            let posts = subscriptions + moreUploads + [Source.patreon, .substack, .podcasts].flatMap { members[$0]?.items ?? [] }
            let followed = channels.map { Creators.Followed(name: $0.title, channelID: $0.id, picture: $0.picture) }
            let pictures = members.values.reduce(into: creatorCache.pictures) { $0.merge($1.pictures ?? [:]) { a, _ in a } }
            let fresh = posts + (members[.pbs]?.items ?? []) + vimeoFeed + pages.values.flatMap { $0 }
            let mine = pools.filter { !isMusic($0.title) && $0.title != "Watch later" }.map { (title: $0.title, items: $0.items) }, sorted = sorted
            let (new, people, shelves) = await Task.detached(priority: .userInitiated) {
                (SearchIndex(all + pages.values.flatMap { $0 }),
                 Creators.build(followed: followed, posts: posts, playlists: lists, more: pages, pictures: pictures, choices: choices),
                 TopicSort.shelves(new: fresh, playlists: mine, sorted: sorted, choices: choices))
            }.value
            guard !Task.isCancelled else { return }
            if people != creators {
                keyHome = Dictionary(people.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
                withAnimation(.easeInOut(duration: 0.25)) { creators = people }
            }
            if shelves.pages != topicPages { topicPages = shelves.pages }
            waiting = shelves.waiting; toSort = waiting.count
            if sorting { topicNote = "Sorting \(toSort)" }
            if topicsRead, isLive || !members.isEmpty { sortTopics() }
            index = new
            if searching { results = new.search(query) }
        }
    }

    // Toggles (persisted)
    var greyscale: Bool = UserDefaults.standard.bool(forKey: "greyscale") {
        didSet { UserDefaults.standard.set(greyscale, forKey: "greyscale") }
    }
    /// true = Québec content shows in Subscriptions (default); false = hidden there (never in playlists).
    var quebecShown: Bool = UserDefaults.standard.object(forKey: "quebecShown") as? Bool ?? true {
        didSet { UserDefaults.standard.set(quebecShown, forKey: "quebecShown") }
    }
    /// One volume for every source, 0–1 on the fader. Remembered; mute isn't, so Plaza never opens silent by surprise.
    var volume: Double = UserDefaults.standard.object(forKey: "volume") as? Double ?? 1 {
        didSet { UserDefaults.standard.set(volume, forKey: "volume") }
    }
    var muted = false
    /// What the players get. Squared, because ears hear loudness that way: half the fader sounds like half.
    var gain: Double { muted ? 0 : volume * volume }
    func setVolume(_ v: Double) { volume = min(1, max(0, v)); muted = false }
    var cardWidth: Double = UserDefaults.standard.object(forKey: "cardWidth") as? Double ?? 230 {
        didSet { UserDefaults.standard.set(cardWidth, forKey: "cardWidth") }
    }

    // Triage of "New since last open"
    var dismissed: Set<String> = []
    var savedForLater: [Item] = []
    var watched: Set<String> = []

    // Library: live YouTube when connected (cached in library.json), demo items otherwise.
    var subscriptions: [Item] = DemoLibrary.subscriptions { didSet { reindex() } }
    var watchLater: [Item] = DemoLibrary.watchLater { didSet { reindex() } }
    var channels: [YouTubeAPI.Channel] = []
    var moreUploads: [Item] = []
    var randomTen: [Item] = DemoLibrary.randomTen
    var pools: [LibrarySnapshot.Pool] = [] { didSet { reindex() } }
    var isLive = false
    var refreshing = false
    var lastFetched: Date?
    var libraryNote = ""
    /// Playlists Random 10 never picks from (right-click → Ignore).
    var ignoredPlaylists: Set<String> = Set(UserDefaults.standard.stringArray(forKey: "ignoredPlaylists") ?? []) {
        didSet { UserDefaults.standard.set(Array(ignoredPlaylists), forKey: "ignoredPlaylists") }
    }

    /// Playlists added to or taken out of the Music view by hand; the rest go by name.
    var musicChoice: [String: Bool] = UserDefaults.standard.dictionary(forKey: "musicChoice") as? [String: Bool] ?? [:] {
        didSet { UserDefaults.standard.set(musicChoice, forKey: "musicChoice"); reindex() }
    }
    func isMusic(_ title: String) -> Bool { musicChoice[title] ?? MusicPlaylists.isMusic(title) }
    var musicPools: [LibrarySnapshot.Pool] {
        let byTitle = Dictionary(pools.filter { isMusic($0.title) }.map { ($0.title, $0) }, uniquingKeysWith: { a, _ in a })
        return MusicPlaylists.sorted(Array(byTitle.keys)).compactMap { byTitle[$0] }
    }
    private var allMusic: [Item] {
        var seen = Set<String>()
        return musicPools.flatMap(\.items).filter { seen.insert($0.id).inserted }
    }
    var musicCount: Int { allMusic.count }
    /// Something not played since Plaza opened, while there is any.
    func playRandomMusic() {
        let all = allMusic
        guard let i = all.filter({ !watched.contains($0.id) }).randomElement() ?? all.randomElement() else { return }
        play(i, in: [i] + all.filter { $0 != i }.shuffled())        // Next is another random one
    }

    /// Previous launch time: uploads newer than this are "new since last open".
    let previousOpen: Date? = UserDefaults.standard.object(forKey: "lastOpen") as? Date

    /// Why the last YouTube refresh failed; nil once one works. Settings → Accounts shows it.
    var youtubeError: String?
    /// Why Watch Later is out of date, in a few words.
    var watchLaterProblem: String?

    // Vimeo: its own small cache, so either service can fail without touching the other's shelf.
    var vimeo: VimeoSnapshot? = VimeoLibrary.loadCache() { didSet { reindex() } }
    var vimeoError: String?
    private var vimeoRefreshing = false
    var vimeoFeed: [Item] { vimeo?.feed ?? [] }

    // Patreon, Substack, PBS, Podcasts and Kanopy, each with its own cache and its own error.
    var members: [Source: MemberSnapshot] = MemberLibrary.loadCaches() { didSet { reindex() } }
    var memberErrors: [Source: String] = [:]
    private var memberBusy: Set<Source> = []

    var allWatchLater: [Item] { watchLater + (vimeo?.watchLater ?? []) }
    /// What Random 10 draws from: YouTube playlists plus Vimeo's likes and Watch Later.
    private var allPools: [LibrarySnapshot.Pool] { pools + (vimeo?.pools ?? []) }

    // Resume
    var spots: [String: PlaybackSpot] = Positions.load()

    init() {
        UserDefaults.standard.set(Date(), forKey: "lastOpen")
        if let snap = LiveLibrary.loadCache() { apply(snap) }
        reindex()
        startChoices()
        Task { await refresh() }
    }

    func apply(_ snap: LibrarySnapshot) {
        var a = Set<String>(), b = Set<String>()
        subscriptions = snap.subscriptions.filter { a.insert($0.id).inserted }
        watchLater = snap.watchLater.filter { b.insert($0.id).inserted }
        channels = snap.channels ?? []; moreUploads = snap.more ?? []
        pools = snap.pools
        watchLaterProblem = snap.watchLaterProblem
        lastFetched = snap.fetched
        isLive = true
        pickRandomTen()
    }

    /// Refreshes from YouTube if connected and the cache is older than 30 min (or forced).
    func refresh(force: Bool = false) async {
        async let v: Void = refreshVimeo(force: force)
        async let p: Void = refreshMember(.patreon, force: force)
        async let s: Void = refreshMember(.substack, force: force)
        async let c: Void = refreshMember(.podcasts, force: force)
        async let b: Void = refreshMember(.pbs, force: force)
        async let k: Void = refreshMember(.kanopy, force: force)
        await refreshYouTube(force: force)
        _ = await (v, p, s, c, b, k)
    }

    func refreshVimeo(force: Bool = false) async {
        guard Secrets.get(.vimeoToken) != nil, !vimeoRefreshing else { return }
        if !force, let f = vimeo?.fetched, Date().timeIntervalSince(f) < 1800 { return }
        vimeoRefreshing = true; defer { vimeoRefreshing = false }
        do {
            let snap = try await VimeoLibrary.fetch(previous: vimeo)
            // Removed in Settings while this was running: don't bring it back.
            guard Secrets.get(.vimeoToken) != nil else { return }
            VimeoLibrary.save(snap)
            withAnimation(.easeInOut(duration: 0.4)) { vimeo = snap }
            vimeoError = snap.problem
        } catch { vimeoError = Redact.text(error.localizedDescription) }
    }

    /// At most hourly (audit: feeds and Substack watch for frequent polling); Kanopy every 6 hours. Podcasts is a file on this Mac.
    func refreshMember(_ s: Source, force: Bool = false, olderThan: TimeInterval? = nil) async {
        guard MemberLibrary.isConnected(s), !memberBusy.contains(s) else { return }
        if !force, let f = members[s]?.fetched, Date().timeIntervalSince(f) < (olderThan ?? (s == .podcasts ? 60 : s == .kanopy ? 6 * 3600 : 3600)) { return }
        memberBusy.insert(s); defer { memberBusy.remove(s) }
        do {
            let snap = try await MemberLibrary.fetch(s, old: members[s])
            guard MemberLibrary.isConnected(s) else { return }      // signed out meanwhile
            MemberLibrary.save(snap, s)
            withAnimation(.easeInOut(duration: 0.4)) { members[s] = snap }
            memberErrors[s] = snap.problem
        } catch { memberErrors[s] = Redact.text(error.localizedDescription) }
    }

    func forgetMember(_ s: Source) {
        MemberLibrary.clearCache(s)
        withAnimation { members[s] = nil }
        memberErrors[s] = nil
    }

    func forgetVimeo() {
        Secrets.remove(.vimeoToken)
        VimeoLibrary.clearCache()
        withAnimation { vimeo = nil }
        vimeoError = nil
    }

    func refreshYouTube(force: Bool = false) async {
        guard LiveLibrary.isConnected, !refreshing else { return }
        if !force, let f = lastFetched, Date().timeIntervalSince(f) < 1800 { return }
        refreshing = true; defer { refreshing = false }
        do {
            let snap = try await LiveLibrary.fetch(previous: LiveLibrary.loadCache()) { msg in Task { @MainActor in self.libraryNote = msg } }
            LiveLibrary.save(snap)
            withAnimation(.easeInOut(duration: 0.4)) { apply(snap) }
            libraryNote = ""
            youtubeError = nil
        } catch {
            youtubeError = Redact.text(error.localizedDescription)
            libraryNote = "YouTube refresh failed: \(Redact.text(error.localizedDescription))"
        }
    }

    /// One random item from each of ten random playlists (Random 10 rule), skipping ignored ones.
    func pickRandomTen() {
        let usable = allPools.filter { !ignoredPlaylists.contains($0.title) && !$0.items.isEmpty }.shuffled()
        let picks = usable.prefix(10).compactMap { $0.items.randomElement() }
        if !picks.isEmpty { randomTen = picks }
    }

    func reroll(_ item: Item) {
        guard let i = randomTen.firstIndex(of: item) else { return }
        let used = Set(randomTen.compactMap { $0.playlists.first })
        let candidates = allPools.filter { !ignoredPlaylists.contains($0.title) && (!used.contains($0.title) || $0.title == item.playlists.first) }
        if let p = candidates.randomElement(), let pick = p.items.randomElement() { randomTen[i] = pick }
    }

    func ignorePlaylist(_ title: String) {
        ignoredPlaylists.insert(title)
        if let i = randomTen.firstIndex(where: { $0.playlists.first == title }) { reroll(randomTen[i]) }
    }

    // Resume
    func record(_ item: Item, position: Double, duration: Double) {
        guard duration > 0 else { return }
        if position > duration - 45 { spots[item.id] = nil }           // finished
        else if position > 20 { spots[item.id] = PlaybackSpot(item: item, position: position, duration: duration, updated: Date()) }
        Positions.save(spots)
    }
    func resumePoint(_ item: Item) -> Double? { spots[item.id]?.position }
    var continueSpot: PlaybackSpot? { spots.values.max { $0.updated < $1.updated } }

    private let quebecNames: Set<String> = ["Radio-Canada Archives", "Radio-Canada Info", "Télé-Québec", "Noovo Info", "TVA Nouvelles"]

    func isQuebecFrench(_ i: Item) -> Bool {
        if quebecNames.contains(i.creator) { return true }
        if let l = i.language { return l.hasPrefix("fr") }
        let (lang, conf) = QuebecFilter.titleLanguage(i.title)
        return lang == "fr" && conf >= 0.8
    }

    /// Subscriptions after the Québec toggle (playlists are never filtered).
    var visibleSubscriptions: [Item] {
        quebecShown ? subscriptions : subscriptions.filter { !isQuebecFrench($0) }
    }
    var hiddenQuebecCount: Int { subscriptions.filter(isQuebecFrench).count }

    /// The newest uploads not yet triaged (top strip).
    var newSinceLastOpen: [Item] {
        let fresh = visibleSubscriptions.filter { !dismissed.contains($0.id) && !watched.contains($0.id) && !savedForLater.contains($0) }
        if isLive, let since = previousOpen {
            return Array(fresh.filter { ($0.published ?? .distantPast) > since }.prefix(12))
        }
        return Array(fresh.prefix(6))
    }

    func dismiss(_ i: Item) { withAnimation(.spring(duration: 0.35)) { _ = dismissed.insert(i.id) } }
    func saveForLater(_ i: Item) {
        withAnimation(.spring(duration: 0.35)) {
            if !savedForLater.contains(i) { savedForLater.insert(i, at: 0) }
        }
    }
    /// The row or playlist the current item was started from, for the back and next buttons.
    private var queue: [Item] = []
    private var queueIndex = 0
    /// A Kanopy film has no neighbours: Next would lead to another ticket.
    func play(_ i: Item, in list: [Item] = []) {
        let lists = [list, subscriptions, allWatchLater] + pools.map(\.items) + Source.allCases.filter { $0 != .kanopy }.compactMap { members[$0]?.items }
        queue = lists.first { $0.contains(i) } ?? [i]
        queueIndex = queue.firstIndex(of: i) ?? 0
        watched.insert(i.id); playing = i
    }
    func neighbour(_ by: Int) -> Item? { queue.indices.contains(queueIndex + by) ? queue[queueIndex + by] : nil }
    func step(_ by: Int) {
        guard let i = neighbour(by) else { return }
        queueIndex += by
        watched.insert(i.id); playing = i
    }

    func rerollAll() { withAnimation(.spring(duration: 0.5)) { if pools.isEmpty { randomTen.shuffle() } else { pickRandomTen() } } }
}
