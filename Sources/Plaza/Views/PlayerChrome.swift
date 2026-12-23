import AppKit
import PlazaCore
import SwiftUI

/// What Plaza's control bar needs from whatever is playing: AVPlayer, or Vimeo's and PBS's own players behind it.
@MainActor protocol Playback: AnyObject, Observable {
    var position: Double { get }
    var duration: Double { get }
    var isPlaying: Bool { get }
    /// True once it has really started; until then the controls stay and a site's own page can be clicked.
    var started: Bool { get }
    var chapters: [YtDlp.Chapter] { get }
    var skips: [SponsorBlock.Segment] { get }
    /// Where the finger is on the progress bar while dragging.
    var scrub: Double? { get set }
    /// Nil when there are none.
    var subtitles: Bool? { get }
    var hasPiP: Bool { get }
    /// The picture's width ÷ height, once known.
    var aspect: Double? { get }
    var toast: String? { get }
    func toggle()
    func seek(to s: Double)
    func toggleSubtitles()
    func togglePiP()
}

extension Playback {
    var skips: [SponsorBlock.Segment] { [] }
    var hasPiP: Bool { false }
    var toast: String? { nil }
    func togglePiP() {}
    func clamped(_ s: Double) -> Double { min(max(0, s), duration > 0 ? duration : .greatestFiniteMagnitude) }
    func jump(_ by: Double) { seek(to: position + by) }
    func chapter(_ by: Int) {
        let starts = chapters.map(\.start)
        if let to = by > 0 ? ChapterSteps.next(starts, from: position) : ChapterSteps.previous(starts, from: position) { seek(to: to) }
    }
}

/// Everything over a playing video, the same for every source: back, title and volume on top, the control bar below,
/// the keyboard and mouse, and fading away.
struct PlayerChrome<Extra: View>: View {
    @Environment(AppModel.self) private var app
    let item: Item
    let pm: any Playback
    /// False when there is a problem on screen instead of a video.
    var bar = true
    let close: () -> Void
    @ViewBuilder var extra: Extra
    @State private var controls = true

    var body: some View {
        ZStack {
            // Over a site's own player too, so a click means the same everywhere. Not before it has started: the page may ask something.
            if bar, pm.started { ClickSurface() }
            VStack {
                HStack(spacing: 14) {
                    RoundIcon(symbol: "chevron.left", size: 44) { close() }.help("Back")
                    VStack(alignment: .leading, spacing: 2) {
                        Text(item.title).font(Theme.display(14)).foregroundStyle(Theme.text).lineLimit(1)
                        Text("\(item.creator) · \(item.source.displayName)").font(Theme.body(12)).foregroundStyle(Theme.muted)
                    }
                    .padding(.horizontal, 18).padding(.vertical, 10)
                    .background(Theme.bg.opacity(0.85), in: RoundedRectangle(cornerRadius: 18, style: .continuous))
                    Spacer()
                    extra
                    PlayerVolume()
                }
                Spacer()
                if bar { ControlsBar(pm: pm, video: item.kind != .audio) }
            }
            .padding(24)
            .opacity(controls ? 1 : 0).allowsHitTesting(controls)
            .animation(.easeOut(duration: 0.3), value: controls)
            if let t = pm.toast {
                Label(t, systemImage: "forward.fill").font(Theme.body(12, .bold)).foregroundStyle(Theme.text)
                    .padding(.horizontal, 16).frame(height: 38)
                    .background(Theme.bg.opacity(0.85), in: Capsule())
                    .frame(maxHeight: .infinity, alignment: .top).padding(.top, 27)
                    .transition(.move(edge: .top).combined(with: .opacity))
                    .allowsHitTesting(false)
            }
            Color.clear.allowsHitTesting(false)
                .onChange(of: pm.aspect, initial: true) {
                    // Until the next video's shape is known the window keeps the last one.
                    if item.kind == .audio { app.videoShape = nil } else if let a = pm.aspect, a > 0.3, a < 4 { app.videoShape = a }
                }
            PlayerInput(controls: $controls, mayHide: bar && pm.started,
                        actions: PlayerActions(toggle: { pm.toggle() }, jump: { pm.jump($0) },
                                               volume: { app.setVolume(app.volume + $0) }, close: close))
                .allowsHitTesting(false)
        }
    }
}

extension PlayerChrome where Extra == EmptyView {
    init(item: Item, pm: any Playback, bar: Bool = true, close: @escaping () -> Void) {
        self.init(item: item, pm: pm, bar: bar, close: close) { EmptyView() }
    }
}

/// The picture itself: double-click for full screen. Right-click and keys are in `PlayerInput`.
private struct ClickSurface: NSViewRepresentable {
    func makeNSView(context: Context) -> NSView { Surface() }
    func updateNSView(_ v: NSView, context: Context) {}
    private final class Surface: NSView {
        override func mouseDown(with e: NSEvent) { if e.clickCount == 2 { PlayerInput.toggleFullScreen(window) } }
    }
}
