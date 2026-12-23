import SwiftUI
import AppKit

/// The shared update button of Adam's apps (Crate's `app-self-update` pattern): nothing while up to date,
/// an amber up-arrow when a newer release exists (version + notes on hover), "Updating…" while it installs.
struct UpdateToolbarItem: View {
    @Environment(Updater.self) private var updater

    var body: some View {
        switch updater.phase {
        case .available:
            Button { Task { await updater.install(resumeQuery: "") } } label: {
                Image(systemName: "arrow.up")
                    .font(.system(size: 15, weight: .bold))
                    .frame(width: 36, height: 36)
                    .foregroundStyle(Theme.onAccent)
                    .background(Theme.accent, in: Circle())
            }
            .buttonStyle(.plain)
            .help(whatsNew)
        case .downloading, .installing:
            ProgressView(value: updater.progress).progressViewStyle(.circular).controlSize(.small)
                .frame(width: 36, height: 36)
                .help("A new version is being prepared in the background")
        case .failed(let why):
            Image(systemName: "exclamationmark.triangle").foregroundStyle(Theme.accent).frame(width: 36, height: 36)
                .help("Update problem: \(why)")
        default:
            EmptyView()
        }
    }

    private var whatsNew: String {
        let notes = (updater.latest?.notes ?? "")
            .split(separator: "\n")
            .map { $0.trimmingCharacters(in: .whitespaces).trimmingCharacters(in: CharacterSet(charactersIn: "-*• ")) }
            .filter { !$0.isEmpty }
            .prefix(12)
            .map { "• " + $0 }
        let head = "Plaza \(updater.latest?.version ?? "") — click to update and restart"
        return ([head, "What's new:"] + (notes.isEmpty ? [] : Array(notes))).joined(separator: "\n")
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
            Task { await updater.check() }
        }
    }
}
