# Plaza — build plan

From the audit's section 8. Each milestone is one Claude Code session, with a definition of done.

## Session 0 — accounts (Adam) → `SESSION-0.md`

## Session 1 — the spike (Claude Code on whichever Mac you're on, NordVPN on)
First: `swift build` and fix compile errors (the starter code was written without a compiler).
Then run, in order, saving redacted results to `docs/SPIKE-RESULTS.md`:

| # | Command | Passes when |
| --- | --- | --- |
| 1 | `./spike.sh engine install` | yt-dlp + Deno downloaded from their GitHub releases, SHA-256 checked, installed under `~/Library/Application Support/Plaza/engine/` |
| 2 | `./spike.sh youtube api` | Browser consent completes; subscriptions, own playlists and one UULF playlist list |
| 3 | `./spike.sh youtube session` | Safari cookies import; Watch Later count ≈ 874; saved playlists list |
| 4 | `./spike.sh youtube resolve <id>` (×5 of his videos) | Playable URL with the VPN on; prints client, HLS yes/no, top resolution |
| 5 | `./spike.sh play <id>` | 30 s plays in an AVPlayer window (split-stream videos: note for libmpv) |
| 6 | `./spike.sh sponsorblock <id>` | Segments + chapters via the hash-prefix route |
| 7 | `./spike.sh vimeo list` · `./spike.sh feeds list` · `./spike.sh substack list <pub>` | Real items; one resolves and plays |
| 8 | `./spike.sh quebec "<title>"` | Language hint + channel rule verdict |
| 9 | Chrome cookie test: `yt-dlp --cookies-from-browser chrome` now and +1 h | Settles the DBSC question |
Patreon, Substack paid video and PBS need the app's WebKit session → tested in milestone 2.

## Milestone 1 — engine + self-heal plumbing
EngineManager + `approved.json` + rollback; `Signatures` repair ladder; m1 canary installed as a launchd job;
m1 LAN relay (resolve anonymously + proxy bytes, shared secret in Keychain). Done when: the canary approves a
version and the m4 picks it up; a forced failure walks the ladder.

## Milestone 2 — sessions + Sources screen (P04)
App target `Plaza` (copy Crate's build.sh, Updater, UpdateViews, SettingsKit). One `WKWebsiteDataStore(forIdentifier:)`
per source; keep-alive probes every 6–12 h; Safari import for YouTube; fix flow; Full Disk Access state.
Patreon, Substack, PBS sign-in + recorded fixtures (redacted). Done when: all six sources show OK on the m4 and survive
an app restart and a reboot.

## Milestone 3 — local database + sync
SwiftData (or SQLite) store of items per source; hourly/daily refresh within the rate caps; iCloud (CloudKit) sync of
watched, pins, ignores only. Dedupe across platforms (paid copy wins). Québec filter on Subscriptions.

## Milestone 4 — player (P01)
AVPlayer path (PiP, AirPlay) + MPVKit for split streams + official-player web view fallback; SponsorBlock skips and
chapter strip; resume positions; audio mini-player. No speed control.

## Milestone 5 — Home (H01), then the six other views
Top bar, New since last open, Continue bar, rows, card-size slider, B/W mode with hover fade, Québec toggle;
then Random 10, Creators, Genres, By length, Tonight's bill, One at a time; right-click menus (P02); Settings (P05).

## Milestone 6 — releases + weekly job
m1 self-hosted runner builds and signs releases; release gates (scope, tests, smoke, launch check); weekly cloud job
(Mondays 04:20, Opus) opening `auto/<year>-W<week>` PRs; `rules/release.json` kill switch.
