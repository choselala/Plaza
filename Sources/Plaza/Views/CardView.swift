import SwiftUI
import PlazaCore

/// One video card: rounded thumbnail, duration chip, title, channel. In B/W mode the thumbnail is greyscale and
/// hovering fades its colour in quickly but gradually (~0.45 s).
struct CardView: View {
    @Environment(AppModel.self) private var model
    let item: Item
    var width: CGFloat
    var subtitle: String? = nil
    @State private var hover = false

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            ZStack(alignment: .bottomTrailing) {
                Thumbnail(item: item)
                    .frame(width: width, height: width * 9 / 16)
                    .clipShape(RoundedRectangle(cornerRadius: Theme.radius, style: .continuous))
                    .saturation(model.greyscale && !hover ? 0 : 1)
                    .animation(.easeInOut(duration: 0.45), value: hover)
                    .overlay {
                        RoundedRectangle(cornerRadius: Theme.radius, style: .continuous)
                            .strokeBorder(hover ? Theme.accent.opacity(0.8) : .clear, lineWidth: 2)
                    }
                if let d = item.duration {
                    Text(d.clock)
                        .font(Theme.body(11, .bold))
                        .padding(.horizontal, 8).padding(.vertical, 3)
                        .background(Theme.bg.opacity(0.8), in: Capsule())
                        .foregroundStyle(Theme.text)
                        .padding(8)
                }
            }
            .scaleEffect(hover ? 1.02 : 1)
            .animation(.spring(duration: 0.3), value: hover)
            VStack(alignment: .leading, spacing: 2) {
                Text(item.title)
                    .font(Theme.body(14, .bold))
                    .foregroundStyle(Theme.text)
                    .lineLimit(2)
                Text(subtitle ?? item.creator)
                    .font(Theme.body(12))
                    .foregroundStyle(Theme.muted)
                    .lineLimit(1)
            }
            .padding(.horizontal, 4)
        }
        .frame(width: width, alignment: .leading)
        .contentShape(Rectangle())
        .onHover { hover = $0 }
        .onTapGesture { model.play(item) }
        .contextMenu {
            Button("Save to Watch later", systemImage: "clock") { model.saveForLater(item) }
            Button("Mark as watched", systemImage: "checkmark") { model.watched.insert(item.id) }
            Divider()
            if let u = item.pageURL {
                Button("Copy link", systemImage: "link") { NSPasteboard.general.clearContents(); NSPasteboard.general.setString(u.absoluteString, forType: .string) }
                Button("Open on \(item.source.displayName)", systemImage: "arrow.up.right.square") { NSWorkspace.shared.open(u) }
            }
        }
    }
}

/// AsyncImage with a calm placeholder.
struct Thumbnail: View {
    let url: URL?
    var podcast = false         // square covers: shown whole, with a waveform when there is none
    init(url: URL?) { self.url = url }
    init(item: Item) { url = item.thumbnail; podcast = item.source == .podcasts }
    var body: some View {
        AsyncImage(url: url, transaction: Transaction(animation: .easeOut(duration: 0.25))) { phase in
            switch phase {
            case .success(let img) where podcast: Rectangle().fill(Theme.card).overlay { img.resizable().aspectRatio(contentMode: .fit) }
            case .success(let img): img.resizable().aspectRatio(contentMode: .fill)
            default:
                Rectangle().fill(Theme.card)
                    .overlay { if podcast { Image(systemName: "waveform").font(.system(size: 26, weight: .medium)).foregroundStyle(Theme.muted) } }
            }
        }
    }
}

/// A whole service as one tile: opens it, or its place in Settings.
struct SourceTile: View {
    let source: Source
    let note: String
    var width: CGFloat
    let action: () -> Void
    var body: some View {
        Button(action: action) {
            VStack(alignment: .leading, spacing: 8) {
                RoundedRectangle(cornerRadius: Theme.radius, style: .continuous).fill(Theme.card)
                    .overlay { Image(systemName: symbol).font(.system(size: 26, weight: .medium)).foregroundStyle(Theme.muted) }
                    .frame(width: width, height: width * 9 / 16)
                VStack(alignment: .leading, spacing: 2) {
                    Text(source.displayName).font(Theme.body(14, .bold)).foregroundStyle(Theme.text)
                    Text(note).font(Theme.body(12)).foregroundStyle(Theme.muted).lineLimit(1)
                }
                .padding(.horizontal, 4)
            }
            .frame(width: width, alignment: .leading)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
    private var symbol: String {
        switch source { case .podcasts: return "waveform"; case .substack: return "text.book.closed"; case .pbs: return "tv"; default: return "person.2" }
    }
}
