import SwiftUI
import AVKit
import PlazaCore

/// P01: the video fills the window; no top bar, no Québec flag, no speed control. Chapter strip on the progress bar,
/// SponsorBlock segments hatched and skipped automatically. Stream URLs are resolved here and never stored.
@MainActor @Observable
final class PlayerModel: Playback {
    enum State: Equatable { case resolving, playing, failed(String) }
    var state: State = .resolving
    var title = ""
    var channel = ""
    var duration: Double = 0
    var position: Double = 0
    var isPlaying = false
    var chapters: [YtDlp.Chapter] = []
    var skips: [SponsorBlock.Segment] = []
    var toast: String?
    /// Where the finger is on the progress bar while dragging.
    var scrub: Double?
    var pip: AVPictureInPictureController?
    var hasPiP: Bool { pip != nil }
    var failed: Bool { if case .failed = state { true } else { false } }
    var started: Bool { state == .playing }
    var subtitles: Bool?
    var aspect: Double?
    private var legible: (group: AVMediaSelectionGroup, option: AVMediaSelectionOption)?
    private var seeking = 0
    let player = AVPlayer()
    private var observer: Any?
    private var top: TopQualityAsset?       // the player holds its delegate weakly
    private var watchdog: Task<Void, Never>?
    private var stopped = false

    /// Patreon, Substack and Podcasts. Returns the video to play instead when a post links to YouTube or Vimeo.
    func startMember(_ item: Item, resumeAt: Double?) async -> Item? {
        title = item.title; channel = item.creator; duration = item.duration ?? 0
        do {
            switch try await MemberLibrary.resolve(item) {
            case .other(let o): return o
            case .asset(let asset, let headers, let options):
                await load(asset, headers: headers, options: options, pick: item.kind != .audio && MemberLibrary.isPlaylist(asset.url))
                var known = try? await top?.asset.load(.duration).seconds
                if known == nil { known = try await asset.load(.duration).seconds }
                let length = known ?? 0
                guard !stopped else { return nil }
                if length.isFinite, length > 0 { duration = length }
                observe()
                if let at = resumeAt, at > 5 { await player.seek(to: CMTime(seconds: at, preferredTimescale: 600)); position = at }
                guard !stopped else { return nil }
                player.play()
                isPlaying = true
                state = .playing
                await readChapters(asset)
                await readSubtitles()
            }
        } catch { state = .failed(Redact.text(error.localizedDescription)) }
        return nil
    }

    /// Subtitles in the language of this Mac, else the first there are. Off until asked for.
    private func readSubtitles() async {
        guard let item = player.currentItem, let group = try? await item.asset.loadMediaSelectionGroup(for: .legible), !stopped else { return }
        let all = AVMediaSelectionGroup.mediaSelectionOptions(from: group.options, withoutMediaCharacteristics: [.containsOnlyForcedSubtitles])
        guard let o = AVMediaSelectionGroup.mediaSelectionOptions(from: all, filteredAndSortedAccordingToPreferredLanguages: Locale.preferredLanguages).first ?? all.first else { return }
        legible = (group, o)
        subtitles = item.currentMediaSelection.selectedMediaOption(in: group) != nil
    }
    func toggleSubtitles() {
        guard let l = legible, let on = subtitles else { return }
        player.currentItem?.select(on ? nil : l.option, in: l.group)
        subtitles = !on
    }

    /// Chapters written into the file, as many podcasts have. Read after the sound has started: it can take a moment.
    private func readChapters(_ asset: AVURLAsset) async {
        var groups = (try? await asset.loadChapterMetadataGroups(bestMatchingPreferredLanguages: Locale.preferredLanguages)) ?? []
        // Podcast chapters rarely say which language they are in, and then the line above finds none.
        if groups.isEmpty, let any = try? await asset.load(.availableChapterLocales).first {
            groups = (try? await asset.loadChapterMetadataGroups(withTitleLocale: any, containingItemsWithCommonKeys: [.commonKeyTitle])) ?? []
        }
        var found: [YtDlp.Chapter] = []
        for g in groups {
            let title = AVMetadataItem.metadataItems(from: g.items, filteredByIdentifier: .commonIdentifierTitle).first
            let name = try? await title?.load(.stringValue)
            found.append(YtDlp.Chapter(title: name ?? "", start: g.timeRange.start.seconds, end: g.timeRange.end.seconds))
        }
        if found.count > 1, !stopped { chapters = found.filter { $0.start.isFinite && $0.end.isFinite } }
    }

