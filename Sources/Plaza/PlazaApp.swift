import SwiftUI
import AppKit
import AdonisKit
import PlazaCore

@main
struct PlazaApp: App {
    @State private var model = AppModel()
    @State private var updater = Updater()

    init() { AppLog.start(); Theme.registerFonts(); TitleBarZoom.install() }

    var body: some Scene {
        WindowGroup("Plaza") {
            ContentView()
                .environment(model)
                .environment(updater)
                .preferredColorScheme(.dark)
                .frame(minWidth: model.videoShape == nil ? 1100 : 560, minHeight: model.videoShape == nil ? 720 : 240)
                .background(WindowFit(aspect: model.videoShape))
                .task {
                    updater.isIdle = { model.playing == nil && model.site == nil }
                    updater.start()
                    // Warm the engine once so the first play isn't a cold start (spike finding).
                    Task.detached(priority: .background) { if let y = try? await YtDlp.current() { await y.warmUp() } }
                }
        }
        .windowStyle(.hiddenTitleBar)
        .defaultSize(width: 1440, height: 900)
        .commands {
            CommandGroup(after: .appInfo) { CheckForUpdatesButton(updater: updater) }
            CommandGroup(after: .textEditing) {
                Button("Search Plaza") { model.searchAsked += 1 }.keyboardShortcut("f").disabled(model.playing != nil || model.site != nil)
            }
            CommandGroup(after: .toolbar) {
                Button("Refresh Library") { Task { await model.refresh(force: true) } }.keyboardShortcut("r")
            }
        }

        Settings {
            SettingsView()
                .environment(model)
                .environment(updater)
                .preferredColorScheme(.dark)
        }

        MenuBarExtra("Plaza", systemImage: "play.square.stack") {
            MenuBarMini().environment(model)
        }
    }
}

struct ContentView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        ZStack {
            Theme.bg.ignoresSafeArea()
            if let item = model.playing, item.source == .vimeo {
                VimeoPlayerScreen(item: item).id(item.id).transition(.opacity)
            } else if let item = model.playing, item.source == .pbs {
                PBSPlayerScreen(item: item).id(item.id).transition(.opacity)
            } else if let item = model.playing, item.source == .kanopy {
                KanopyPlayerScreen(item: item).id(item.id).transition(.opacity)
            } else if let item = model.playing {
                PlayerScreen(item: item).id(item.id).transition(.opacity)       // no top bar, no Québec flag during playback
            } else if let s = model.site, let session = SiteSession.of(s) {
                SiteScreen(session: session).id(s).transition(.opacity)
            } else {
                VStack(spacing: 0) {
                    TopBar()
                    Group {
                        switch model.mode {
                        case .home:
                            ZStack {
                                // Home stays underneath, so Back finds it where it was.
                                HomeView().opacity(model.row == nil ? 1 : 0).allowsHitTesting(model.row == nil).accessibilityHidden(model.row != nil)
                                if let r = model.row { RowPage(row: r).id(r).transition(.opacity) }
                            }
                        case .creators:
                            let open = model.creators.first { $0.id == model.creatorOpen }
                            ZStack {
                                CreatorsView().opacity(open == nil ? 1 : 0).disabled(open != nil).accessibilityHidden(open != nil)
                                if let open { CreatorPage(creator: open).id(open.id).transition(.opacity) }
                            }
                        case .topics: TopicsView()
                        case .random: RandomTenView()
                        case .length: LengthView()
                        case .music: MusicView()
                        case .oneAtATime: OneAtATimeView()
                        default: ComingView(mode: model.mode)
                        }
                    }
                    .transition(.opacity)
                    // What was on screen stays underneath, so clearing the search finds it as it was.
                    .opacity(model.searching ? 0 : 1).disabled(model.searching).accessibilityHidden(model.searching)
                    .overlay { if model.searching { SearchResults() } }
                }
            }
        }
        .animation(.easeInOut(duration: 0.3), value: model.playing)
        .animation(.easeInOut(duration: 0.3), value: model.site)
    }
}

/// Menu-bar mini: the newest few, click to open Plaza on that video.
struct MenuBarMini: View {
    @Environment(AppModel.self) private var model
    @Environment(\.openSettings) private var openSettings
    var body: some View {
        ForEach(model.newSinceLastOpen.prefix(5)) { i in
            Button("\(i.creator) — \(i.title.prefix(48))") {
                NSApp.activate()
                model.play(i, in: model.newSinceLastOpen)
            }
        }
        Divider()
        Button("Open Plaza") { NSApp.activate() }
        Button("Settings…") { openSettings(); NSApp.activate() }
        Button("Quit Plaza") { NSApp.terminate(nil) }.keyboardShortcut("q")
    }
}
