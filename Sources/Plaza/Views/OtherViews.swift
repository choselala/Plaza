import SwiftUI
import PlazaCore

/// L03: Random 10 as a turntable. Spin re-rolls all; click a disc to play; right-click a disc to re-roll that slot.
struct RandomTenView: View {
    @Environment(AppModel.self) private var model
    @State private var selected: Item?
    @State private var spin = 0.0

    var body: some View {
        HStack(alignment: .top, spacing: 56) {
            ZStack {
                Circle().fill(Theme.deep)
                ForEach([0.95, 0.6, 0.52, 0.44], id: \.self) { f in Circle().strokeBorder(Theme.line).scaleEffect(f) }
                ForEach(Array(model.randomTen.prefix(10).enumerated()), id: \.element.id) { k, item in
                    let a = -Double.pi / 2 + Double(k) * 2 * .pi / 10
                    Thumbnail(item: item)
                        .frame(width: 118, height: 118)
                        .clipShape(Circle())
                        .overlay(Circle().strokeBorder(selected == item ? Theme.accent : Theme.line, lineWidth: 3))
                        .saturation(model.greyscale ? 0 : 1)
                        .offset(x: 300 * cos(a), y: 300 * sin(a))
                        .onTapGesture { selected = item }
                        .contextMenu {
                            Button("Play", systemImage: "play.fill") { model.play(item, in: model.randomTen) }
                            Button("Re-roll this slot", systemImage: "dice") { withAnimation { model.reroll(item) } }
                            if let p = item.playlists.first {
                                Button("Ignore “\(p)”", systemImage: "eye.slash") { withAnimation { model.ignorePlaylist(p) } }
                            }
                        }
                }
                .rotationEffect(.degrees(spin))
                Button {
                    withAnimation(.spring(duration: 0.9)) { spin += 36 * 3; model.rerollAll() }
                } label: {
                    VStack(spacing: 10) {
                        Image(systemName: "dice").font(.system(size: 40, weight: .medium))
                        Text("SPIN").font(Theme.display(14)).tracking(3)
                    }
                    .foregroundStyle(Theme.onAccent)
                    .frame(width: 220, height: 220)
                    .background(Theme.accent, in: Circle())
                }
                .buttonStyle(.plain)
            }
            .frame(width: 760, height: 760)

            if let s = selected ?? model.randomTen.first {
                VStack(alignment: .leading, spacing: 16) {
                    CardView(item: s, width: 460, subtitle: "from \(s.playlists.first ?? "a playlist")").environment(\.playQueue, model.randomTen)
                    HStack(spacing: 10) {
                        PillButton(title: "Play", symbol: "play.fill", prominent: true) { model.play(s, in: model.randomTen) }
                        RoundIcon(symbol: "dice", size: 36) {
                            withAnimation { model.reroll(s); selected = nil }
                        }.help("Re-roll this slot")
                    }
                    Rectangle().fill(Theme.line).frame(height: 1).padding(.vertical, 12)
                    RowTitle(text: "Ignored playlists")
                    if model.ignoredPlaylists.isEmpty {
                        Text("Right-click a disc to ignore its playlist.").font(Theme.body(12)).foregroundStyle(Theme.muted)
                    } else {
                        ForEach(model.ignoredPlaylists.sorted(), id: \.self) { p in
                            HStack {
                                Text(p).font(Theme.body(13)).foregroundStyle(Theme.text)
                                Spacer()
                                Button("Restore") { model.ignoredPlaylists.remove(p) }.buttonStyle(.plain).font(Theme.body(12, .bold)).foregroundStyle(Theme.accent)
                            }
                        }
                    }
                }
                .frame(width: 460)
                .padding(.top, 40)
            }
        }
        .padding(40)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
    }
}

/// L06: everything sized by running time.
struct LengthView: View {
    @Environment(AppModel.self) private var model
    var body: some View {
        let items = (model.allWatchLater + model.visibleSubscriptions).sorted { ($0.duration ?? 0) > ($1.duration ?? 0) }
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                RowTitle(text: "Sized by length")
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 12), count: 6), spacing: 12) {
                    ForEach(items) { i in
                        let long = (i.duration ?? 0) >= 3600
                        CardView(item: i, width: long ? 300 : 190)
                    }
                    .environment(\.playQueue, items)
                }
            }
            .padding(28)
        }
    }
}

/// L10: one at a time, arrow keys to move.
struct OneAtATimeView: View {
    @Environment(AppModel.self) private var model
    @State private var index = 0
    var body: some View {
        let items = model.visibleSubscriptions
        VStack(spacing: 28) {
            Spacer()
            if items.indices.contains(index) {
                let i = items[index]
                ZStack(alignment: .bottomLeading) {
                    Thumbnail(url: URL(string: "https://i.ytimg.com/vi/\(i.sourceID)/maxresdefault.jpg"))
                        .frame(width: 880, height: 495)
                        .clipShape(RoundedRectangle(cornerRadius: 26, style: .continuous))
                        .saturation(model.greyscale ? 0 : 1)
                    HStack(alignment: .bottom) {
                        VStack(alignment: .leading, spacing: 8) {
                            Text(i.creator.uppercased()).font(Theme.display(11)).tracking(1.6).foregroundStyle(Theme.accent)
                            Text(i.title).font(Theme.display(20)).foregroundStyle(Theme.text).lineLimit(2)
                        }
                        .padding(.horizontal, 22).padding(.vertical, 16)
                        .background(Theme.bg.opacity(0.85), in: RoundedRectangle(cornerRadius: 20, style: .continuous))
                        Spacer()
                        RoundIcon(symbol: "play.fill", filled: true, size: 72) { model.play(i, in: items) }
                    }
                    .padding(28)
                }
            }
            HStack(spacing: 16) {
                RoundIcon(symbol: "chevron.left", size: 48) { index = max(0, index - 1) }
                RoundIcon(symbol: "chevron.right", size: 48) { index = min(items.count - 1, index + 1) }
            }
            Spacer()
        }
        .frame(maxWidth: .infinity)
        .focusable()
        .onKeyPress(.leftArrow) { index = max(0, index - 1); return .handled }
        .onKeyPress(.rightArrow) { index = min(items.count - 1, index + 1); return .handled }
    }
}

/// Views designed on the canvas but not built yet in this pass.
struct ComingView: View {
    let mode: ViewMode
    var body: some View {
        VStack(spacing: 14) {
            Image(systemName: mode.symbol).font(.system(size: 44, weight: .light)).foregroundStyle(Theme.muted)
            Text(mode.rawValue.uppercased()).font(Theme.display(16)).tracking(2).foregroundStyle(Theme.text)
            Text("Designed (canvas) — built in milestone 5.").font(Theme.body(13)).foregroundStyle(Theme.muted)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}
