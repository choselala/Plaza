import AdonisKit
import AppKit
import PlazaCore
import SwiftUI
import UniformTypeIdentifiers

/// The house Settings window (the `mac-settings-layout` skill): General · Library · Player · Models · Accounts · Advanced · Updates.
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
            ModelSettings().tag("models").tabItem { Label("Models", systemImage: "sparkles") }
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

// MARK: Models

private struct ModelSettings: View {
    @Environment(AppModel.self) private var model
    @State private var signedIn: Bool?
    @State private var busy = false
    var body: some View {
        @Bindable var model = model
        Form {
            Section {
                ServiceRow(name: "ChatGPT", domain: "chatgpt.com", symbol: "sparkles",
                           health: ModelRunner.codex == nil ? .bad : signedIn == nil ? .off : signedIn! ? .ok : .bad,
                           status: ModelRunner.codex == nil ? "App not installed" : signedIn == nil ? "Checking…" : signedIn! ? "Your subscription" : "Not signed in")
                HStack {
                    if ModelRunner.codex == nil { Link("Get ChatGPT", destination: URL(string: "https://chatgpt.com/download")!) }
                    else if signedIn == false {
                        Button("Sign In…") { busy = true; Task { try? await ModelRunner.signIn(); await check(); busy = false } }.disabled(busy)
                            .help("Opens OpenAI's page in your browser. Plaza never sees the password.")
                    } else { Button("Test") { signedIn = nil; Task { await check() } } }
                    if busy { ProgressView().controlSize(.small) }
                    Spacer()
                }
            } header: { Text("ChatGPT") } footer: { foot("Uses the ChatGPT app's sign-in. No key, no extra cost.") }
            Section {
                Toggle("Sort videos into Topics", isOn: $model.sortOn)
                    .help("Sends titles, creators and playlist names to the model. Never links, Poetry, Friends or playlists you left out.")
                Picker("Model", selection: $model.sortModel) { ForEach(ModelChoices.all, id: \.id) { Text($0.name).tag($0.id) } }
                Picker("Effort", selection: $model.sortEffort) { ForEach(ModelChoices.efforts, id: \.self) { Text($0.capitalized).tag($0) } }
            } header: { Text("Topics") } footer: { foot("Default: ChatGPT 6 Luna, Low. Claude uses your Claude plan.") }
            Section {
                LabeledContent("Sorted", value: "\(model.sortedCount)")
                LabeledContent("Waiting", value: "\(model.toSort)")
                LabeledContent("Questions this month", value: "\(model.askedThisMonth)")
                HStack {
                    Button("Sort Now") { model.sortTopics(now: true) }.disabled(model.sorting || model.toSort == 0 || !model.sortOn)
                    if model.sorting { ProgressView().controlSize(.small) }
                    Spacer()
                }
                if let n = model.topicNote { foot(n) }
            } header: { Text("Usage") } footer: { foot("Up to 120 videos per question, 80 questions a day at most.") }
        }
        .formStyle(.grouped)
        .task { await check() }
    }
    private func check() async { signedIn = await ModelRunner.chatGPTSignedIn() }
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
    private(set) var podcastsNeedAccess = false
    private(set) var memberBusy: Set<Source> = []
    private(set) var memberNote: [Source: String] = [:]
    var vimeoName: String { UserDefaults.standard.string(forKey: "vimeoName") ?? "" }
    var hasGoogleClient: Bool { FileManager.default.fileExists(atPath: Paths.googleOAuthClient.path) }

    func reload() {
        hasGoogle = Secrets.get(.googleRefresh) != nil
        hasJar = FileManager.default.fileExists(atPath: YtDlp.youtubeJar.path)
        hasVimeo = Secrets.get(.vimeoToken) != nil
        connected = Set(MemberLibrary.sources.filter { MemberLibrary.isConnected($0) || SiteSession.of($0)?.isConnected == true })
        Task { hasEngine = (try? await EngineManager.shared.installed()) != nil }
    }

    func worst(_ m: AppModel) -> Health {
        ([youtube(m).0, vimeo(m).0] + MemberLibrary.sources.map { member($0, m).0 }).max() ?? .off
    }

    // MARK: Patreon, Substack, PBS, Podcasts, Kanopy

