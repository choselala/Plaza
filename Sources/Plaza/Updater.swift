import Foundation
import Observation
import AppKit
import PlazaCore

/// Updates from the Mac's own checkout, like Release Feed: looks at GitHub's main every 5 minutes, and on a click pulls and
/// builds the new version there, signed with this Mac's identity so the Keychain and Full Disk Access carry over.
/// It builds beside the running copy; a second click (or quitting) swaps it in.
@MainActor @Observable
final class Updater {
    enum Phase: Equatable {
        case idle, checking
        case available([String])        // newer commits on main: their first lines
        case building([String])
        case ready([String])            // built, waiting for a restart
        case unavailable(String)        // can't tell: offline, local edits, not a build from main
        case failed(String)
    }

    private(set) var phase: Phase = .idle
    private(set) var lastChecked: Date?
    /// True for 5 seconds after a check the user asked for found nothing new.
    private(set) var justConfirmed = false

    let currentVersion = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "?"
    let currentBuild = Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "?"
    var versionText: String { "\(currentVersion) (\(currentBuild))" }
    private let builtCommit = Bundle.main.object(forInfoDictionaryKey: "PlazaCommit") as? String ?? ""
    private let repo = Bundle.main.object(forInfoDictionaryKey: "PlazaRepo") as? String ?? ""

    @ObservationIgnored private var started = false
    @ObservationIgnored private var readyApp: URL?
    @ObservationIgnored private var installing = false
    @ObservationIgnored private var confirmTask: Task<Void, Never>?
    /// Set by the main window: true when nothing is playing (for the check-now "install" signal).
    @ObservationIgnored var isIdle: () -> Bool = { true }
    @ObservationIgnored private var autoInstall = false
    @ObservationIgnored private var triggerSeen = Date.distantPast

    /// "Check now" signal shared by all of Adam's apps: a script touches this file (over ssh);
    /// every app sees it within a second (file watch; 60 s fallback) and checks right away. Text containing "install" = install once idle.
    static let triggerFile = FileManager.default.homeDirectoryForCurrentUser
        .appendingPathComponent("Library/Application Support/AppUpdates/check-now")
    static func triggerDate() -> Date? {
        (try? FileManager.default.attributesOfItem(atPath: triggerFile.path))?[.modificationDate] as? Date
    }
    static func triggerWantsInstall() -> Bool {
        ((try? String(contentsOf: triggerFile, encoding: .utf8)) ?? "").lowercased().contains("install")
    }