    func start(_ item: Item, resumeAt: Double? = nil) async {
        title = item.title; channel = item.creator; duration = item.duration ?? 0
        do {
            let engine = try await YtDlp.current()
            let jar = FileManager.default.fileExists(atPath: YtDlp.youtubeJar.path) ? YtDlp.youtubeJar : nil
            async let segs = SponsorBlock().segments(for: item.sourceID, categories: SkipSettings.categories)
            // Anonymous first: signed-in requests only get split streams AVPlayer can't play (2026-12-06 finding).
            // The cookie jar is the fallback for sign-in-only videos (age-gate, members, bot check).
            var r: YtDlp.Resolved
            do { r = try await engine.resolve(item.sourceID, cookies: nil) }
            catch {
                guard let jar else { throw error }
                r = try await engine.resolve(item.sourceID, cookies: jar)
            }
            if case .split = r.stream, let jar, let signed = try? await engine.resolve(item.sourceID, cookies: jar) { r = signed }
            let url: URL, isHLS: Bool
            switch r.stream {
            case .hls(let u): url = u; isHLS = true
            case .progressive(let u): url = u; isHLS = false
            case .split: state = .failed("This video needs the second player engine (coming in milestone 4)."); return
            }
            chapters = r.chapters
            duration = r.duration ?? duration
            skips = await segs.filter { $0.actionType == "skip" }
            if chapters.isEmpty {
                chapters = await segs.filter { $0.actionType == "chapter" }
                    .map { YtDlp.Chapter(title: $0.description ?? "", start: $0.start, end: $0.end) }
            }
            guard !stopped else { return }
            await load(AVURLAsset(url: url), pick: isHLS)
            guard !stopped else { return }
            observe()
            if let at = resumeAt, at > 5 { await player.seek(to: CMTime(seconds: at, preferredTimescale: 600)); position = at }
            player.play()
            isPlaying = true
            state = .playing
            await readSubtitles()
        } catch {
            state = .failed(error.localizedDescription)
        }
    }

    /// Loads the highest resolution only. If this Mac can't play it, or the connection can't keep up, the player goes
    /// back to the whole stream and picks for itself.
    private func load(_ asset: AVURLAsset, headers: [String: String] = [:], options: [String: Any] = [:], pick: Bool) async {
        top = pick ? await TopQualityAsset.make(asset.url, headers: headers, options: options) : nil
        guard !stopped else { return }
        let item = AVPlayerItem(asset: top?.asset ?? asset)
        player.replaceCurrentItem(with: item)
        guard top != nil else { return }
        watchdog = Task { [weak self] in
            var waited = 0.0         // fades while it plays, so jumping around never adds up to "slow"
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(1))
                guard let self, !Task.isCancelled, self.player.currentItem === item else { return }
                if self.isPlaying, self.player.timeControlStatus == .waitingToPlayAtSpecifiedRate { waited += 1 } else { waited = max(0, waited - 0.25) }
                guard item.status == .failed || waited >= 8 else { continue }
                let was = self.isPlaying, at = self.player.currentTime(), slow = item.status != .failed
                self.top = nil
                self.player.replaceCurrentItem(with: AVPlayerItem(asset: asset))
                if at.isValid, at.seconds > 1 { await self.player.seek(to: at) }
                if was { self.player.play(); self.isPlaying = true }
                if slow { self.flash("Slow connection · quality on automatic") }
                return
            }
        }
    }

    private func observe() {
        observer = player.addPeriodicTimeObserver(forInterval: CMTime(seconds: 0.5, preferredTimescale: 600), queue: .main) { [weak self] t in
            MainActor.assumeIsolated {
                guard let self, self.seeking == 0 else { return }
                self.position = t.seconds
                if let s = self.player.currentItem?.presentationSize, s.width > 0, s.height > 0 {
                    let a = s.width / s.height
                    if abs(a - (self.aspect ?? 0)) > 0.005 { self.aspect = a }
                }
                // Follows the picture-in-picture window's own button, and the end of the video.
                if self.isPlaying != (self.player.rate != 0) { self.isPlaying = self.player.rate != 0 }
                if let s = self.skips.first(where: { t.seconds >= $0.start && t.seconds < $0.end - 0.5 }) {
                    self.player.seek(to: CMTime(seconds: s.end, preferredTimescale: 600))
                    self.flash("\(s.category == "sponsor" ? "Sponsor" : s.category == "selfpromo" ? "Self-promo" : "Reminder") skipped · \(Int(s.end - s.start)) s")
                }
            }
        }
    }

    func flash(_ s: String) {
        withAnimation { toast = s }
        Task { try? await Task.sleep(for: .seconds(2.5)); withAnimation { if toast == s { toast = nil } } }
    }

    func toggle() {
        guard state == .playing else { return }
        if !isPlaying, duration > 0, position >= duration - 0.5 { seek(to: 0) }       // play again from the start
        isPlaying ? player.pause() : player.play()
        isPlaying.toggle()
    }
    func seek(to s: Double) {
        guard state == .playing else { return }
        let to = clamped(s)
        position = to; seeking += 1
        player.seek(to: CMTime(seconds: to, preferredTimescale: 600)) { [weak self] _ in Task { @MainActor in self?.seeking -= 1 } }
    }
    func togglePiP() { if let pip { pip.isPictureInPictureActive ? pip.stopPictureInPicture() : pip.startPictureInPicture() } }

    func stop() {
        stopped = true
        watchdog?.cancel()
        top = nil
        if let observer { player.removeTimeObserver(observer) }
        observer = nil
        pip?.stopPictureInPicture()
        player.pause()
        player.replaceCurrentItem(with: nil)
    }
}

