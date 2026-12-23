import SwiftUI
import PlazaCore

/// One video card: rounded thumbnail, duration chip, title, channel. In B/W mode the thumbnail is greyscale and
/// hovering fades its colour in quickly but gradually (~0.45 s).
struct CardView: View {
    @Environment(AppModel.self) private var model
    let item: Item
    var width: CGFloat
    var subtitle: String? = nil
    var large = false
    @Environment(\.playQueue) private var queue
    @State private var hover = false

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            ZStack(alignment: .bottomTrailing) {
                Thumbnail(item: item, large: large)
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
        .onTapGesture { model.play(item, in: queue) }
        .contextMenu {
            Button("Save to Watch later", systemImage: "clock") { model.saveForLater(item) }
            Button("Mark as watched", systemImage: "checkmark") { model.watched.insert(item.id) }
            if let c = model.creator(of: item) {
                Button("Go to \(c.name)", systemImage: "person.crop.circle") { model.open(c) }
            } else if Creators.sources.contains(item.source), !item.creator.isEmpty {
                Button("Add “\(item.creator)” to Creators", systemImage: "person.crop.circle.badge.plus") { model.addCreator(item) }
            }
            TopicMenu(item: item)
            Divider()
            if let u = item.pageURL {
                Button("Copy link", systemImage: "link") { NSPasteboard.general.clearContents(); NSPasteboard.general.setString(u.absoluteString, forType: .string) }
                Button("Open on \(item.source.displayName)", systemImage: "arrow.up.right.square") { NSWorkspace.shared.open(u) }
            }
        }
    }
}

extension EnvironmentValues {
    /// The row a card sits in, so the player knows what comes before and after it.
    @Entry var playQueue: [Item] = []
}

/// AsyncImage with a calm placeholder.
struct Thumbnail: View {
    let url: URL?
    var podcast = false         // square covers: shown whole, with a waveform when there is none
    init(url: URL?) { self.url = url }
    /// `large` swaps in YouTube's biggest picture once it's there. Not every video has one, and YouTube then sends a grey
    /// picture with its 404, so the answer's status decides.
    init(item: Item, large: Bool = false) {
        url = item.thumbnail; podcast = item.source == .podcasts
        if large, item.source == .youtube { big = URL(string: "https://i.ytimg.com/vi/\(item.sourceID)/maxresdefault.jpg") }
    }
    private var big: URL?
    @State private var sharp: NSImage?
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
        .overlay { if let sharp { Image(nsImage: sharp).resizable().aspectRatio(contentMode: .fill).transition(.opacity) } }
        .task(id: big) {
            guard let big, sharp == nil, let (d, a) = try? await URLSession.shared.data(from: big),
                  (a as? HTTPURLResponse)?.statusCode == 200, let i = NSImage(data: d) else { return }
            withAnimation(.easeOut(duration: 0.2)) { sharp = i }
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
                    .overlay { SourceLogo(source: source, height: 40) }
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
}