    /// Checks shortly after launch and then every 5 minutes; watches the check-now file in real time
    /// (plus a 60 s fallback, which also drives the idle auto-install).
    func start() {
        guard !started else { return }
        started = true
        NotificationCenter.default.addObserver(forName: NSApplication.willTerminateNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.swapIn(relaunch: false) }
        }
        Task {
            try? await Task.sleep(for: .seconds(3))
            while true {
                await check()
                try? await Task.sleep(for: .seconds(5 * 60))
            }
        }
        triggerSeen = Self.triggerDate() ?? Date()
        watchTrigger()
        Task {
            while true {
                try? await Task.sleep(for: .seconds(60))
                await triggerChanged()
                await autoInstallIfIdle()
            }
        }
    }

    private func autoInstallIfIdle() async {
        guard autoInstall else { return }
        if case .available = phase { await prepare() }
        if case .ready = phase, isIdle() { autoInstall = false; restart() }
    }

    /// The signal file changed (or the minute timer asks): check GitHub now if it's newer than the last one seen.
    func triggerChanged() async {
        guard let d = Self.triggerDate(), d > triggerSeen else { return }
        triggerSeen = d
        autoInstall = Self.triggerWantsInstall()
        await check()
        await autoInstallIfIdle()
    }

    /// Real time: watch the check-now file itself (a folder watch misses `echo > file`), so a ping after a push
    /// (the shared git hook → ping-all-macs.sh) lights up Restart to Update within seconds.
    @ObservationIgnored private var watcher: DispatchSourceFileSystemObject?
    private func watchTrigger() {
        watcher?.cancel(); watcher = nil
        let f = Self.triggerFile
        if !FileManager.default.fileExists(atPath: f.path) {
            try? FileManager.default.createDirectory(at: f.deletingLastPathComponent(), withIntermediateDirectories: true)
            try? Data("check\n".utf8).write(to: f)
            triggerSeen = Self.triggerDate() ?? Date()
        }
        let fd = open(f.path, O_EVTONLY)
        guard fd >= 0 else { return }
        let src = DispatchSource.makeFileSystemObjectSource(fileDescriptor: fd, eventMask: [.write, .extend, .attrib, .delete, .rename], queue: .main)
        src.setEventHandler { [weak self, weak src] in
            let ev = src?.data ?? []
            let gone = ev.contains(.delete) || ev.contains(.rename)
            Task { @MainActor in
                try? await Task.sleep(nanoseconds: 300_000_000)
                if gone { self?.watchTrigger() }   // replaced: watch the new file
                await self?.triggerChanged()
            }
        }
        src.setCancelHandler { close(fd) }
        src.resume()
        watcher = src
    }

    // MARK: Check

    /// `asked`: the user clicked, so say so when there's nothing new.
    func check(asked: Bool = false) async {
        switch phase {
        case .checking, .building, .ready: return
        default: break
        }
        let before = phase
        if asked { phase = .checking }          // the 5-minute check changes nothing on screen until it has an answer
        let result = await look()
        if case .building = phase { return }    // clicked meanwhile
        lastChecked = Date()
        // A failed background check keeps an update that was already found.
        if !asked, case .unavailable = result, case .available = before { return }
        phase = result
        if asked, result == .idle { confirm() }
    }

    private func confirm() {
        confirmTask?.cancel()
        justConfirmed = true
        confirmTask = Task {
            try? await Task.sleep(for: .seconds(5))
            if !Task.isCancelled { justConfirmed = false }
        }
    }

    private func look() async -> Phase {
        guard !repo.isEmpty, !builtCommit.isEmpty, FileManager.default.fileExists(atPath: repo + "/.git") else {
            return .unavailable("This copy wasn't built from the Plaza folder")
        }
        do {
            guard try await git("rev-parse", "--abbrev-ref", "HEAD").line == "main" else { return .unavailable("The Plaza folder isn't on main") }
            guard try await git("fetch", "-q", "origin", "main").ok else { return .unavailable("Couldn't reach GitHub") }
            let remote = try await git("rev-parse", "origin/main").line
            guard remote != builtCommit, try await git("merge-base", "--is-ancestor", builtCommit, remote).ok else { return .idle }
            // Notes and tools don't change the app.
            let files = try await git("diff", "--name-only", builtCommit, remote).text.split(separator: "\n")
            if files.allSatisfy({ $0.hasSuffix(".md") }) { return .idle }
            // Never over work in progress.
            let edits = try await git("status", "--porcelain", "--untracked-files=no").line
            let ahead = try await git("rev-list", "--count", "origin/main..HEAD").line
            guard edits.isEmpty, ahead == "0" else { return .unavailable("The Plaza folder has unsaved changes") }
            let notes = try await git("log", "--no-merges", "--format=%s", "\(builtCommit)..\(remote)").text.split(separator: "\n").map(String.init)
            return .available(notes.isEmpty ? ["Behind-the-scenes improvements"] : notes)
        } catch { return .unavailable(Redact.text(error.localizedDescription)) }
    }

    // MARK: Install

    /// First click: pull and build. The running copy isn't touched.
    func prepare() async {
        guard case .available(let notes) = phase else { return }
        phase = .building(notes)
        do {
            guard try await git("merge", "--ff-only", "-q", "origin/main").ok else { phase = .failed("Couldn't bring the Plaza folder up to date"); return }
            let r = try await Shell.run(URL(fileURLWithPath: "/bin/bash"), [repo + "/build.sh"],
                                        env: Self.env.merging(["PLAZA_APP_OUT": "build/next"]) { $1 }, timeout: 900)
            let app = URL(fileURLWithPath: repo + "/build/next/Plaza.app")
            guard r.ok, FileManager.default.fileExists(atPath: app.path) else {
                let why = (r.text + r.stderr).split(separator: "\n").last { $0.contains("error") } ?? "see Terminal: ./build.sh"
                phase = .failed("The update didn't build: \(Redact.text(String(why.prefix(160))))"); return
            }
            guard try await Shell.run(URL(fileURLWithPath: "/usr/bin/codesign"), ["--verify", "--deep", "--strict", app.path]).ok else {
                phase = .failed("The new build isn't signed properly"); return
            }
            readyApp = app
            phase = .ready(notes)
        } catch { phase = .failed(Redact.text(error.localizedDescription)) }
    }

    /// Second click: quit, swap, reopen.
    func restart() {
        guard swapIn(relaunch: true) else { return }
        NSApp.terminate(nil)
    }

    /// A small detached script waits for this process to quit, then replaces the bundle. If the copy fails, the old one goes back.
    @discardableResult
    private func swapIn(relaunch: Bool) -> Bool {
        guard !installing, let app = readyApp else { return false }
        let script = """
        while kill -0 "$1" 2>/dev/null; do sleep 0.2; done
        rm -rf "$3.old"; mv "$3" "$3.old" || exit 1
        if /usr/bin/ditto "$2" "$3"; then rm -rf "$3.old"; else rm -rf "$3"; mv "$3.old" "$3"; fi
        [ "$4" = open ] && open "$3"
        """
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/bin/bash")
        p.arguments = ["-c", script, "plaza-update", "\(ProcessInfo.processInfo.processIdentifier)", app.path, Bundle.main.bundleURL.path, relaunch ? "open" : ""]
        p.standardOutput = FileHandle.nullDevice; p.standardError = FileHandle.nullDevice
        do { try p.run() } catch { phase = .failed("Couldn't start the installer"); return false }
        installing = true
        return true
    }

    // MARK: Helpers

    private static let env = ["GIT_TERMINAL_PROMPT": "0", "PATH": "/usr/bin:/bin:/usr/sbin:/sbin"]
    private func git(_ args: String...) async throws -> Shell.Result {
        try await Shell.run(URL(fileURLWithPath: "/usr/bin/git"), ["-C", repo] + args, env: Self.env, timeout: 60)
    }
}

private extension Shell.Result {
    var line: String { text.trimmingCharacters(in: .whitespacesAndNewlines) }
}
