import AdonisKit
import AppKit
import PlazaCore
import SwiftUI
import UniformTypeIdentifiers

/// The house Settings window (the `mac-settings-layout` skill): General · Library · Player · Accounts · Advanced · Updates.
/// There is no Shared Keys File section on purpose: Plaza's tokens never go to iCloud, each Mac keeps its own.
struct SettingsView: View {
    @Environment(AppModel.self) private var model
    @AppStorage("settingsTab") private var tab = "general"
    @State private var accounts = AccountsModel()

    var body: some View {
        TabView(selection: $tab) {
            GeneralSettings().tag("general").tabItem { Label("General", systemImage: "gearshape") }
            LibrarySettings().tag("library").tabItem { Label("Library", systemImage: "rectangle.stack") }
            PlayerSettings().tag("player").tabItem { Label("Player", systemImage: "play.rectangle") }
            AccountSettings(accounts: accounts).tag("accounts").tabItem {
                Label("Accounts", systemImage: accountsTabSymbol(accounts.worst(model)))
            }
            AdvancedSettings().tag("advanced").tabItem { Label("Advanced", systemImage: "wrench.and.screwdriver") }
            Form { PlazaUpdatesSection() }.formStyle(.grouped)
                .tag("updates").tabItem { Label("Updates", systemImage: "arrow.triangle.2.circlepath") }
        }
        .frame(width: 620, height: 560)
        .onAppear { accounts.reload() }
    }
}

private func foot(_ s: String) -> some View { Text(s).font(.caption).foregroundStyle(.secondary) }

private func ago(_ d: Date?) -> String {
    guard let d else { return "Not yet" }
    return Date().timeIntervalSince(d) < 60 ? "Just now" : d.formatted(.relative(presentation: .named))
}

// MARK: General

private struct GeneralSettings: View {
    @Environment(AppModel.self) private var model
    var body: some View {
        @Bindable var model = model
        Form {
            Section {
                Toggle("Black-and-white thumbnails", isOn: $model.greyscale)
                    .help("Colour fades in while the pointer is over a thumbnail.")
                LabeledContent("Card size") {
                    HStack {
                        Image(systemName: "rectangle.grid.3x2").foregroundStyle(.secondary)
                        Slider(value: $model.cardWidth, in: 170...360).frame(width: 200).labelsHidden()
                        Image(systemName: "rectangle.grid.1x2").foregroundStyle(.secondary)
                    }
                }
            } header: { Text("Appearance") }
            Section {
                Toggle("Show Québec content", isOn: $model.quebecShown)
            } header: { Text("Subscriptions") } footer: {
                foot("Only affects Subscriptions, never your playlists.")
            }
        }
        .formStyle(.grouped)
    }
}

// MARK: Library

private struct LibrarySettings: View {
    @Environment(AppModel.self) private var model
    @State private var busy = false
    var body: some View {
        Form {
            Section {
                LabeledContent("YouTube", value: ago(model.lastFetched))
                LabeledContent("Vimeo", value: ago(model.vimeo?.fetched))
                ForEach(MemberLibrary.sources, id: \.self) { LabeledContent($0.displayName, value: ago(model.members[$0]?.fetched)) }
                HStack {
                    Button("Refresh Now") { busy = true; Task { await model.refresh(force: true); busy = false } }
                        .disabled(busy || model.refreshing)
                    if busy || model.refreshing { ProgressView().controlSize(.small) }
                    Spacer()
                }
            } header: { Text("Last Refreshed") } footer: { foot("Refreshes when Plaza opens, at most every 30 to 60 minutes.") }
            Section {
                if model.ignoredPlaylists.isEmpty {
                    Text("None").foregroundStyle(.secondary)
                } else {
                    ForEach(model.ignoredPlaylists.sorted(), id: \.self) { p in
                        LabeledContent(p) { Button("Restore") { model.ignoredPlaylists.remove(p) } }
                    }
                }
            } header: { Text("Ignored Playlists") } footer: { foot("Random 10 skips these. Right-click a disc to add one.") }
        }
        .formStyle(.grouped)
    }
}

