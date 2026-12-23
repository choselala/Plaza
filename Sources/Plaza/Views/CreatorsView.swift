import PlazaCore
import SwiftUI

/// The wall: Adam's favourites big on top, then everyone else, whoever posted last first. Kanopy and PBS aren't here (decision 28).
struct CreatorsView: View {
    @Environment(AppModel.self) private var model
    @State private var joining: Creator?

    var body: some View {
        let fav = model.creators.filter(\.favourite), rest = model.creators.filter { !$0.favourite }
        ScrollView {
            VStack(alignment: .leading, spacing: 26) {
                HStack(spacing: 14) {
                    RowTitle(text: "Creators")
                    Text("\(model.creators.count)").font(Theme.body(13)).foregroundStyle(Theme.muted).monospacedDigit()
                    Spacer()
                    if !model.choices.hidden.isEmpty {
                        Menu {
                            ForEach(model.choices.hidden.sorted(), id: \.self) { id in Button("Bring back “\(id)”") { model.decide(.hidden, id, "0") } }
                        } label: { Text("Hidden").font(Theme.body(13, .bold)) }
                            .menuStyle(.button).buttonStyle(.plain).foregroundStyle(Theme.muted).fixedSize()
                    }
                }
                if model.creators.isEmpty {
                    Text("Nobody here yet. Connect YouTube, Patreon, Substack or Podcasts in Settings.").font(Theme.body(13)).foregroundStyle(Theme.muted)
                }
                if !fav.isEmpty { grid(fav, 168); Rectangle().fill(Theme.line).frame(height: 1) }
                grid(rest, 112)
            }
            .padding(.horizontal, 28).padding(.vertical, 24)
        }
        .scrollIndicators(.never)
        .sheet(item: $joining) { JoinSheet(creator: $0) }
        .task { await model.loadCreatorPictures() }
    }

    private func grid(_ list: [Creator], _ size: CGFloat) -> some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: size + 24), spacing: 14, alignment: .top)], spacing: 24) {
            ForEach(list) { CreatorTile(creator: $0, size: size, joining: $joining) }
        }
    }
}

private struct CreatorTile: View {
    @Environment(AppModel.self) private var model
    let creator: Creator
    let size: CGFloat
    @Binding var joining: Creator?
    @State private var hover = false

    var body: some View {
        Button { model.open(creator) } label: {
            VStack(spacing: 8) {
                CreatorPicture(creator: creator, size: size)
                    .saturation(model.greyscale && !hover ? 0 : 1)
                    .overlay(Circle().strokeBorder(hover ? Theme.accent : Theme.line, lineWidth: hover ? 3 : 1))
                    .scaleEffect(hover ? 1.03 : 1)
                    .animation(.spring(duration: 0.3), value: hover)
                Text(creator.name).font(Theme.body(size > 150 ? 14 : 12, .bold)).foregroundStyle(Theme.text)
                    .lineLimit(2).multilineTextAlignment(.center)
                HStack(spacing: 6) { ForEach(creator.sources, id: \.self) { SourceLogo(source: $0, height: 11) } }
            }
            .frame(maxWidth: .infinity)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hover = $0 }
        .contextMenu {
            Button(creator.favourite ? "Remove from favourites" : "Favourite", systemImage: creator.favourite ? "star.slash" : "star") {
                model.decide(.favourite, creator.id, creator.favourite ? "0" : "1")
            }
            Button("Same as…", systemImage: "person.2") { joining = creator }
            ForEach(model.choices.joined.filter { $0.value == creator.id }.keys.sorted(), id: \.self) { k in
                Button("Separate “\(k)”", systemImage: "person.line.dotted.person") { model.decide(.joined, k, "") }
            }
            Divider()
            Button("Not a creator", systemImage: "eye.slash") { model.decide(.hidden, creator.id, "1") }
        }
    }
}

/// Their logo, else a clear face from their videos, else initials.
struct CreatorPicture: View {
    @Environment(AppModel.self) private var model
    let creator: Creator
    let size: CGFloat
    var body: some View {
        Group {
            if let u = creator.picture ?? model.faces[creator.id] { Thumbnail(url: u) } else {
                ZStack {
                    Circle().fill(Theme.card)
                    Text(creator.name.split(separator: " ").filter { $0.lowercased() != "the" }.prefix(2).compactMap(\.first).map(String.init).joined().uppercased())
                        .font(.system(size: size * 0.32, weight: .semibold)).foregroundStyle(Theme.muted)
                }
            }
        }
        .frame(width: size, height: size).clipShape(Circle())
    }
}

/// "Same as…": pick who this is.
private struct JoinSheet: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    let creator: Creator
    @State private var text = ""
    var body: some View {
        let others = model.creators.filter { $0.id != creator.id && (text.isEmpty || $0.names.contains { $0.localizedStandardContains(text) }) }
            .sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
        VStack(alignment: .leading, spacing: 14) {
            Text("“\(creator.name)” is the same as").font(Theme.body(15, .bold)).foregroundStyle(Theme.text)
            TextField("Name", text: $text).textFieldStyle(.roundedBorder)
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 2) {
                    ForEach(others) { o in
                        Button { model.decide(.joined, creator.id, o.id); dismiss() } label: {
                            HStack(spacing: 10) {
                                CreatorPicture(creator: o, size: 28)
                                Text(o.name).font(Theme.body(13)).foregroundStyle(Theme.text).lineLimit(1)
                                Spacer()
                            }
                            .padding(.vertical, 4).contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
            HStack { Spacer(); Button("Cancel") { dismiss() }.keyboardShortcut(.cancelAction) }
        }
        .padding(20).frame(width: 380, height: 460).background(Theme.bg)
    }
}

/// One creator: what's new from everywhere, then older videos of theirs in Adam's playlists.
struct CreatorPage: View {
    @Environment(AppModel.self) private var model
    let creator: Creator

    var body: some View {
        @Bindable var model = model
        VStack(spacing: 0) {
            HStack(spacing: 14) {
                RoundIcon(symbol: "chevron.left", size: 40) { model.closeCreator() }.keyboardShortcut(.cancelAction).help("Back to Creators (Esc)")
                CreatorPicture(creator: creator, size: 44)
                Text(creator.name).font(Theme.body(18, .bold)).foregroundStyle(Theme.text).lineLimit(1)
                ForEach(creator.sources, id: \.self) { SourceLogo(source: $0, height: 16) }
                RoundIcon(symbol: creator.favourite ? "star.fill" : "star", size: 34) { model.decide(.favourite, creator.id, creator.favourite ? "0" : "1") }
                    .help(creator.favourite ? "Remove from favourites" : "Favourite")
                if model.creatorLoading == creator.id { ProgressView().controlSize(.small) }
                if let n = model.creatorNote { Text(n).font(Theme.body(12)).foregroundStyle(Theme.muted) }
                Spacer()
            }
            .padding(.horizontal, 28).padding(.vertical, 14)
            TileGrid(items: creator.new, spot: $model.creatorSpot, showSource: creator.sources.count > 1, tailTitle: "In your playlists", tail: creator.saved)
                .environment(\.playQueue, creator.new + creator.saved)
        }
        .background(Theme.bg)
        .task(id: creator.id) { await model.loadMore(creator) }
    }
}
