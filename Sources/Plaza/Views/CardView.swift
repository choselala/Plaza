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
                Thumbnail(url: item.thumbnail)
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
            Button("Copy link", systemImage: "link") {
                if let u = item.pageURL { NSPasteboard.general.clearContents(); NSPasteboard.general.setString(u.absoluteString, forType: .string) }
            }
            Button("Open on \(item.source.displayName)", systemImage: "arrow.up.right.square") { if let u = item.pageURL { NSWorkspace.shared.open(u) } }
        }
    }
}

/// AsyncImage with a calm placeholder.
struct Thumbnail: View {
    let url: URL?
    var body: some View {
        AsyncImage(url: url, transaction: Transaction(animation: .easeOut(duration: 0.25))) { phase in
            switch phase {
            case .success(let img): img.resizable().aspectRatio(contentMode: .fill)
            default: Rectangle().fill(Theme.card)
            }
        }
    }
}

/// Tile for a paid source that isn't connected yet: shows the creator, never an invented post.
struct CreatorTile: View {
    let source: Source
    let name: String
    var width: CGFloat
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            ZStack {
                RoundedRectangle(cornerRadius: Theme.radius, style: .continuous).fill(Theme.card)
                VStack(spacing: 8) {
                    Image(systemName: source == .supercast || source == .substack ? "waveform" : "lock.open")
                        .font(.system(size: 22, weight: .medium))
                    Text(initials).font(Theme.display(16)).tracking(1.5)
                }
                .foregroundStyle(Theme.muted)
            }
            .frame(width: width, height: width * 9 / 16)
            VStack(alignment: .leading, spacing: 2) {
                Text(name).font(Theme.body(14, .bold)).foregroundStyle(Theme.text)
                Text("\(source.displayName) · connects after Session 0").font(Theme.body(12)).foregroundStyle(Theme.muted).lineLimit(1)
            }
            .padding(.horizontal, 4)
        }
        .frame(width: width, alignment: .leading)
    }
    private var initials: String {
        name.split(separator: " ").prefix(3).compactMap { $0.first.map(String.init) }.joined()
    }
}