// MARK: Player

private struct PlayerSettings: View {
    var body: some View {
        Form {
            Section {
                ForEach(SkipSettings.all, id: \.id) { SkipToggle(id: $0.id, title: $0.title) }
            } header: { Text("Skip on YouTube") } footer: {
                HStack(spacing: 4) {
                    foot("Applies to the next video. Skip times from")
                    Link("SponsorBlock", destination: URL(string: "https://sponsor.ajay.app")!).font(.caption)
                    foot("(CC BY-NC-SA 4.0).")
                }
            }
        }
        .formStyle(.grouped)
    }
}

private struct SkipToggle: View {
    let title: String
    @AppStorage private var on: Bool
    init(id: String, title: String) {
        self.title = title
        _on = AppStorage(wrappedValue: true, SkipSettings.key(id))
    }
    var body: some View { Toggle(title, isOn: $on) }
}

// MARK: Accounts

@MainActor @Observable
final class AccountsModel {
    // Read from the Keychain when the window opens, not on every redraw.
    private(set) var hasGoogle = false
    private(set) var hasJar = false
    private(set) var hasVimeo = false
    private(set) var youtubeBusy = ""
    private(set) var vimeoBusy = false
    private(set) var youtubeNote = ""
    private(set) var vimeoNote = ""
    private(set) var needsDiskAccess = false
    private(set) var hasEngine = true
    private(set) var connected: Set<Source> = []
    private(set) var feeds: [String] = []
    private(set) var memberBusy: Set<Source> = []
    private(set) var memberNote: [Source: String] = [:]
    var vimeoName: String { UserDefaults.standard.string(forKey: "vimeoName") ?? "" }
    var hasGoogleClient: Bool { FileManager.default.fileExists(atPath: Paths.googleOAuthClient.path) }

    func reload() {
        hasGoogle = Secrets.get(.googleRefresh) != nil
        hasJar = FileManager.default.fileExists(atPath: YtDlp.youtubeJar.path)
        hasVimeo = Secrets.get(.vimeoToken) != nil
        connected = Set([Source.patreon, .substack, .pbs, .supercast].filter { MemberLibrary.isConnected($0) || SiteSession.of($0)?.isConnected == true })
        feeds = PrivateFeeds.saved
        Task { hasEngine = (try? await EngineManager.shared.installed()) != nil }
    }

    func worst(_ m: AppModel) -> Health {
        ([youtube(m).0, vimeo(m).0] + [Source.patreon, .substack, .pbs, .supercast].map { member($0, m).0 }).max() ?? .off
    }

    // MARK: Patreon, Substack, PBS, Supercast

    func member(_ s: Source, _ m: AppModel) -> (Health, String) {
        if memberBusy.contains(s) { return (.off, "Loading…") }
        guard connected.contains(s) else { return (.off, "Not connected") }
        if s == .pbs { return (.ok, "Signed in") }
        if m.memberErrors[s] != nil { return (m.members[s]?.problem == nil ? .bad : .warn, "Needs a look") }
        guard let snap = m.members[s] else { return (.warn, "Connected · not loaded yet") }
        let who = UserDefaults.standard.string(forKey: "memberName.\(s.rawValue)") ?? ""
        return (.ok, (who.isEmpty ? "Connected" : "Connected as \(who)") + " · \(snap.items.count) items")
    }

    /// Asks the site whether Adam is signed in now: nil for yes, else the reason. On yes, loads his lists in the background.
    func confirmSignIn(_ s: Source, _ m: AppModel) async -> String? {
        do {
            let name = try await MemberLibrary.confirm(s)
            UserDefaults.standard.set(name, forKey: "memberName.\(s.rawValue)")
            SiteSession.of(s)?.isConnected = true
            memberNote[s] = nil
            reload()
            if s != .pbs { Task { await load(s, m) } }
            return nil
        } catch SiteSession.Problem.signedOut { return "Not signed in yet" }
        catch { return Redact.text(error.localizedDescription) }
    }

