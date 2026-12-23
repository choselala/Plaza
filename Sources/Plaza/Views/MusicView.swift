import SwiftUI
import PlazaCore

/// Every music playlist as its own row, and one button that plays something from any of them.
struct MusicView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 30) {
                HStack(spacing: 14) {
                    EmojiIcon(emoji: "🎵", size: 26)
                    RowTitle(text: "Music")
                    Text("\(model.musicCount) videos").font(Theme.body(12)).foregroundStyle(Theme.muted)
                    Spacer()
                    Menu {
                        ForEach(model.pools.map(\.title).sorted { $0.localizedStandardCompare($1) == .orderedAscending }, id: \.self) { t in
                            Toggle(t, isOn: Binding(get: { model.isMusic(t) }, set: { model.musicChoice[t] = $0 }))
                        }
                    } label: { Text("Playlists").font(Theme.body(13, .bold)) }
                        .menuStyle(.button).buttonStyle(.plain).foregroundStyle(Theme.muted).fixedSize()
                        .help("Choose which playlists count as music")
                    PillButton(title: "Random", symbol: "shuffle", prominent: true) { model.playRandomMusic() }
                        .disabled(model.musicCount == 0)
                        .help("Plays something from any of these playlists")
                }
                if model.musicPools.isEmpty {
                    Text("No music playlists yet. Connect YouTube in Settings, or pick some under Playlists.")
                        .font(Theme.body(13)).foregroundStyle(Theme.muted)
                }
                ForEach(model.musicPools, id: \.title) { p in
                    Shelf(title: MusicPlaylists.shortTitle(p.title)) {
                        ForEach(p.items) { CardView(item: $0, width: model.cardWidth) }.environment(\.playQueue, p.items)
                    }
                }
            }
            .padding(.horizontal, 28).padding(.vertical, 24)
        }
        .scrollIndicators(.never)
    }
}
