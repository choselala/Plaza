# Spike results

Facts from real runs. These replace guesses in `AUDIT.md` section 7 as they come in. Newest first.

## 2026-12-05 (later) — first Plaza.app build, MacBook Pro M5
- `./build.sh` → `build/Plaza.app` compiled first try (EXIT 0), signed with the Apple Development identity.
- Home (H01) renders with Adam's real YouTube items (demo data from his account; live sources after Session 0):
  New since last open strip with watch / later / dismiss, Continue bar, Subscriptions, paid-source tiles, Watch later.
- Québec toggle off → the 5 Radio-Canada items leave Subscriptions and "5 hidden" shows. B/W toggle → greyscale thumbnails.
- Player (P01): "Why the 90s looked like that" played from its HLS stream in Plaza's own player (AVPlayerLayer, no speed
  control), chapter strip labelled from YouTube chapters, SponsorBlock segment marked. **First play took ~40 s to start**
  (cold engine while `warmUp()` ran in parallel) → milestone 4: resolve on hover (one prefetch) and keep the engine warm.
- Random 10 turntable (L03) and the view switcher work. Creators, Genres, Tonight's bill = placeholder screens.
- Fonts: Michroma/Nunito not bundled yet (system rounded stand-ins). Add the OFL .ttf files to `Support/Fonts/`.

## 2026-12-05 — MacBook Pro M5 (Adams-MacBook-Pro-2), run from the Claude chat
VPN state during the run was not checked (NordVPN usually on for this Mac).

| Step | Result |
| --- | --- |
| `swift build` (Xcode toolchain, macOS 26) | Builds clean on first try; 4 Swift 6 concurrency warnings in `YouTubeAPI.swift` (Swift 5 mode, harmless; tidy before Swift 6 mode) |
| `swift test` | 14 / 14 pass |
| `engine install` | yt-dlp **2026.11.23** (`yt-dlp_macos.zip`, SHA-256 matched `SHA2-256SUMS`) + Deno **v2.9.8** (`deno-aarch64-apple-darwin.zip`, matched `.sha256sum`), installed under `~/Library/Application Support/Plaza/engine/2026.11.23/`, `current` symlink, ~20 s |
| `youtube resolve` (anonymous, no cookies) | `kV42fuPGaXk` → **HLS, top 2160p**, 10 chapters (193 formats: 15 HLS, 1 progressive, 22 video-only / 109 audio-only). `X8nwrzf0OzA` → **HLS, top 2160p** (56 formats, 15 HLS). `6Ap3OF-Qj2Y` → killed by the 90 s timeout: first call after install is a cold start → timeout raised to 180 s, `YtDlp.warmUp()` added, `engine-timeout` signature added |
| `play kV42fuPGaXk` | **Played 38 s in a plain AVPlayer window** (HLS master from yt-dlp → AVPlayer). The native-player route works without libmpv for these videos |
| `sponsorblock 1a4_xdSUvRg` | 3 sponsor segments via the hash-prefix route (prefix `5f6b`, 83 videos share it) |
| `sponsorblock dQw4w9WgXcQ` | 0 segments — correct, that video has none |
| `quebec` | Radio-Canada title → `fr` 99 %; English title → `en` 99 % |
| `substack list tedgioia` | Feed has 20 items, 20 enclosures, 0 audio/video → 0 media posts (correct: images only) |

What this settles from the audit's open list:
- **#1 (partly):** anonymous resolves on this Mac get HLS up to 2160p with yt-dlp's default clients today. Still to test: with Safari cookies (Premium), on the m4, with NordVPN confirmed on.
- **#9:** Adam's apps sign local builds with the Apple Development identity (Team WM293Z6C4D); CI releases are ad-hoc. Updater = GitHub Releases on a public repo. See `DECISIONS.md` #4–#6.
- **#14:** not needed yet — no FeedKit (Foundation XMLParser) and no MPVKit so far (HLS plays in AVPlayer).

Still open: Safari cookie import (needs Full Disk Access for Terminal), Watch Later count, YouTube Data API (needs Session 0's Google project), Vimeo/Supercast (tokens), Patreon/Substack paid/PBS (app sessions), Chrome DBSC test.