    func load(_ s: Source, _ m: AppModel) async {
        memberBusy.insert(s); defer { memberBusy.remove(s) }
        await m.refreshMember(s, force: true)
        if let snap = m.members[s], m.memberErrors[s] == nil {
            memberNote[s] = "\(snap.items.count) videos and episodes from \(snap.creators) \(s == .supercast ? "feeds" : s == .substack ? "publications" : "creators")"
        } else { memberNote[s] = nil }
    }

    func signOut(_ s: Source, _ m: AppModel) async {
        await SiteSession.of(s)?.signOut()
        UserDefaults.standard.removeObject(forKey: "memberName.\(s.rawValue)")
        m.forgetMember(s)
        memberNote[s] = "Signed out on this Mac"
        reload()
    }

    /// Saves a feed link only once it has opened as a podcast feed.
    func addFeed(_ link: String, _ m: AppModel) async -> Bool {
        memberBusy.insert(.supercast)
        do {
            guard !feeds.contains(link) else { throw PrivateFeeds.Problem.notALink }
            _ = try await PrivateFeeds.fetch(link)
            guard PrivateFeeds.save(PrivateFeeds.saved + [link]) else { memberBusy.remove(.supercast); memberNote[.supercast] = "The Keychain didn't save it"; return false }
        } catch {
            memberBusy.remove(.supercast)
            memberNote[.supercast] = feeds.contains(link) ? "That feed is already here" : Redact.text(error.localizedDescription)
            return false
        }
        reload()
        await load(.supercast, m)
        return true
    }

    func removeFeeds(_ m: AppModel) {
        Secrets.remove(.supercastFeed)
        m.forgetMember(.supercast)
        memberNote[.supercast] = "Feeds removed"
        reload()
    }

    // MARK: YouTube's two one-time pieces

    func installEngine() async {
        youtubeBusy = "Installing engine…"; youtubeNote = ""
        defer { youtubeBusy = ""; reload() }
        do {
            let i = try await EngineManager.shared.installApproved(bundled: Bundle.main.url(forResource: "approved", withExtension: "json"))
            hasEngine = true
            youtubeNote = "Engine \(i.ytdlpVersion) installed"
        } catch { youtubeNote = Redact.text(error.localizedDescription) }
    }

