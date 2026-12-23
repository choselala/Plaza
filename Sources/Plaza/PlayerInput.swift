import AppKit
import SwiftUI

/// What the keyboard and mouse do in a player.
struct PlayerActions {
    var toggle: () -> Void
    var jump: (Double) -> Void
    var volume: (Double) -> Void
    var close: () -> Void
}

/// Keyboard, mouse and fading controls, the same in every player. It listens on the window, not on a view, so it also
/// works when Vimeo's or PBS's own player has the focus.
///   space, right-click: pause or play · double-click: full screen · ←/→: 10 s · ↑/↓: volume
///   Esc: one step back (leave full screen, then the player) · 2 s without the mouse: controls fade
struct PlayerInput: NSViewRepresentable {
    @Binding var controls: Bool
    /// False while loading or showing a problem: then the controls stay.
    var mayHide: Bool
    let actions: PlayerActions

    func makeCoordinator() -> Coordinator { Coordinator(self) }
    func makeNSView(context: Context) -> NSView { Probe(context.coordinator) }
    func updateNSView(_ v: NSView, context: Context) { context.coordinator.parent = self }
    static func dismantleNSView(_ v: NSView, coordinator: Coordinator) { coordinator.stop() }

    static func toggleFullScreen(_ w: NSWindow?) { w?.toggleFullScreen(nil) }

    private final class Probe: NSView {
        let c: Coordinator
        init(_ c: Coordinator) { self.c = c; super.init(frame: .zero) }
        required init?(coder: NSCoder) { nil }
        override func viewDidMoveToWindow() { if let window { c.start(window) } }
        override func hitTest(_ p: NSPoint) -> NSView? { nil }
    }

    @MainActor final class Coordinator {
        var parent: PlayerInput
        private weak var window: NSWindow?
        private var monitor: Any?
        private var timer: Timer?
        private var lastMouse = NSEvent.mouseLocation
        private var lastTouch = Date()
        init(_ p: PlayerInput) { parent = p }

        func start(_ w: NSWindow) {
            stop()
            window = w; lastTouch = Date()
            monitor = NSEvent.addLocalMonitorForEvents(matching: [.keyDown, .leftMouseDown, .rightMouseDown]) { [weak self] e in
                MainActor.assumeIsolated { self?.handle(e) ?? false } ? nil : e
            }
            timer = Timer.scheduledTimer(withTimeInterval: 0.15, repeats: true) { [weak self] _ in MainActor.assumeIsolated { self?.tick() } }
        }

        func stop() {
            if let monitor { NSEvent.removeMonitor(monitor) }
            monitor = nil
            timer?.invalidate(); timer = nil
            titleBar(1)
        }

        private func touch() {
            lastTouch = Date()
            if !parent.controls { parent.controls = true }
            titleBar(1)
        }

        private func tick() {
            guard let window else { return }
            let m = NSEvent.mouseLocation
            if m != lastMouse { lastMouse = m; if window.frame.contains(m) { touch() } }
            if NSEvent.pressedMouseButtons != 0 || !parent.mayHide || window.attachedSheet != nil { return touch() }
            guard parent.controls, Date().timeIntervalSince(lastTouch) >= 2 else { return }
            parent.controls = false
            titleBar(0)
            if window.isKeyWindow, window.frame.contains(m) { NSCursor.setHiddenUntilMouseMoves(true) }
        }

        /// The red, yellow and green buttons fade along; in full screen macOS looks after them.
        private func titleBar(_ alpha: CGFloat) {
            guard let bar = window?.standardWindowButton(.closeButton)?.superview, bar.alphaValue != alpha else { return }
            NSAnimationContext.runAnimationGroup { $0.duration = 0.3; bar.animator().alphaValue = alpha }
        }

        /// True when the event was for the player and goes no further.
        private func handle(_ e: NSEvent) -> Bool {
            guard let window, e.window === window, window.attachedSheet == nil else { return false }
            switch e.type {
            case .keyDown:
                guard e.modifierFlags.isDisjoint(with: [.command, .control, .option]) else { return false }
                let a = parent.actions
                switch e.keyCode {
                case 49: if !e.isARepeat { a.toggle() }
                case 53: if window.styleMask.contains(.fullScreen) { PlayerInput.toggleFullScreen(window) } else { a.close() }
                case 123: a.jump(-10)
                case 124: a.jump(10)
                case 125: a.volume(-0.05)
                case 126: a.volume(0.05)
                default: return false
                }
                touch()
                return true
            case .rightMouseDown:
                parent.actions.toggle(); touch()
                return true
            case .leftMouseDown:
                touch()
                return false
            default: return false
            }
        }
    }
}

/// Double-clicking the top of the window zooms it, or minimizes it, as chosen in System Settings → Desktop & Dock.
/// Plaza draws its own top edge, so macOS doesn't do this by itself.
@MainActor enum TitleBarZoom {
    private static var monitor: Any?
    static func install() {
        guard monitor == nil else { return }
        monitor = NSEvent.addLocalMonitorForEvents(matching: .leftMouseDown) { e in
            MainActor.assumeIsolated {
                guard e.clickCount == 2, let w = e.window, w.titleVisibility == .hidden, !w.styleMask.contains(.fullScreen), w.attachedSheet == nil,
                      let h = w.contentView?.bounds.height, e.locationInWindow.y > h - 30, e.locationInWindow.x > 80 else { return e }
                act(w)
                return nil
            }
        }
    }
    static func act(_ w: NSWindow) {
        switch UserDefaults.standard.string(forKey: "AppleActionOnDoubleClick") {
        case "None": break
        case "Minimize": w.performMiniaturize(nil)
        default: w.performZoom(nil)
        }
    }
}

/// The empty parts of the top bar behave like a title bar: drag to move the window, double-click to zoom.
struct TitleBarArea: NSViewRepresentable {
    func makeNSView(context: Context) -> NSView { Area() }
    func updateNSView(_ v: NSView, context: Context) {}
    private final class Area: NSView {
        override func mouseDown(with e: NSEvent) {
            guard let window else { return }
            if e.clickCount == 2 { TitleBarZoom.act(window) } else { window.performDrag(with: e) }
        }
    }
}
