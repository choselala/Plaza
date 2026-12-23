import AppKit
import PlazaCore
import SwiftUI

/// While a video plays the window has the video's own shape, so there are no black bars, also while Adam resizes it.
/// Leaving the player gives back the size it had before. `aspect` is width ÷ height, nil when no video is showing.
/// In full screen the shape of the screen decides; the window is fitted when it comes back.
struct WindowFit: NSViewRepresentable {
    let aspect: Double?

    func makeCoordinator() -> Coordinator { Coordinator() }
    func makeNSView(context: Context) -> NSView { Probe(context.coordinator) }
    func updateNSView(_ v: NSView, context: Context) { context.coordinator.show(aspect) }

    private final class Probe: NSView {
        let c: Coordinator
        init(_ c: Coordinator) { self.c = c; super.init(frame: .zero) }
        required init?(coder: NSCoder) { nil }
        override func viewDidMoveToWindow() { if let window { c.start(window) } }
        override func hitTest(_ p: NSPoint) -> NSView? { nil }
    }

    @MainActor final class Coordinator {
        private weak var window: NSWindow?
        private var aspect: Double?
        private var before: NSSize?         // the window's size outside the player
        private var watching: [NSObjectProtocol] = []

        func start(_ w: NSWindow) {
            guard window !== w else { return }
            window = w
            watching.forEach(NotificationCenter.default.removeObserver)
            // A fixed shape would also hold in full screen, so it is let go on the way in.
            watching = [(NSWindow.willEnterFullScreenNotification, false), (NSWindow.didExitFullScreenNotification, true)].map { name, back in
                NotificationCenter.default.addObserver(forName: name, object: w, queue: .main) { [weak self] _ in
                    MainActor.assumeIsolated { if back { self?.apply() } else { self?.free() } }
                }
            }
            apply()
        }

        func show(_ a: Double?) {
            guard a != aspect else { return }
            aspect = a
            // After SwiftUI has changed the window's smallest size, which differs between Home and the player.
            DispatchQueue.main.async { self.apply() }
        }

        private func free() { window?.contentResizeIncrements = NSSize(width: 1, height: 1) }     // also clears the fixed shape

        private func apply() {
            guard let w = window, !w.styleMask.contains(.fullScreen), let screen = (w.screen ?? NSScreen.main)?.visibleFrame else { return }
            if let aspect {
                if before == nil { before = w.frame.size }
                w.contentAspectRatio = NSSize(width: aspect * 1000, height: 1000)
                w.setFrame(FitFrame.video(aspect, in: w.frame, screen: screen), display: true, animate: true)
            } else if let size = before {
                before = nil
                free()
                w.setFrame(FitFrame.place(size, around: w.frame, screen: screen), display: true, animate: true)
            }
        }
    }
}