    /// Copies the Google file Adam picks into Plaza's data folder, readable by him only.
    func chooseGoogleFile() {
        let p = NSOpenPanel()
        p.allowedContentTypes = [.json]
        p.message = "Choose google-oauth.json"
        guard p.runModal() == .OK, let u = p.url else { return }
        do {
            let d = try Data(contentsOf: u)
            guard let j = try? JSONValue.parse(d), (j["installed"] ?? j["web"])?["client_id"]?.string != nil else {
                youtubeNote = "That isn't Google's client file"; return
            }
            try Paths.ensure(Paths.support)
            try d.write(to: Paths.googleOAuthClient, options: .atomic)
            try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: Paths.googleOAuthClient.path)
            youtubeNote = "Google file added. Connect Google next"
        } catch { youtubeNote = Redact.text(error.localizedDescription) }
        reload()
    }

    func youtube(_ m: AppModel) -> (Health, String) {
        if !youtubeBusy.isEmpty { return (.off, youtubeBusy) }
        guard hasGoogle else { return (.off, "Not connected") }
        if m.youtubeError != nil { return (.bad, "Refresh failed") }
        guard hasJar else { return (.warn, "Connected · no Watch Later") }
        let n = m.isLive ? m.watchLater.count : 0
        // The list is read up to 400 videos.
        return n == 0 ? (.warn, "Connected · Watch Later empty") : (.ok, "Connected · \(n)\(n >= 400 ? "+" : "") in Watch Later")
    }

    func vimeo(_ m: AppModel) -> (Health, String) {
        if vimeoBusy { return (.off, "Checking…") }
        guard hasVimeo else { return (.off, "Not connected") }
        if m.vimeoError != nil { return (m.vimeo?.problem == nil ? .bad : .warn, "Needs a look") }
        return (.ok, vimeoName.isEmpty ? "Connected" : "Connected as \(vimeoName)")
    }

    func connectGoogle(_ m: AppModel) async {
        youtubeBusy = "Waiting for Google…"; youtubeNote = ""
        defer { youtubeBusy = ""; reload() }
        do {
            try await YouTubeAPI().connect(log: { _ in })
            reload()
            youtubeBusy = "Refreshing…"
            await m.refreshYouTube(force: true)
        } catch { youtubeNote = Redact.text(error.localizedDescription) }
    }

    func importSafari(_ m: AppModel) async {
        youtubeBusy = "Reading Safari…"; youtubeNote = ""; needsDiskAccess = false
        defer { youtubeBusy = ""; reload() }
        do {
            try await YtDlp.current().importSafariCookies(to: YtDlp.youtubeJar)
            youtubeNote = "Imported from Safari"
            youtubeBusy = "Refreshing…"
            await m.refreshYouTube(force: true)
        } catch {
            needsDiskAccess = (error as? YtDlp.ImportProblem) == .notReadable
            youtubeNote = Redact.text(error.localizedDescription)
        }
    }

    /// Saves a pasted token only once Vimeo has accepted it.
    func connectVimeo(_ token: String, _ m: AppModel) async -> Bool {
        vimeoBusy = true; vimeoNote = ""
        defer { vimeoBusy = false; reload() }
        do {
            let name = try await Vimeo().accountName(token: token)
            guard Secrets.set(token, for: .vimeoToken) else { vimeoNote = "The Keychain didn't save it"; return false }
            UserDefaults.standard.set(name, forKey: "vimeoName")
            await m.refreshVimeo(force: true)
            vimeoNote = m.vimeoError == nil ? "\(m.vimeo?.count ?? 0) videos loaded" : ""
            return true
        } catch { vimeoNote = Redact.text(error.localizedDescription); return false }
    }

    func testVimeo(_ m: AppModel) async {
        guard let t = Secrets.get(.vimeoToken) else { return reload() }
        _ = await connectVimeo(t, m)
    }

    func removeVimeo(_ m: AppModel) {
        m.forgetVimeo()
        UserDefaults.standard.removeObject(forKey: "vimeoName")
        vimeoNote = "Token removed"
        reload()
    }
}

private struct AccountSettings: View {
    @Environment(AppModel.self) private var model
    let accounts: AccountsModel
    @State private var token = ""
    @State private var changing = false

    @State private var signingIn: Source?
    @State private var feed = ""

    var body: some View {
        Form {
            Section {
                let y = accounts.youtube(model)
                ServiceRow(name: "YouTube", domain: "youtube.com", symbol: "play.rectangle", health: y.0, status: y.1)
                if !accounts.hasEngine || !accounts.hasGoogleClient {
                    HStack {
                        if !accounts.hasEngine {
                            Button("Install Engine") { Task { await accounts.installEngine() } }
                                .help("Downloads yt-dlp and Deno from their makers and checks them against Plaza's approved list.")
                        }
                        if !accounts.hasGoogleClient {
                            Button("Choose Google File…") { accounts.chooseGoogleFile() }
                                .help("google-oauth.json, from the Mac that's already connected.")
                        }
                        Spacer()
                    }
                    .disabled(!accounts.youtubeBusy.isEmpty)
                }
                HStack {
                    Button(accounts.hasGoogle ? "Reconnect Google…" : "Connect Google…") { Task { await accounts.connectGoogle(model) } }
                        .disabled(!accounts.hasGoogleClient)
                        .help(accounts.hasGoogleClient ? "Opens Google in your browser. Plaza can only read your lists."
                              : "This Mac needs google-oauth.json first: Choose Google File…")
                    Button("Import from Safari") { Task { await accounts.importSafari(model) } }
                        .help("Copies Safari's YouTube sign-in, which Watch Later needs. Sign in to YouTube in Safari first.")
                        .disabled(!accounts.hasEngine)
                    Spacer()
                    if accounts.needsDiskAccess {
                        Button("Full Disk Access…") {
                            NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_AllFiles")!)
                        }
                    }
                }
                .disabled(!accounts.youtubeBusy.isEmpty)
                if let line = note(accounts.youtubeNote, model.youtubeError) { foot(line) }
                else if !accounts.hasEngine { foot("The engine finds streams and reads Safari's sign-in") }
                else if !accounts.hasGoogleClient { foot("google-oauth.json isn't on this Mac yet") }
            } footer: { foot("Subscriptions, playlists and Watch Later.") }

            Section {
                let v = accounts.vimeo(model)
                ServiceRow(name: "Vimeo", domain: "vimeo.com", symbol: "v.circle", health: v.0, status: v.1)
                vimeoControls
                if let line = note(accounts.vimeoNote, model.vimeoError) { foot(line) }
            } footer: { foot("Following, likes and Watch Later.") }

            siteSection(.patreon, "patreon.com", "person.2", "Video and audio from creators you support.")
            siteSection(.substack, "substack.com", "text.book.closed", "Video and audio posts you can open.")
            siteSection(.pbs, "pbs.org", "tv", "Plays in PBS's own player, from the PBS tile on Home.")
            feedSection
        }
        .formStyle(.grouped)
        .sheet(item: $signingIn) { s in
            if let session = SiteSession.of(s) { SignInSheet(session: session) { await accounts.confirmSignIn(s, model) } }
        }
    }

