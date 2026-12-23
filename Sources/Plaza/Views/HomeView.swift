import SwiftUI
import PlazaCore

/// H01: New since last open (triage) · Continue bar · Subscriptions · paid sources · Watch later.
struct HomeView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.openSettings) private var openSettings

    private var unconnected: [Source] { MemberLibrary.sources.filter { $0 != .pbs && model.members[$0] == nil } }
    private func openAccounts() {
        UserDefaults.standard.set("accounts", forKey: "settingsTab")
        openSettings()
    }

    var body: some View {
        @Bindable var model = model
        ScrollView {
            VStack(alignment: .leading, spacing: 30) {
                if !model.newSinceLastOpen.isEmpty { NewStrip() }
                if let spot = model.continueSpot { ContinueBar(spot: spot) }
                Shelf(title: "Subscriptions", logo: .youtube, trailing: quebecNote) {
                    ForEach(model.visibleSubscriptions) { CardView(item: $0, width: model.cardWidth) }.environment(\.playQueue, model.visibleSubscriptions)
                }
                Shelf(title: "Watch Later", logo: .youtube, trailing: watchLaterNote) {
                    let later = model.savedForLater + model.allWatchLater.filter { !model.savedForLater.contains($0) }
                    ForEach(later) { CardView(item: $0, width: model.cardWidth) }.environment(\.playQueue, later)
                }
                if !model.vimeoFeed.isEmpty {
                    Shelf(logo: .vimeo) {
                        ForEach(model.vimeoFeed) { CardView(item: $0, width: model.cardWidth) }.environment(\.playQueue, model.vimeoFeed)
                    }
                }
                ForEach(MemberLibrary.sources.filter { $0 != .pbs }, id: \.self) { s in
                    if let items = model.members[s]?.items, !items.isEmpty {
                        Shelf(logo: s) {
                            ForEach(items.prefix(60)) { CardView(item: $0, width: model.cardWidth) }.environment(\.playQueue, items)
                        }
                    }
                }
                Shelf(logo: .pbs) {
                    SourceTile(source: .pbs, note: SiteSession.pbs.isConnected ? "Browse PBS" : "Sign in", width: model.cardWidth) {
                        if SiteSession.pbs.isConnected { model.site = .pbs } else { openAccounts() }
                    }
                    ForEach((model.members[.pbs]?.items ?? []).prefix(60)) { CardView(item: $0, width: model.cardWidth) }
                }
                Shelf(logo: .kanopy) {
                    SourceTile(source: .kanopy, note: "Browse Kanopy", width: model.cardWidth) { model.site = .kanopy }
                }
                if !unconnected.isEmpty {
                    Shelf(title: "Not connected yet") {
                        ForEach(unconnected, id: \.self) { s in
                            SourceTile(source: s, note: "Connect in Settings", width: model.cardWidth, action: openAccounts)
                        }
                    }
                }
                HStack(spacing: 10) {
                    Image(systemName: "rectangle.grid.3x2").foregroundStyle(Theme.muted)
                    Slider(value: $model.cardWidth, in: 170...360).frame(width: 180).tint(Theme.accent)
                    Image(systemName: "rectangle.grid.1x2").foregroundStyle(Theme.muted)
                }
                .padding(.bottom, 20)
            }
            .padding(.horizontal, 28).padding(.top, 24)
        }
        .scrollIndicators(.never)
    }

    /// YouTube ends Plaza's Watch Later sign-in now and then; importing from Safari again fixes it.
    @ViewBuilder private var watchLaterNote: some View {
        if let why = model.watchLaterProblem {
            PillButton(title: why, symbol: "exclamationmark.triangle", action: openAccounts)
                .help("Settings → Accounts → YouTube → Import from Safari")
        }
    }

    @ViewBuilder private var quebecNote: some View {
        if model.refreshing {
            HStack(spacing: 6) { ProgressView().controlSize(.small); Text(model.libraryNote.isEmpty ? "Refreshing…" : model.libraryNote).font(Theme.body(12)).foregroundStyle(Theme.muted) }
        } else if !model.libraryNote.isEmpty {
            Text(model.libraryNote).font(Theme.body(12)).foregroundStyle(Theme.accent).lineLimit(1)
        }
        if !model.quebecShown && model.hiddenQuebecCount > 0 {
            HStack(spacing: 6) {
                QuebecFlag(on: false).scaleEffect(0.8)
                Text("\(model.hiddenQuebecCount) hidden").font(Theme.body(12)).foregroundStyle(Theme.muted)
            }
        }
    }
}