struct PlayerScreen: View {
    @Environment(AppModel.self) private var app
    let item: Item
    @State private var pm = PlayerModel()

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()
            VideoSurface(pm: pm).ignoresSafeArea()
            if item.kind == .audio, pm.state == .playing {
                VStack(spacing: 18) {
                    Thumbnail(item: item).frame(width: 420, height: 236)
                        .overlay { if item.thumbnail == nil, item.source != .podcasts { Image(systemName: "waveform").font(.system(size: 54)).foregroundStyle(Theme.muted) } }
                        .clipShape(RoundedRectangle(cornerRadius: Theme.radius, style: .continuous))
                    Text(item.title).font(Theme.display(16)).foregroundStyle(Theme.text).multilineTextAlignment(.center).frame(maxWidth: 620)
                }
                .allowsHitTesting(false)
            }
            switch pm.state {
            case .resolving:
                VStack(spacing: 14) { ProgressView().controlSize(.large).tint(Theme.accent); Text("Getting the stream…").font(Theme.body(14)).foregroundStyle(Theme.muted) }
            case .failed(let why):
                VStack(spacing: 14) {
                    Image(systemName: "exclamationmark.triangle").font(.system(size: 30)).foregroundStyle(Theme.accent)
                    Text(why).font(Theme.body(14)).foregroundStyle(Theme.text).multilineTextAlignment(.center).frame(maxWidth: 520)
                    if let u = item.pageURL {
                        PillButton(title: "Open on \(item.source.displayName)", symbol: "arrow.up.right.square") { NSWorkspace.shared.open(u) }
                    }
                }
            case .playing: EmptyView()
            }
            PlayerChrome(item: item, pm: pm, bar: !pm.failed, close: close)
        }
        .onChange(of: app.gain, initial: true) { pm.player.volume = Float(app.gain) }
        .task {
            guard item.source != .youtube else { return await pm.start(item, resumeAt: app.resumePoint(item)) }
            if let other = await pm.startMember(item, resumeAt: app.resumePoint(item)), app.playing == item { app.playing = other }
        }
        .task {
            // Save the spot every 10 s while playing (Resume).
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(10))
                if pm.state == .playing { app.record(item, position: pm.position, duration: pm.duration) }
            }
        }
        .onDisappear { if pm.state == .playing { app.record(item, position: pm.position, duration: pm.duration) }; pm.stop() }
    }

    private func close() {
        if pm.state == .playing { app.record(item, position: pm.position, duration: pm.duration) }
        pm.stop(); app.playing = nil
    }
}

struct ControlsBar: View {
    @Environment(AppModel.self) private var app
    @AppStorage("showTimeRemaining") private var remaining = false
    let pm: any Playback
    var video = true

    var body: some View {
        VStack(spacing: 10) {
            ChapterStrip(pm: pm)
            HStack(spacing: 12) {
                QueueButton(by: -1)
                if !pm.chapters.isEmpty { RoundIcon(symbol: "backward.fill", size: 40) { pm.chapter(-1) }.help("Previous chapter") }
                RoundIcon(symbol: "gobackward.10", size: 44) { pm.jump(-10) }
                RoundIcon(symbol: pm.isPlaying ? "pause.fill" : "play.fill", filled: true, size: 56) { pm.toggle() }
                RoundIcon(symbol: "goforward.10", size: 44) { pm.jump(10) }
                if !pm.chapters.isEmpty { RoundIcon(symbol: "forward.fill", size: 40) { pm.chapter(1) }.help("Next chapter") }
                QueueButton(by: 1)
                let at = pm.scrub ?? pm.position
                Button { remaining.toggle() } label: {
                    Text("\(remaining ? "-" + max(0, pm.duration - at).clock : at.clock) / \(pm.duration.clock)")
                        .font(Theme.body(13, .bold)).foregroundStyle(Theme.text).monospacedDigit()
                        .padding(8).contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help(remaining ? "Show time played" : "Show time left")
                Spacer()
                if let on = pm.subtitles {
                    RoundIcon(symbol: on ? "captions.bubble.fill" : "captions.bubble", size: 44) { pm.toggleSubtitles() }
                        .help(on ? "Subtitles off" : "Subtitles on")
                }
                if video, pm.hasPiP { RoundIcon(symbol: "pip.enter", size: 44) { pm.togglePiP() }.help("Picture in picture") }
            }
        }
        .padding(.horizontal, 26).padding(.vertical, 18)
        .background(Theme.bg.opacity(0.88), in: RoundedRectangle(cornerRadius: 28, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 28, style: .continuous).strokeBorder(Theme.line))
    }
}

/// Back or next in the row or playlist this was started from.
struct QueueButton: View {
    @Environment(AppModel.self) private var app
    let by: Int
    var body: some View {
        let to = app.neighbour(by)
        RoundIcon(symbol: by < 0 ? "backward.end.fill" : "forward.end.fill", size: 40) { app.step(by) }
            .disabled(to == nil).opacity(to == nil ? 0.35 : 1)
            .help(to.map { "\(by < 0 ? "Back to" : "Next"): \($0.title)" } ?? (by < 0 ? "First in this row" : "Last in this row"))
            .accessibilityLabel(by < 0 ? "Previous in playlist" : "Next in playlist")
    }
}

/// Progress bar made of chapters; SponsorBlock skips are hatched. Click or drag anywhere on it.
struct ChapterStrip: View {
    let pm: any Playback
    @State private var hover = false
    private let line: CGFloat = 11          // the bar's middle, inside a taller area that is easy to grab