    private func siteSection(_ s: Source, _ domain: String, _ symbol: String, _ use: String) -> some View {
        Section {
            let h = accounts.member(s, model), on = accounts.connected.contains(s)
            ServiceRow(name: s.displayName, domain: domain, symbol: symbol, health: h.0, status: h.1)
            HStack {
                Button(on ? "Sign In Again…" : "Sign In…") { signingIn = s }
                if on, s != .pbs { Button("Test") { Task { await accounts.load(s, model) } } }
                Spacer()
                if on { Button("Sign Out", role: .destructive) { Task { await accounts.signOut(s, model) } } }
            }
            .disabled(accounts.memberBusy.contains(s))
            if on || accounts.memberNote[s]?.hasPrefix("Signed out") == true,
               let line = note(accounts.memberNote[s] ?? "", model.memberErrors[s]) { foot(line) }
        } footer: { foot(use) }
    }

    private var feedSection: some View {
        Section {
            let h = accounts.member(.supercast, model)
            ServiceRow(name: "Supercast", domain: "supercast.com", symbol: "waveform", health: h.0, status: h.1)
            SecureField("Feed link", text: $feed, prompt: Text(accounts.feeds.isEmpty ? "Paste your private feed link" : "Paste another feed link"))
                .textFieldStyle(.roundedBorder).labelsHidden().onSubmit(addFeed)
            HStack {
                Button("Add Feed", action: addFeed).disabled(trimmedFeed.isEmpty)
                if !accounts.feeds.isEmpty { Button("Test") { Task { await accounts.load(.supercast, model) } } }
                Spacer()
                if !accounts.feeds.isEmpty { Button("Remove Feeds", role: .destructive) { accounts.removeFeeds(model) } }
            }
            .disabled(accounts.memberBusy.contains(.supercast))
            if let line = note(accounts.memberNote[.supercast] ?? "", model.memberErrors[.supercast]) { foot(line) }
        } footer: {
            VStack(alignment: .leading, spacing: 10) {
                foot("Private podcast episodes. Any private feed link works.")
                HealthLegend()
            }
        }
    }

    private var trimmedFeed: String { feed.trimmingCharacters(in: .whitespacesAndNewlines) }
    private func addFeed() {
        let f = trimmedFeed
        guard !f.isEmpty, !accounts.memberBusy.contains(.supercast) else { return }
        Task { if await accounts.addFeed(f, model) { feed = "" } }
    }

    private func note(_ own: String, _ error: String?) -> String? { own.isEmpty ? error : own }

