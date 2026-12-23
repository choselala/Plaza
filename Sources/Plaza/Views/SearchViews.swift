import PlazaCore
import SwiftUI

/// The search field in the top bar. Results change with every letter; there is nothing to press.
struct SearchField: View {
    @Environment(AppModel.self) private var model
    @FocusState private var focused: Bool
    var body: some View {
        @Bindable var model = model
        HStack(spacing: 6) {
            Image(systemName: "magnifyingglass").font(.system(size: 12, weight: .semibold)).foregroundStyle(focused ? Theme.accent : Theme.muted)
            TextField("Search", text: $model.query)
                .textFieldStyle(.plain).font(Theme.body(13)).foregroundStyle(Theme.text)
                .focused($focused)
                .autocorrectionDisabled()
                .onExitCommand { if model.searching { model.query = "" } else { model.goBack() }; focused = false }
            if model.searching {
                Button { model.query = ""; focused = true } label: { Image(systemName: "xmark.circle.fill").font(.system(size: 13)).foregroundStyle(Theme.muted) }
                    .buttonStyle(.plain).help("Clear (Esc)").accessibilityLabel("Clear search")
            }
        }
        .padding(.horizontal, 12).frame(height: 36)
        .background(Theme.deep, in: Capsule())
        .overlay(Capsule().strokeBorder(focused ? Theme.accent.opacity(0.7) : Theme.line))
        .contentShape(Capsule())
        .onTapGesture { focused = true }
        .onChange(of: model.searchAsked) { focused = true }
        .help("Search everything in Plaza (⌘F)")
    }
}

/// What the search found, from every source, as one grid.
struct SearchResults: View {
    @Environment(AppModel.self) private var model
    /// More than this on screen helps nobody; typing another letter does.
    static let most = 240

    var body: some View {
        @Bindable var model = model
        let found = model.results, shown = Array(found.prefix(Self.most))
        VStack(spacing: 0) {
            HStack(spacing: 14) {
                RoundIcon(symbol: "chevron.left", size: 40) { model.query = "" }.keyboardShortcut(.cancelAction).help("Back (Esc)")
                RowTitle(text: "Search")
                Text("\(found.count)").font(Theme.body(13)).foregroundStyle(Theme.muted).monospacedDigit()
                Spacer()
            }
            .padding(.horizontal, 28).padding(.vertical, 16)
            if found.isEmpty {
                Text("Nothing in Plaza matches").font(Theme.body(14)).foregroundStyle(Theme.muted).frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                TileGrid(items: shown, scale: 1.15, spot: $model.searchSpot, showSource: true)
                    .environment(\.playQueue, shown.filter { $0.source != .kanopy })        // no Next into another ticket
            }
        }
        .background(Theme.bg)
    }
}
