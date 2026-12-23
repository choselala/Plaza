import SwiftUI
import PlazaCore

/// PLAZA wordmark · search · view switcher in one pill · volume · Québec · B/W · update button.
struct TopBar: View {
    @Environment(AppModel.self) private var model
    @Environment(Updater.self) private var updater

    var body: some View {
        @Bindable var model = model
        HStack(spacing: 16) {
            HStack(spacing: 20) {
              VStack(alignment: .leading, spacing: 1) {
                Text("PLAZA").font(Theme.display(18)).tracking(3).foregroundStyle(Theme.text)
                Text(updater.versionText).font(Theme.body(11)).foregroundStyle(Theme.color(0x9a9691)).monospacedDigit().fixedSize()
              }
              SearchField()
            }
            .frame(width: 280, alignment: .leading)
            Spacer(minLength: 0)
            HStack(spacing: 2) {
                ForEach(ViewMode.allCases) { m in
                    if m == .random {
                        Rectangle().fill(Theme.line).frame(width: 1, height: 22).padding(.horizontal, 4)
                    }
                    ViewSwitchButton(mode: m, active: model.mode == m) {
                        withAnimation(.spring(duration: 0.35)) { model.mode = m; model.row = nil; model.creatorOpen = nil; model.query = "" }
                    }
                }
            }
            .padding(4)
            .background(Theme.deep, in: Capsule())
            .overlay(Capsule().strokeBorder(Theme.line))
            Spacer(minLength: 0)
            HStack(spacing: 10) {
                VolumeFader()
                Button { model.quebecShown.toggle() } label: {
                    QuebecFlag(on: model.quebecShown).padding(.horizontal, 10).frame(height: 36)
                        .overlay(Capsule().strokeBorder(model.quebecShown ? Theme.quebecBlue : Theme.line))
                }
                .buttonStyle(.plain)
                .help(model.quebecShown ? "Québec content shows in Subscriptions" : "Québec content hidden from Subscriptions (\(model.hiddenQuebecCount))")
                Button { model.greyscale.toggle() } label: {
                    Image(systemName: "circle.lefthalf.filled")
                        .font(.system(size: 15, weight: .medium))
                        .frame(width: 36, height: 36)
                        .foregroundStyle(model.greyscale ? Theme.onAccent : Theme.text)
                        .background(model.greyscale ? Theme.accent : .clear, in: Circle())
                        .overlay(Circle().strokeBorder(Theme.line))
                }
                .buttonStyle(.plain)
                .help("Black-and-white thumbnails")
                UpdateButton()
            }
            .frame(width: 280, alignment: .trailing)
        }
        .padding(.horizontal, 28)
        .frame(height: 68)
        .background(TitleBarArea().ignoresSafeArea())
        .overlay(alignment: .bottom) { Rectangle().fill(Theme.line).frame(height: 1) }
    }
}

struct ViewSwitchButton: View {
    let mode: ViewMode
    let active: Bool
    let action: () -> Void
    @State private var hover = false
    var body: some View {
        Button(action: action) {
            HStack(spacing: 8) {
                if let e = mode.emoji { EmojiIcon(emoji: e, light: !active) } else { Image(systemName: mode.symbol).font(.system(size: 15, weight: .medium)) }
                if active { Text(mode.rawValue).font(Theme.body(13, .bold)).fixedSize() }
            }
            .padding(.horizontal, active ? 16 : 11)
            .frame(height: 38)
            .foregroundStyle(active ? Theme.onAccent : (hover ? Theme.text : Theme.muted))
            .background(active ? Theme.accent : (hover ? Theme.card : .clear), in: Capsule())
        }
        .buttonStyle(.plain)
        .onHover { hover = $0 }
        .help(mode.rawValue)
    }
}