    @ViewBuilder private var vimeoControls: some View {
        let link = Link("Get a token", destination: URL(string: "https://developer.vimeo.com/apps")!).font(.callout)
            .help("Create an app, then Generate Access Token → Authenticated (you) → tick Private → Generate.")
        if accounts.hasVimeo && !changing {
            HStack {
                Button("Change Token…") { changing = true }.buttonStyle(.link)
                Button("Test") { Task { await accounts.testVimeo(model) } }
                Spacer()
                Button("Remove Token", role: .destructive) { accounts.removeVimeo(model) }
            }
            .disabled(accounts.vimeoBusy)
        } else {
            SecureField("Access token", text: $token, prompt: Text("Paste your Vimeo access token"))
                .textFieldStyle(.roundedBorder).labelsHidden().onSubmit(connect)
            HStack {
                Button("Connect", action: connect).disabled(trimmed.isEmpty)
                if accounts.hasVimeo { Button("Cancel") { token = ""; changing = false } }
                Spacer()
                link
            }
            .disabled(accounts.vimeoBusy)
        }
    }

    private var trimmed: String { token.trimmingCharacters(in: .whitespacesAndNewlines) }
    private func connect() {
        let t = trimmed
        guard !t.isEmpty, !accounts.vimeoBusy else { return }
        Task { if await accounts.connectVimeo(t, model) { token = ""; changing = false } }
    }
}

// MARK: Advanced

private struct AdvancedSettings: View {
    @Environment(AppModel.self) private var model
    @State private var engine: (Health, String) = (.off, "Checking…")
    var body: some View {
        Form {
            Section {
                ServiceRow(name: "yt-dlp", symbol: "gearshape.2", health: engine.0, status: engine.1)
            } header: { Text("YouTube Engine") } footer: { foot("Finds the stream each time you press play.") }
            Section {
                LabeledContent("Videos to resume", value: "\(model.spots.count)")
                HStack {
                    Button("Show Data Folder") { NSWorkspace.shared.open(Paths.support) }
                    Button("Show Log") { NSWorkspace.shared.activateFileViewerSelecting([AppLog.fileURL]) }
                    Spacer()
                }
            } header: { Text("Data") } footer: { foot("Sign-ins stay on this Mac. The log is in iCloud Drive.") }
        }
        .formStyle(.grouped)
        .task {
            if let i = try? await EngineManager.shared.installed() { engine = (.ok, i.ytdlpVersion) }
            else { engine = (.bad, "Not installed") }
        }
    }
}

// MARK: Updates

/// The same Updater as the top bar's button.
private struct PlazaUpdatesSection: View {
    @Environment(Updater.self) private var updater
    var body: some View {
        Section {
            LabeledContent("Version", value: "\(updater.currentVersion) (\(updater.currentBuild))")
            HStack {
                Text(status).font(.callout).foregroundStyle(.secondary)
                Spacer()
                switch updater.phase {
                case .available:
                    Button("Restart to Update") { Task { await updater.install(resumeQuery: "") } }.buttonStyle(.borderedProminent)
                case .failed:
                    Button("Try Again") {
                        Task { if updater.latest == nil { await updater.check() } else { await updater.install(resumeQuery: "") } }
                    }
                case .downloading, .installing:
                    ProgressView(value: updater.progress).frame(width: 120)
                default:
                    Button("Check Now") { Task { await updater.check() } }.disabled(updater.phase == .checking)
                }
            }
        } header: { Text("Updates") } footer: {
            foot("Checks GitHub every 5 minutes. Restart to Update installs and relaunches.")
        }
    }

    private var status: String {
        switch updater.phase {
        case .idle: return "Checks GitHub every 5 minutes"
        case .checking: return "Checking…"
        case .upToDate:
            guard let t = updater.lastChecked else { return "Up to date" }
            return "Up to date · checked \(ago(t).lowercased())"
        case .available: return "Plaza \(updater.latest?.version ?? "") is available"
        case .downloading: return "Downloading…"
        case .installing: return "Installing…"
        case .failed(let why): return why
        }
    }
}

extension Source: Identifiable { public var id: String { rawValue } }
