import PlazaCore
import SwiftUI

/// A row on Home. The shelf and its full page both read it from here.
enum HomeRow: Hashable {
    case subscriptions, watchLater, source(Source), playlist(String)

    var logo: Source { if case .source(let s) = self { return s }; return .youtube }
    var title: String? {
        switch self {
        case .subscriptions: return "Subscriptions"
        case .watchLater: return "Watch Later"
        case .source: return nil            // the logo says it
        case .playlist(let t): return t
        }
    }
    @MainActor func items(_ m: AppModel) -> [Item] {
        switch self {
        case .subscriptions: return m.visibleSubscriptions
        case .watchLater: return m.savedForLater + m.allWatchLater.filter { !m.savedForLater.contains($0) }
        case .playlist(let t): return m.pools.first { $0.title == t }?.items ?? []
        case .source(.vimeo): return m.vimeoFeed
        case .source(let s): return m.members[s]?.items ?? []
        }
    }
}

/// One row of Home as a whole page: bigger tiles, scrolling down. The back button and Esc return to Home.
struct RowPage: View {
    @Environment(AppModel.self) private var model
    @Environment(\.openSettings) private var openSettings
    let row: HomeRow

    var body: some View {
        @Bindable var model = model
        let items = row.items(model)
        VStack(spacing: 0) {
            HStack(spacing: 14) {
                RoundIcon(symbol: "chevron.left", size: 40) { model.closeRow() }.keyboardShortcut(.cancelAction).help("Back to Home (Esc)")
                SourceLogo(source: row.logo)
                if let t = row.title { RowTitle(text: t) }
                if !items.isEmpty { Text("\(items.count)").font(Theme.body(13)).foregroundStyle(Theme.muted).monospacedDigit() }
                if row == .watchLater { WatchLaterNote() }
                Spacer()
            }
            .padding(.horizontal, 28).padding(.vertical, 16)
            if items.isEmpty {
                VStack(spacing: 16) {
                    Text("Nothing here yet").font(Theme.body(14)).foregroundStyle(Theme.muted)
                    PillButton(title: "Accounts", symbol: "person.crop.circle") {
                        UserDefaults.standard.set("accounts", forKey: "settingsTab"); openSettings()
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                TileGrid(items: items, spot: $model.rowSpot)
                .environment(\.playQueue, row == .source(.kanopy) ? [] : items)     // no Next into another ticket
            }
        }
        .background(Theme.bg)
    }
}

/// Tiles that fill the width and scroll down. `spot` is the card at the top, kept by whoever shows the grid.
struct TileGrid: View {
    @Environment(AppModel.self) private var model
    let items: [Item]
    /// How much bigger than on Home, about: each line is fitted to the window.
    var scale: Double = 1.5
    @Binding var spot: String?
    var showSource = false
    /// A second part under a heading of its own.
    var tailTitle = ""
    var tail: [Item] = []
    private let gap: CGFloat = 22

    var body: some View {
        GeometryReader { g in
            let room = g.size.width - 56
            let count = max(1, Int(((room + gap) / (model.cardWidth * scale + gap)).rounded()))
            let width = max(100, (room - gap * CGFloat(count - 1)) / CGFloat(count))
            ScrollView {
                LazyVGrid(columns: Array(repeating: GridItem(.fixed(width), spacing: gap, alignment: .top), count: count), spacing: 28) {
                    Section { cards(items, width) }
                    if !tail.isEmpty {
                        Section { cards(tail, width) } header: {
                            RowTitle(text: tailTitle).frame(maxWidth: .infinity, alignment: .leading).padding(.top, items.isEmpty ? 0 : 14)
                        }
                    }
                }
                .scrollTargetLayout()
                .padding(.horizontal, 28).padding(.top, 6).padding(.bottom, 28)
            }
            .scrollPosition(id: $spot, anchor: .top)
        }
    }

    private func cards(_ list: [Item], _ width: CGFloat) -> some View {
        ForEach(list) { i in
            CardView(item: i, width: width, subtitle: showSource ? "\(i.creator) · \(i.source.displayName)" : nil, large: scale > 1.3)
        }
    }
}

/// YouTube ends Plaza's Watch Later sign-in now and then; importing from Safari again fixes it.
struct WatchLaterNote: View {
    @Environment(AppModel.self) private var model
    @Environment(\.openSettings) private var openSettings
    var body: some View {
        if let why = model.watchLaterProblem {
            PillButton(title: why, symbol: "exclamationmark.triangle") {
                UserDefaults.standard.set("accounts", forKey: "settingsTab"); openSettings()
            }
            .help("Settings → Accounts → YouTube → Import from Safari")
        }
    }
}
