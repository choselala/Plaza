import PlazaCore
import SwiftUI

/// A row on Home. The shelf and its full page both read it from here.
enum HomeRow: Hashable {
    case subscriptions, watchLater, source(Source)

    var logo: Source { if case .source(let s) = self { return s }; return .youtube }
    var title: String? {
        switch self {
        case .subscriptions: return "Subscriptions"
        case .watchLater: return "Watch Later"
        case .source: return nil            // the logo says it
        }
    }
    @MainActor func items(_ m: AppModel) -> [Item] {
        switch self {
        case .subscriptions: return m.visibleSubscriptions
        case .watchLater: return m.savedForLater + m.allWatchLater.filter { !m.savedForLater.contains($0) }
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
    private let gap: CGFloat = 22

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
                GeometryReader { g in
                    // About half as big again as on Home, fitted so each line fills the window.
                    let room = g.size.width - 56
                    let count = max(1, Int(((room + gap) / (model.cardWidth * 1.5 + gap)).rounded()))
                    let width = max(100, (room - gap * CGFloat(count - 1)) / CGFloat(count))
                    ScrollView {
                        LazyVGrid(columns: Array(repeating: GridItem(.fixed(width), spacing: gap, alignment: .top), count: count), spacing: 28) {
                            ForEach(items) { CardView(item: $0, width: width, large: true) }
                        }
                        .scrollTargetLayout()
                        .padding(.horizontal, 28).padding(.top, 6).padding(.bottom, 28)
                    }
                    .scrollPosition(id: $model.rowSpot, anchor: .top)
                }
                .environment(\.playQueue, row == .source(.kanopy) ? [] : items)     // no Next into another ticket
            }
        }
        .background(Theme.bg)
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