/// A horizontal row headed by a logo, a title, or both.
struct Shelf<Content: View, Trailing: View>: View {
    var title: String?
    var logo: Source?
    var trailing: Trailing
    var content: Content
    init(title: String? = nil, logo: Source? = nil, trailing: Trailing, @ViewBuilder content: () -> Content) {
        self.title = title; self.logo = logo; self.trailing = trailing; self.content = content()
    }
    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 14) {
                if let logo { SourceLogo(source: logo) }
                if let title { RowTitle(text: title) }
                trailing
            }
            ScrollView(.horizontal) {
                LazyHStack(alignment: .top, spacing: 18) { content }.padding(.vertical, 4)
            }
            .scrollIndicators(.never)
        }
    }
}
extension Shelf where Trailing == EmptyView {
    init(title: String? = nil, logo: Source? = nil, @ViewBuilder content: () -> Content) {
        self.init(title: title, logo: logo, trailing: EmptyView(), content: content)
    }
}

struct NewStrip: View {
    @Environment(AppModel.self) private var model
    var body: some View {
        HStack(alignment: .top, spacing: 18) {
            VStack(alignment: .leading, spacing: 12) {
                HStack(spacing: 14) {
                    Text("\(model.newSinceLastOpen.count)")
                        .font(Theme.display(16))
                        .frame(width: 52, height: 52)
                        .overlay(Circle().strokeBorder(Theme.accent, lineWidth: 5))
                    RowTitle(text: "New since last open")
                }
                Text("Watch, save or dismiss. Cleared items drop into the shelves below.")
                    .font(Theme.body(12)).foregroundStyle(Theme.muted).fixedSize(horizontal: false, vertical: true)
                HStack(spacing: 8) {
                    PillButton(title: "Save all", symbol: "clock") { model.newSinceLastOpen.forEach(model.saveForLater) }
                    PillButton(title: "Dismiss all", symbol: "xmark") { model.newSinceLastOpen.forEach(model.dismiss) }
                }
            }
            .frame(width: 250, alignment: .leading)
            ScrollView(.horizontal) {
                HStack(alignment: .top, spacing: 18) {
                    ForEach(model.newSinceLastOpen) { item in
                        VStack(spacing: 8) {
                            CardView(item: item, width: 168)
                            HStack(spacing: 6) {
                                RoundIcon(symbol: "play.fill", filled: true) { model.play(item, in: model.newSinceLastOpen) }.help("Watch now")
                                RoundIcon(symbol: "clock") { model.saveForLater(item) }.help("Save to Watch later")
                                RoundIcon(symbol: "xmark") { model.dismiss(item) }.help("Dismiss")
                            }
                        }
                        .transition(.scale.combined(with: .opacity))
                    }
                }
                .padding(.vertical, 4)
            }
            .scrollIndicators(.never)
        }
        .padding(20)
        .background(Theme.deep, in: RoundedRectangle(cornerRadius: 24, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 24, style: .continuous).strokeBorder(Theme.line))
    }
}

struct ContinueBar: View {
    @Environment(AppModel.self) private var model
    let spot: PlaybackSpot
    var item: Item { spot.item }
    var body: some View {
        HStack(spacing: 20) {
            Thumbnail(item: item).frame(width: 160, height: 90)
                .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                .saturation(model.greyscale ? 0 : 1)
            VStack(alignment: .leading, spacing: 8) {
                Text("CONTINUE · \(item.creator.uppercased())").font(Theme.display(11)).tracking(1.6).foregroundStyle(Theme.accent)
                Text(item.title).font(Theme.body(15, .bold)).foregroundStyle(Theme.text).lineLimit(1)
                HStack(spacing: 10) {
                    ProgressView(value: min(1, spot.position / max(spot.duration, 1))).tint(Theme.accent)
                    Text("\(spot.position.clock) / \(spot.duration.clock)").font(Theme.body(11)).foregroundStyle(Theme.muted).monospacedDigit()
                }
            }
            PillButton(title: "Resume", symbol: "play.fill", prominent: true) { model.play(item) }
        }
        .padding(12)
        .overlay(RoundedRectangle(cornerRadius: 20, style: .continuous).strokeBorder(Theme.line))
    }
}

struct PillButton: View {
    let title: String
    let symbol: String
    var prominent = false
    let action: () -> Void
    var body: some View {
        Button(action: action) {
            Label(title, systemImage: symbol)
                .font(Theme.body(13, .bold))
                .padding(.horizontal, 16).frame(height: 36)
                .foregroundStyle(prominent ? Theme.onAccent : Theme.text)
                .background(prominent ? Theme.accent : .clear, in: Capsule())
                .overlay(Capsule().strokeBorder(prominent ? .clear : Theme.line))
        }
        .buttonStyle(.plain)
    }
}

struct RoundIcon: View {
    let symbol: String
    var filled = false
    var size: CGFloat = 32
    let action: () -> Void
    var body: some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: size * 0.4, weight: .semibold))
                .frame(width: size, height: size)
                .foregroundStyle(filled ? Theme.onAccent : Theme.text)
                .background(filled ? Theme.accent : Theme.card, in: Circle())
                .overlay(Circle().strokeBorder(Theme.line))
        }
        .buttonStyle(.plain)
    }
}