    func member(_ s: Source, _ m: AppModel) -> (Health, String) {
        if memberBusy.contains(s) { return (.off, "Loading…") }
        guard connected.contains(s) else { return (.off, "Not connected") }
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
            Task { await load(s, m) }
            return nil
        } catch SiteSession.Problem.signedOut { return "Not signed in yet" }
        catch { return Redact.text(error.localizedDescription) }
    }

    func load(_ s: Source, _ m: AppModel) async {
        memberBusy.insert(s); defer { memberBusy.remove(s) }
        await m.refreshMember(s, force: true)
        if let snap = m.members[s], m.memberErrors[s] == nil {
            memberNote[s] = s == .kanopy ? "\(snap.items.count) \(snap.items.count == 1 ? "title" : "titles") from Continue Watching and My List" : s == .podcasts ? "\(snap.items.count) episodes · \(snap.creators) \(snap.creators == 1 ? "show" : "shows")"
                : "\(snap.items.count) videos and episodes from \(snap.creators) \(s == .pbs ? "lists and shows" : s == .substack ? "publications" : "creators")"
        } else { memberNote[s] = nil }
    }

    func signOut(_ s: Source, _ m: AppModel) async {
        await SiteSession.of(s)?.signOut()
        UserDefaults.standard.removeObject(forKey: "memberName.\(s.rawValue)")
        m.forgetMember(s)
        memberNote[s] = "Signed out on this Mac"
        reload()
    }

    /// Podcasts counts as connected only once its library could be read.
    func connectPodcasts(_ m: AppModel) async {
        podcastsNeedAccess = false
        UserDefaults.standard.set(true, forKey: "podcastsOn")
        reload()
        await load(.podcasts, m)
        guard m.members[.podcasts] == nil else { return }
        let why = m.memberErrors[.podcasts]
        podcastsNeedAccess = why == ApplePodcasts.Problem.notReadable.errorDescription
        disconnectPodcasts(m)
        memberNote[.podcasts] = why
    }

    func disconnectPodcasts(_ m: AppModel) {
        UserDefaults.standard.set(false, forKey: "podcastsOn")
        m.forgetMember(.podcasts)
        memberNote[.podcasts] = nil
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
        if let why = m.watchLaterProblem { return (.warn, "Watch Later: \(why.lowercased())") }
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
                    if accounts.needsDiskAccess { fullDiskAccess }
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
            siteSection(.pbs, "pbs.org", "tv", "Continue Watching, My List and new episodes of your shows.")
            siteSection(.kanopy, "kanopy.com", "film", "Continue Watching and My List, with your library card.")
            podcastsSection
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
                if on { Button("Test") { Task { await accounts.load(s, model) } } }
                Spacer()
                if on { Button("Sign Out", role: .destructive) { Task { await accounts.signOut(s, model) } } }
            }
            .disabled(accounts.memberBusy.contains(s))
            if on || accounts.memberNote[s]?.hasPrefix("Signed out") == true,
               let line = note(accounts.memberNote[s] ?? "", model.memberErrors[s]) { foot(line) }
        } footer: { foot(use) }
    }

    private var podcastsSection: some View {
        Section {
            let h = accounts.member(.podcasts, model), on = accounts.connected.contains(.podcasts)
            ServiceRow(name: "Apple Podcasts", domain: "podcasts.apple.com", symbol: "waveform", health: h.0, status: h.1)
            HStack {
                if on { Button("Test") { Task { await accounts.load(.podcasts, model) } } }
                else {
                    Button("Connect") { Task { await accounts.connectPodcasts(model) } }
                        .help("Reads the shows you follow from the Podcasts app on this Mac. Nothing in Podcasts changes.")
                }
                Spacer()
                if accounts.podcastsNeedAccess { fullDiskAccess }
                if on { Button("Disconnect", role: .destructive) { accounts.disconnectPodcasts(model) } }
            }
            .disabled(accounts.memberBusy.contains(.podcasts))
            if let line = note(accounts.memberNote[.podcasts] ?? "", model.memberErrors[.podcasts]) { foot(line) }
        } footer: {
            VStack(alignment: .leading, spacing: 10) {
                foot("New episodes of the shows you follow.")
                HealthLegend()
            }
        }
    }

    private var fullDiskAccess: some View {
        Button("Full Disk Access…") {
            NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_AllFiles")!)
        }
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
                LabeledContent("Creator choices", value: model.choicesNote).help("Favourites, joined and hidden creators, shared by your Macs through iCloud Drive")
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
            LabeledContent("Version", value: updater.versionText)
            HStack {
                Text(status).font(.callout).foregroundStyle(.secondary)
                Spacer()
                switch updater.phase {
                case .available: Button("Install Update") { Task { await updater.prepare() } }.buttonStyle(.borderedProminent)
                case .ready: Button("Restart to Update") { updater.restart() }.buttonStyle(.borderedProminent)
                case .building, .checking: ProgressView().controlSize(.small)
                default: Button("Check Now") { Task { await updater.check(asked: true) } }
                }
            }
        } header: { Text("Updates") } footer: {
            foot("Checks GitHub every 5 minutes. Restart or quit to install a new version.")
        }
    }

    private var status: String {
        switch updater.phase {
        case .idle: return updater.lastChecked.map { "Up to date · checked \(ago($0).lowercased())" } ?? "Checks GitHub every 5 minutes"
        case .checking: return "Checking…"
        case .available(let n): return "New: \(n.first ?? "")"
        case .building: return "Preparing the new version…"
        case .ready(let n): return "Ready: \(n.first ?? "")"
        case .unavailable(let why), .failed(let why): return why
        }
    }
}

extension Source: Identifiable { public var id: String { rawValue } }