    var body: some View {
        GeometryReader { geo in
            let total = max(pm.duration, 1)
            let w = geo.size.width
            let at = pm.scrub ?? pm.position
            let thick: CGFloat = hover || pm.scrub != nil ? 8 : 6
            let knob: CGFloat = hover || pm.scrub != nil ? 16 : 12
            ZStack(alignment: .topLeading) {
                Group {
                    Capsule().fill(Theme.line)
                    Capsule().fill(Theme.accent).frame(width: w * min(1, at / total))
                    ForEach(Array(pm.skips.enumerated()), id: \.offset) { _, s in
                        Rectangle().fill(Theme.muted.opacity(0.9))
                            .frame(width: max(3, w * (s.end - s.start) / total))
                            .offset(x: w * s.start / total)
                    }
                    ForEach(Array(pm.chapters.enumerated()), id: \.offset) { i, c in
                        if i > 0 { Rectangle().fill(Theme.bg).frame(width: 3).offset(x: w * c.start / total - 1.5) }
                    }
                }
                .frame(height: thick).offset(y: line - thick / 2)
                ForEach(Array(pm.chapters.enumerated()), id: \.offset) { _, c in
                    if (c.end - c.start) / total > 0.08 {
                        Text(c.title).font(Theme.body(11)).foregroundStyle(at >= c.start && at < c.end ? Theme.accent : Theme.muted)
                            .lineLimit(1).frame(width: w * (c.end - c.start) / total - 6, alignment: .leading)
                            .offset(x: w * c.start / total + 2, y: 22)
                    }
                }
                Circle().fill(Theme.text).frame(width: knob, height: knob)
                    .offset(x: min(max(0, w * at / total - knob / 2), w - knob), y: line - knob / 2)
            }
            .animation(.easeOut(duration: 0.15), value: hover)
            .contentShape(Rectangle())
            .onHover { hover = $0 }
            .gesture(DragGesture(minimumDistance: 0)
                .onChanged { if pm.duration > 0 { pm.scrub = total * min(max(0, $0.location.x / w), 1) } }
                .onEnded { _ in if let s = pm.scrub { pm.seek(to: s) }; pm.scrub = nil })
        }
        .frame(height: pm.chapters.isEmpty ? 24 : 38)
        .accessibilityElement()
        .accessibilityLabel("Position")
        .accessibilityValue("\(pm.position.clock) of \(pm.duration.clock)")
        .accessibilityAdjustableAction { pm.jump($0 == .increment ? 10 : -10) }
    }
}

/// AVPlayerLayer without AVPlayerView's built-in controls (which include a speed menu Adam doesn't want).
struct VideoSurface: NSViewRepresentable {
    let pm: PlayerModel
    func makeNSView(context: Context) -> NSView {
        let v = NSView()
        v.wantsLayer = true
        let l = AVPlayerLayer(player: pm.player)
        l.videoGravity = .resizeAspect
        l.autoresizingMask = [.layerWidthSizable, .layerHeightSizable]
        v.layer = CALayer()
        v.layer?.addSublayer(l)
        l.frame = v.bounds
        if AVPictureInPictureController.isPictureInPictureSupported() {
            let c = AVPictureInPictureController(playerLayer: l)
            Task { @MainActor in pm.pip = c }
        }
        return v
    }
    func updateNSView(_ nsView: NSView, context: Context) {
        nsView.layer?.sublayers?.first?.frame = nsView.bounds
    }
}
