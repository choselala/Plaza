import SwiftUI
import AppKit

/// The round update button beside Québec and B/W. Always there: click to check.
/// Green tick for 5 s = up to date · pulsing maroon = click to install · blue = click to restart into the new version.
struct UpdateButton: View {
    @Environment(Updater.self) private var updater
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private struct Look { var symbol: String; var fill: Color?; var pulse = false; var help: String }

    private var look: Look {
        switch updater.phase {
        case .idle, .checking:
            return updater.justConfirmed ? Look(symbol: "checkmark", fill: Theme.color(0x3f8f4f), help: "Up to date · \(updater.versionText)")
                : Look(symbol: "arrow.triangle.2.circlepath", help: "Check for updates")
        case .available(let n): return Look(symbol: "arrow.down", fill: Theme.color(0x9b1b3c), pulse: true, help: "Click to install\n" + list(n))
        case .building(let n): return Look(symbol: "", fill: Theme.color(0x9b1b3c), help: "Preparing the new version…\n" + list(n))
        case .ready(let n): return Look(symbol: "arrow.clockwise", fill: Theme.color(0x2f6fde), help: "Restart to update\n" + list(n) + "\n(Or just quit: it installs then.)")
        case .unavailable(let why), .failed(let why): return Look(symbol: "exclamationmark.triangle", help: "\(why). Click to try again.")
        }
    }
    private func list(_ notes: [String]) -> String { notes.prefix(8).map { "• " + $0 }.joined(separator: "\n") }
    private var busy: Bool {
        if case .building = updater.phase { return true }
        return updater.phase == .checking
    }

    var body: some View {
        let l = look
        Button(action: click) {
            ZStack {
                if let fill = l.fill {
                    Circle().fill(fill)
                        .phaseAnimator(l.pulse && !reduceMotion ? [1.0, 0.45] : [1.0]) { v, o in v.opacity(o) } animation: { _ in .easeInOut(duration: 0.9) }
                        .id(l.pulse)
                }
                if busy { ProgressView().controlSize(.small) }
                else { Image(systemName: l.symbol).font(.system(size: 14, weight: .semibold)).foregroundStyle(l.fill == nil ? Theme.text : .white) }
            }
            .frame(width: 36, height: 36)
            .overlay(Circle().strokeBorder(l.fill == nil ? Theme.line : .clear))
            .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .disabled(busy)
        .animation(.easeInOut(duration: 0.25), value: updater.phase)
        .animation(.easeInOut(duration: 0.25), value: updater.justConfirmed)
        .help(l.help)
        .accessibilityLabel(l.help)
    }

    private func click() {
        switch updater.phase {
        case .available: Task { await updater.prepare() }
        case .ready: updater.restart()
        default: Task { await updater.check(asked: true) }
        }
    }
}

struct CheckForUpdatesButton: View {
    let updater: Updater
    @Environment(\.openSettings) private var openSettings
    var body: some View {
        Button("Check for Updates…") {
            UserDefaults.standard.set("updates", forKey: "settingsTab")
            openSettings()
            NSApp.activate()
            Task { await updater.check(asked: true) }
        }
    }
}
