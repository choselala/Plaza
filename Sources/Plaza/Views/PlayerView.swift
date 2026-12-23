import SwiftUI
import AVKit
import PlazaCore

/// P01: the video fills the window; no top bar, no Québec flag, no speed control. Chapter strip on the progress bar,
/// SponsorBlock segments hatched and skipped automatically. Stream URLs are resolved here and never stored.
@MainActor @Observable
final class PlayerModel {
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
            }
        } catch { state = .failed(Redact.text(error.localizedDescription)) }
        return nil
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
                let at = self.player.currentTime(), slow = item.status != .failed
                self.top = nil
                self.player.replaceCurrentItem(with: AVPlayerItem(asset: asset))
                if at.isValid, at.seconds > 1 { await self.player.seek(to: at) }
                if self.isPlaying { self.player.play() }
                if slow { self.flash("Slow connection · quality on automatic") }
                return
            }
        }
    }

    private func observe() {
        observer = player.addPeriodicTimeObserver(forInterval: CMTime(seconds: 0.5, preferredTimescale: 600), queue: .main) { [weak self] t in
            MainActor.assumeIsolated {
                guard let self else { return }
                self.position = t.seconds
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

    func toggle() { isPlaying ? player.pause() : player.play(); isPlaying.toggle() }
    func jump(_ by: Double) { seek(to: max(0, position + by)) }
    func seek(to s: Double) { player.seek(to: CMTime(seconds: s, preferredTimescale: 600)); position = s }

    func stop() {
        stopped = true
        watchdog?.cancel()
        top = nil
        if let observer { player.removeTimeObserver(observer) }
        observer = nil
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
            VideoSurface(player: pm.player)
            if item.kind == .audio, pm.state == .playing {
                VStack(spacing: 18) {
                    Thumbnail(item: item).frame(width: 420, height: 236)
                        .overlay { if item.thumbnail == nil, item.source != .podcasts { Image(systemName: "waveform").font(.system(size: 54)).foregroundStyle(Theme.muted) } }
                        .clipShape(RoundedRectangle(cornerRadius: Theme.radius, style: .continuous))
                    Text(item.title).font(Theme.display(16)).foregroundStyle(Theme.text).multilineTextAlignment(.center).frame(maxWidth: 620)
                }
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
            VStack {
                HStack(spacing: 14) {
                    RoundIcon(symbol: "chevron.left", size: 44) { close() }.help("Back")
                    VStack(alignment: .leading, spacing: 2) {
                        Text(pm.title).font(Theme.display(14)).foregroundStyle(Theme.text).lineLimit(1)
                        Text("\(pm.channel) · \(item.source.displayName)").font(Theme.body(12)).foregroundStyle(Theme.muted)
                    }
                    .padding(.horizontal, 18).padding(.vertical, 10)
                    .background(Theme.bg.opacity(0.85), in: RoundedRectangle(cornerRadius: 18, style: .continuous))
                    Spacer()
                    if let t = pm.toast {
                        Label(t, systemImage: "forward.fill").font(Theme.body(12, .bold)).foregroundStyle(Theme.text)
                            .padding(.horizontal, 16).frame(height: 38)
                            .background(Theme.bg.opacity(0.85), in: Capsule())
                            .transition(.move(edge: .top).combined(with: .opacity))
                    }
                    PlayerVolume()
                }
                Spacer()
                ControlsBar(pm: pm)
            }
            .padding(24)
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
        .onExitCommand { close() }
        .onKeyPress(.upArrow) { app.setVolume(app.volume + 0.05); return .handled }
        .onKeyPress(.downArrow) { app.setVolume(app.volume - 0.05); return .handled }
        .onKeyPress(.space) { pm.toggle(); return .handled }
        .onKeyPress(.leftArrow) { pm.jump(-10); return .handled }
        .onKeyPress(.rightArrow) { pm.jump(10); return .handled }
    }

    private func close() {
        if pm.state == .playing { app.record(item, position: pm.position, duration: pm.duration) }
        pm.stop(); app.playing = nil
    }
}

struct ControlsBar: View {
    @Bindable var pm: PlayerModel
    var body: some View {
        VStack(spacing: 16) {
            ChapterStrip(pm: pm)
            HStack(spacing: 12) {
                RoundIcon(symbol: "gobackward.10", size: 44) { pm.jump(-10) }
                RoundIcon(symbol: pm.isPlaying ? "pause.fill" : "play.fill", filled: true, size: 56) { pm.toggle() }
                RoundIcon(symbol: "goforward.10", size: 44) { pm.jump(10) }
                Text("\(pm.position.clock) / \(pm.duration.clock)").font(Theme.body(13, .bold)).foregroundStyle(Theme.text).monospacedDigit()
                    .padding(.leading, 8)
                Spacer()
                RoundIcon(symbol: "pip.enter", size: 44) {}.help("Picture in picture")
                RoundIcon(symbol: "airplayvideo", size: 44) {}.help("AirPlay")
            }
        }
        .padding(.horizontal, 26).padding(.vertical, 22)
        .background(Theme.bg.opacity(0.88), in: RoundedRectangle(cornerRadius: 28, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 28, style: .continuous).strokeBorder(Theme.line))
    }
}

/// Progress bar made of chapters; SponsorBlock skips are hatched. Click anywhere to seek.
struct ChapterStrip: View {
    @Bindable var pm: PlayerModel
    var body: some View {
        GeometryReader { geo in
            let total = max(pm.duration, 1)
            let w = geo.size.width
            ZStack(alignment: .topLeading) {
                Capsule().fill(Theme.line).frame(height: 6)
                Capsule().fill(Theme.accent).frame(width: w * pm.position / total, height: 6)
                ForEach(Array(pm.skips.enumerated()), id: \.offset) { _, s in
                    Rectangle().fill(Theme.muted.opacity(0.9))
                        .frame(width: max(3, w * (s.end - s.start) / total), height: 6)
                        .offset(x: w * s.start / total)
                }
                ForEach(Array(pm.chapters.enumerated()), id: \.offset) { i, c in
                    if i > 0 { Rectangle().fill(Theme.bg).frame(width: 3, height: 6).offset(x: w * c.start / total - 1.5) }
                    if (c.end - c.start) / total > 0.08 {
                        Text(c.title).font(Theme.body(11)).foregroundStyle(pm.position >= c.start && pm.position < c.end ? Theme.accent : Theme.muted)
                            .lineLimit(1).frame(width: w * (c.end - c.start) / total - 6, alignment: .leading)
                            .offset(x: w * c.start / total + 2, y: 12)
                    }
                }
            }
            .contentShape(Rectangle())
            .onTapGesture { p in pm.seek(to: total * p.x / w) }
        }
        .frame(height: pm.chapters.isEmpty ? 8 : 28)
    }
}

/// AVPlayerLayer without AVPlayerView's built-in controls (which include a speed menu Adam doesn't want).
struct VideoSurface: NSViewRepresentable {
    let player: AVPlayer
    func makeNSView(context: Context) -> NSView {
        let v = NSView()
        v.wantsLayer = true
        let l = AVPlayerLayer(player: player)
        l.videoGravity = .resizeAspect
        l.autoresizingMask = [.layerWidthSizable, .layerHeightSizable]
        v.layer = CALayer()
        v.layer?.addSublayer(l)
        l.frame = v.bounds
        return v
    }
    func updateNSView(_ nsView: NSView, context: Context) {
        nsView.layer?.sublayers?.first?.frame = nsView.bounds
    }
}
