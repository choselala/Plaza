# Plaza — handoff notes

Personal macOS app (Swift package, SwiftUI, macOS 26+, Apple Silicon only) that puts Adam's own subscribed and paid
video and audio — YouTube Premium, Patreon, Substack, Vimeo, PBS Passport, Apple Podcasts, Kanopy — in one calm, click-driven
window. No recommendations, no algorithmic feed, text only when necessary.

Read first, in this order: `docs/AUDIT.md` (Fable's resilience audit: the technical source of truth),
`docs/BRIEF.md` (every product decision), `docs/DESIGN.md` (approved look and screens), `docs/PLAN.md` (milestones),
`docs/DECISIONS.md` (decisions made after the audit).

## Hard rules (never break these)
- Never solve, skip or automate a captcha, bot check or device verification. Show it to Adam (P04 fix flow).
- Never inject scripts into, or read fields from, a sign-in page. "The app never sees the password."
- Never write cookies, tokens, feed URLs or full request URLs to logs, fixtures, the repo or iCloud. Use `Redact`.
- Resolve streams at play time. Never store a stream URL.
- Run only engines named in `engine/approved.json` whose SHA-256 matches. Never call `yt-dlp -U`.
- Respect the YouTube rate caps (audit section 1): one resolve per play + one hover prefetch; subscriptions at most
  hourly; Watch Later full sync at most daily; 2–5 s between engine calls in any batch.
- The m1 holds no account cookies or tokens.
- Unattended releases may change only `Sources/PlazaCore/Adapters/`, `rules/`, `engine/`, `Tests/PlazaCoreTests/Fixtures/`
  and the changelog. Sign-in, cookies, Keychain, the updater, entitlements and Info.plist always go to Adam as a PR.
- No YouTube downloads (terms). Download button only for Patreon, Substack and podcast items.
- No speed control anywhere: Adam only watches at 1x.

## Codebase
- **Package:** `Package.swift` — `PlazaCore` (library: everything testable), `plaza-spike` (command-line spike that
  proves each source on a real Mac), `PlazaCoreTests`. The app target (`Plaza`) is added after the spike passes.
- **Build:** `swift build` (debug) · `swift test` · `./spike.sh <subcommand>` builds and runs the spike, logging to
  `spike.log`. On a Mac whose xcode-select points at CommandLineTools, prefix `DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer`.
- **Layout (`Sources/PlazaCore/`):**
  - `Util/` — `Net` (all HTTP: AdonisKit's `PoliteNet` with Plaza's name, rates and error wording), `Secrets` (typed
    accounts over AdonisKit's `Keychain`, this-device-only, after-first-unlock), `Redact`, `Paths`, `Shell` (Process
    runner), `SHA256File`.
  - `Model/` — `Source`, `Item`, `SourceHealth`.
  - `Engine/` — `EngineManifest` (`approved.json`), `EngineManager` (download, hash-check, install, `current`
    symlink, keep 3), `YtDlp` (resolve, flat playlists, Safari cookie import), `Signatures` (`rules/signatures.json`
    → repair ladder step).
  - `Adapters/` — `SponsorBlock` (hash-prefix route), `YouTubeAPI` (Data API v3, OAuth loopback + PKCE for the spike),
    `Feeds` (RSS/Atom via XMLParser), `Vimeo` (personal access token), `Substack`, `Patreon` and `Kanopy` (what their
    JSON means; the app's `SiteSession` fetches it), `ApplePodcasts` (the followed shows, from the Podcasts app's library), `PBS` (its lists; no streams).
  - `Topics/` — `Topics` (the subjects, the question to the model, the pages), `ModelRunner` (ChatGPT or Claude through their own programs).
  - `Filters/` — `QuebecFilter` (per-channel rules + NaturalLanguage hint + manual override).
  - `Design/` — `Tokens` (approved palette, radii; no SwiftUI dependency).
- **Shared code (`Vendor/AdonisKit/`):** `PoliteNet`, `Keychain`, `JSONValue`, `AppLog`, `AppPaths`, `SettingsKit`, copied from the
  private AdonisKit package because this repo is public and CI can't fetch it. Never edit the copy: change the package,
  then `tools/sync-adoniskit.sh <tag>` (`--check` shows drift). It stops at personal details: those files become public.
- **App (`Sources/Plaza/`):** `PlazaApp` (window + menu-bar mini), `AppModel` (view mode, toggles, triage), `DemoLibrary`
  (reads Adam's real items from `~/Library/Application Support/Plaza/demo.json`, kept out of the public repo; neutral
  placeholders without it; replaced by live sources in milestone 3), `Theme` (colours, fonts,
  drawn Québec flag), `Updater`, `Views/` (TopBar, Home, Music, Card, Player, Random 10, By length, One at a time).
- **Rules (`rules/`):** `signatures.json` (error text → class + repair), `release.json` (`autoShip` kill switch),
  `quebec-channels.json` (seed list).
- **Engine (`engine/`):** `approved.json` — written by the m1 canary; apps install only what it names.
- **m1 (`m1/`):** `plaza-canary.sh` + launchd plist (daily 05:40, before the 6 am Plex jobs). No VPN, no sessions.

## Conventions shared with Adam's other apps (Crate, Retitle, LAN Detective…)
- Swift tools 6.2, `.macOS(.v26)`, Swift 5 language mode, one `build.sh` that signs with the Apple Development
  identity when present (`SIGN_ID`, Team ID WM293Z6C4D) so Keychain grants and Full Disk Access survive rebuilds.
- Updates come from the Mac's own checkout, like Release Feed (decision 18): `Updater` fetches `origin/main` every 5 minutes, and on a click pulls,
  runs `PLAZA_APP_OUT=build/next ./build.sh` and swaps the result in on restart or quit. `build.sh` stamps `PlazaCommit` and `PlazaRepo`. It only
  works for a copy built from a clean checkout on `main`. Every non-.md push to main is an update. Version: `Support/Info.plist`, 0.MINOR.PATCH by hand.
- Settings follow the `mac-settings-layout` skill; copy `SettingsKit.swift` unchanged.
- Bundle id `com.adamwilcox.plaza` (matches `com.adamwilcox.crate`). Never change it: Keychain items and the Full
  Disk Access grant are tied to it and to the signing identity.

## Repo workflow (GitHub is the source of truth)
- Canonical copy: `~/Developer/Plaza` on m4, m5 and m1; remote `github.com/choselala/Plaza` (public, no secrets).
- Start of every session: `git pull --ff-only`. If it fails, stop and tell Adam.
- End of every session (or after a working milestone): commit with a clear message, push, update "Status / Next steps".
- Never commit keys, tokens, cookies, feed URLs, personal data, fixtures with real account data, or build output.

## Tests run on Adam's Macs, never on GitHub's (Adam, 2026-12-23)
- No GitHub-hosted Mac runners: they queued for 15+ minutes and gave up. There is no workflow in this repo; don't add one back.
- Before every merge: `swift build && swift test` here (or `check.command`), on the exact commit being merged. All tests must pass.
- All three Macs run macOS 27, so nothing tests macOS 26 any more, though the package still says `.macOS(.v26)`. GitHub's macOS 26 Mac once
  caught a query its SQLite refused: keep SQL and new APIs conservative.

## Environment & work style
- Apple Silicon Macs only: m4 (Mac mini M4 Pro, main viewing, NordVPN on), m5 (MacBook Pro M5, NordVPN on),
  m1 (headless Mac mini M1, Plex, no VPN, FileVault off, SSH). Full Xcode on m4/m5.
- Adam is new to Claude Code: explain steps plainly; minimal check-ins; only stop for real decisions, destructive
  actions or `git push`.
- Work autonomously: build, run, check the UI yourself (`screencapture -x /tmp/shot.png`, read it), fix, repeat.

## Status / Next steps
- **2026-12-23 (m4): 0.9.1. Faster launch** (AdonisKit v0.3.2). `AppLog.start` looked the Mac's name up on the network and could hold the window back 30 s or more; it now
  asks the kernel. Eight launches of separate copies on the m4, old and new in turn: old 0.54 to 2.79 s to the first window, new 0.38 to 0.53 s. 41 tests.
  Not checked: the 30 s case itself (it didn't come back), the M5.
- **2026-12-23 (m4): 0.9.0. Topics tab** (decisions 30–32). `Topics/Topics.swift` (PlazaCore) has the 24 topics with the hint each gives the model, the question, and
  what lands on a page; `Topics/ModelRunner.swift` asks ChatGPT through `codex` inside ChatGPT.app (stdin, no tools, empty folder; `claude -p` when a Claude model is picked).
  `AppModel.sortTopics`: 120 items per question, 3 at once, at most 80 a day; nothing is sent until every choice file has arrived from iCloud. Answers are shared in
  `Claude/Apps/Plaza/data/topics/<Mac>` (hashes and topics only). Settings → Models. Right-click → Topics corrects one item or everything by its creator. Creator pictures:
  `Faces.swift`. 41 tests. Checked on the m4 in a separate copy: 2,993 items in under 4 minutes and 25 questions, a correction, a left-out playlist, the Models tab.
  **Not checked: a Claude model, signing in from Settings, YouTube channel logos (the copy had no sign-in), the right-click menus by hand, two real Macs, the M5.**
  Test copies: also change `Paths.bundleID`, or the copy asks for the real Keychain items.
- **2026-12-23 (m4): 0.8.0. Creators tab** (decision 28). `Creators/Creators.swift` (PlazaCore) decides who is one and joins names ("Pivot with Kara…" = "Pivot") and
  doubled episodes; its lists are only the general defaults. Adam's own choices are events in iCloud Drive (`Claude/Apps/Plaza/data/user/<Mac>/events`,
  `CreatorChoices`; state in Settings → Advanced). `CreatorLibrary.swift` loads about 50 more when a page is opened, at most hourly per creator, and
  keeps them in `creators.json`; search finds them too. Substack's archive pages with `cursor`, not `offset`. 38 tests. Checked on the m4 in a separate copy
  with cached lists: 198 creators, favourites, hiding, joining, a choice written as another Mac. **Not checked: loading more from any of the four (the copy had no
  sign-ins), channel pictures, the right-click menus by hand, and the sync between two real Macs.** Until YouTube refreshes, tiles show the latest video's picture.
- **2026-12-23 (m4): 0.7.0. Search as you type.** `Search/SearchIndex.swift` (PlazaCore) holds every item on this Mac: subscriptions, Watch Later, all
  playlists, Vimeo, Patreon, Substack, podcasts, PBS, Kanopy, resume spots. `AppModel.reindex()` rebuilds it in the background when a list
  changes; `query` searches on every letter. Every word must match the title, the creator or a playlist name; starts of words come first.
  `Views/SearchViews.swift`: field in the top bar (⌘F), results over whatever was on screen. Measured with Adam's lists: 1–4 ms per letter, on screen
  within 40 ms. 35 tests. Checked on the m4 in a separate copy: typing, Esc, a PBS video and back, 1100 and 1500 wide. Not checked: the M5.
- **2026-12-23 (m4): 0.6.0. Every row on Home opens as a full page.** `Views/RowPage.swift`: `HomeRow` says which items a row holds (the shelf and the page
  both use it), `AppModel.row` is the open one, `rowSpot` the card at the top, so the page is where it was after a video. YouTube tiles there
  swap in `maxresdefault.jpg`; when a video has none YouTube sends a grey picture with a 404, so the status is checked. Kanopy's My List is now read
  whole (up to 300; the shelf still shows 60). 33 tests. Checked on the m4 in a separate copy with cached lists: heading click, scrolling, a PBS video and back,
  Esc, back button, narrow window, empty Watch Later. Not checked: a filled Watch Later, Kanopy's longer list, the M5.
- **2026-12-23 (m4): 0.5.0. Kanopy like the other sources.** Settings → Accounts → Kanopy has Sign In…, Test and Sign Out; Continue Watching and My List are
  cards on Home (every 6 hours, ⌘R, or after a film). `Adapters/Kanopy.swift` reads the answers of `www.kanopy.com/kapi`; `SiteSession.kanopyAsk` sends the
  token from the site's own cookie inside the hidden page, so Swift never sees it. `X-Version` (`Kanopy.siteVersion`) is required: if every
  request starts failing, look there first. `Views/KanopyPlayerView.swift` asks before a play that may use tickets, then opens Kanopy's watch page (video.js in
  the main page, FairPlay) and hides all but the picture; it stops at the end so no next episode starts. 33 tests.
  Checked on the m4 in a separate copy, signed in by Adam: sign-in, tickets, My List (134 titles, Home shows the first 60), a real film played by Adam (one
  ticket, then open for 72 hours: `ticketTimeRemainingSeconds`), Continue Watching. Not checked: a series, subtitles on a real film, the M5.
- **2026-12-23 (m4): 0.4.0. No black bars, PBS framing fixed, Kanopy.** `WindowFit` gives the window the shape in `AppModel.videoShape`, which each
  player reports as `Playback.aspect`; the arithmetic is `FitFrame` in PlazaCore. PBS sat 60 pt too low (110 × 72 pt off in full screen) because its page
  sets `translate`, which moves `position: fixed`: if it drifts again, measure `iframe[name="player"]` and look for a style like that on its parents.
  Kanopy is `SiteScreen` (shared with PBS browsing) in its own store: no script, no lists, no autoplay (decision 24). It opens on
  BAnQ's sign-in page, or on BAnQ's Kanopy home once that has been reached. 31 tests. Checked on the m4 in a
  separate copy: 16:9 and 4:3 videos, resizing, zooming, full screen, Kanopy's sign-in page. Not checked: signing in to Kanopy and playing there (FairPlay
  should work in WebKit), upright videos, the M5's 16:10 screen. Bars that are part of the video file itself stay.
- **2026-12-23 (m4): 0.3.0, second half. One control bar on every source.** `Views/PlayerChrome.swift` draws it for anything that follows the
  `Playback` protocol: AVPlayer (`PlayerModel`), Vimeo (`controls=0`, messages to its player) and PBS (its bar hidden with CSS, functions in its
  frame). `PlayerInput.swift` has the keyboard, mouse and fading; the list behind previous/next is `AppModel.queue`. New: dragging, chapters in
  podcast files (they carry no language, so ask with the file's own locale), subtitles, time left, picture in picture that works, double-click the top
  of the window to zoom. If a site's own bar shows up again: `controls=0` for Vimeo, `.vjs-control-bar` for PBS. 30 tests. Checked on the m4 with
  a separate copy: YouTube, two podcasts, Vimeo, a free PBS video. Not checked: subtitles and chapters on Vimeo, a Passport or paid video with the
  new bar, the M5. Subtitles sit behind the bar while it shows. Nothing starts by itself when a video ends.
- **2026-12-23 (m4): 0.3.0. Highest resolution everywhere, one volume fader.** `TopQuality` cuts an HLS master down to its tallest playable version and
  `TopQualityAsset` hands that to AVPlayer; it also switches VP9 on (`VTRegisterSupplementalVideoDecoderIfAvailable`): without that, YouTube stopped
  at 1080p H.264 and often fell to 720p. If the top version fails, or loading pauses add up to 8 s, the player goes back to the whole stream.
  Measured: YouTube 2160p, Substack and Patreon 1080p from the first second. PBS starts at its own 1080p and can't be pinned. Vimeo gets
  `setQuality` where the uploader allows it; elsewhere its Auto took about 5 s to reach the top. Volume: `AppModel.volume` (gain = fader squared),
  `VolumeFader` in the top bar and over every player, ↑/↓ keys in the AVPlayer screen; mute isn't remembered. It doesn't reach the PBS site page.
  29 tests then. Not checked: a really slow connection, the M5, a paid Patreon or Substack post.
- **2026-12-23 (m4): 0.2.0. Logos on Home, Music tab, update button.** Home rows are headed by `SourceLogo` (YouTube + title; the others logo
  only); Watch Later is right under Subscriptions. Music (🎵) shows every playlist named "Music …" (`MusicPlaylists`; Playlists menu to
  add or remove) with a Random button; those lists load up to 300 videos. The round button in the top bar checks (green 5 s = up to date),
  maroon pulsing = click to install, blue = click to restart. Version under the wordmark. 26 tests; a full update was run in an isolated copy.
  **Watch Later had emptied itself:** YouTube ended the imported Safari sign-in ("The playlist does not exist"). The last list is now kept and
  the row shows "Sign in again" → Settings → Accounts → Import from Safari. Not checked: Random playing a video (the copy had no engine), the M5.
- **2026-12-23 (m4): Apple Podcasts replaces Supercast** (Adam doesn't use Supercast). `Adapters/ApplePodcasts.swift` reads the Podcasts app's
  `MTLibrary.sqlite` from a private copy that is deleted at once: each followed show's latest episode first, then the older ones, 10 per
  show. Needs the Full Disk Access Plaza already has; Settings → Accounts → Apple Podcasts → Connect, once per Mac. Audio addresses are
  looked up at play time only. macOS 27 keeps them in `ZMTMEDIAENCLOSURE`; if the layout changes again the error names what's missing, and
  the blueprint is in PodcastsFoundation.framework (`MTLibrary.momd`). 25 tests. Checked with Adam's library: 123 shows, one episode played.
  Not checked: a video podcast, the M5. Listening position isn't shared with the Podcasts app.
  **Watch: YouTube was blocked on the m4** for a while through NordVPN Boston: anonymous requests got a bot check and the signed-in fallback
  only gets split streams. It cleared the same afternoon. If it returns: another VPN server, or YouTube's own embedded player as the last fallback (decision 2's switch).
- **2026-12-23 (m4): PBS in Plaza's viewer, no ads.** `Adapters/PBS.swift` reads PBS's own lists (Continue Watching, My List, newest
  episodes of saved shows) into a Home shelf; `Views/PBSPlayerView.swift` opens PBS's video page in Adam's session (PBS decides about
  Passport), makes its player fill the window, starts it, reports the position (Resume) and leaves when it ends. `PBSBlocker` blocks
  Google's ad loader and trackers on PBS. Two traps: PBS must see "Safari" in the browser name, or its fallback player stalls after
  6 s; its JSON is labelled text/plain. If the page is redesigned, look at `iframe[name="player"]` first. 24 tests. Checked on the m4
  with Adam's account: 13 videos, a Passport episode, no ads, position. Not checked: a copy-protected title, the end of a video.
  Found: YouTube asked for a bot check on anonymous playback through NordVPN Boston; check after YouTube is connected on the m4.
- **2026-12-23 (m4): Patreon, Substack, PBS and Supercast, and YouTube setup without Terminal.** Settings → Accounts has Sign In…
  for Patreon, Substack and PBS (the site's own page in its own WebKit store, `SiteSession` + `SignInSheet`; no script on it,
  only its address is read), a private feed link for Supercast (Keychain), and for YouTube **Install Engine** and **Choose Google
  File…**. Lists: `MemberLibrary` (Patreon and Substack through the signed-in session, at most hourly; one cache file each).
  PBS is its own site inside Plaza, from the PBS tile on Home. `engine/approved.json` now names the m5's versions with hashes
  checked against the makers' lists ("manual", until the m1 canary runs). Checked by eye with an isolated copy: the
  three sign-in pages, public Substack video and audio, a public Patreon video.
  **Then with Adam's own accounts (m4):** Patreon 22 items from 3 creators; Substack 7 items from 9 publications (its site's own
  request is `/api/v1/subscriptions/page_v2`, paged; the older address answers 400 when signed in); PBS opens signed in, also after a
  restart. PBS's account page always asks for the password again, so it can't be used as a check: arriving on www.pbs.org from the
  sign-in form is the sign. 23 tests. **Not checked:** playing a paid Patreon or Substack post, a PBS or Passport video, a real
  Supercast feed. YouTube on the m4 still needs google-oauth.json. Home's "PBS" and "Not connected yet" are separate headings from the
  next build on.
- **2026-12-23 (m4): Settings window and Vimeo.** Settings… (⌘,) in the house layout: General · Library · Player (SponsorBlock
  switches) · Accounts · Advanced · Updates (`Views/SettingsView.swift`, look from the shared `SettingsKit`). No Shared Keys
  File section on purpose: Plaza's tokens never go to iCloud. Accounts: YouTube (connect, import from Safari) and Vimeo (paste a
  token; saved only after Vimeo accepts it). Vimeo gets a Home shelf, joins Watch Later and Random 10, and plays in Vimeo's own
  embedded player (`Views/VimeoPlayerView.swift`, decision 12) with Resume. A Safari import that finds no sign-in now fails and
  keeps the old jar. 18 tests pass. Checked by eye on the m4 with an isolated copy and public videos. Not checked: a real Vimeo
  token and its three lists (`/me/feed` may be retired), Connect Google and Import from Safari from the window.
  Known: Vimeo's speed button shows (uploader's choice, `speed=0` is ignored); copy-protected videos may not start.
  Still to do in Settings: the "official YouTube player" switch (decision 2).
- **2026-12-23: shared code is v0.3.1** (log writer fix). `AppLog` used `FileHandle.write(_:)`, which raises an exception Swift can't catch when iCloud refuses the write (it crashed Release Feed twice). Now `write(contentsOf:)`. 15 tests pass.
- **2026-12-23 (m4): AdonisKit phase K3 (v0.3.0).** Plaza's own `JSONValue`,
  `AppLog`, `Keychain` and web client are replaced by the shared ones (`Vendor/AdonisKit`); behaviour is meant to be the
  same. `build.sh` now stamps `CFBundleVersion` from
  `git rev-list --count HEAD` (`PLAZA_BUILD` is gone); local builds still say "0.1-dev", a `CI=true` build says "0.1.<n>".
  Checked on the m4 with an isolated copy and public videos: Home, Random 10, anonymous playback with chapters, Resume,
  the app menu, a live feed, SponsorBlock (same answer as the old client). 15 tests pass. Signed-in
  YouTube refresh, Watch Later and resume then checked on the m5. Not checked: a real sign-out or bot check (stubbed
  tests only).
- **2026-12-14 (m5): app icon** (amber retro TV on walnut). `AppIcon.icon` (Icon Composer master) and `AppIcon.icns` in `Support/` are copies from the Adonis repo (`icons/final/Plaza/`); change the icon there, then copy both again. `build.sh` compiles the `.icon` with `actool` into `Assets.car` (glass look, dark/tinted/clear modes; needs Xcode 26+, full paths), adds `CFBundleIconName` and `CFBundleIconFile` to the built Info.plist; if actool fails the `.icns` alone is used. Checked on the m5: `build/Plaza.app` builds, is signed, and shows the new icon through macOS's icon service (Clear Dark style on that Mac). Not checked: the Dock.
- **Status (2026-12-05):** design approved (canvas), Fable audit done (`docs/AUDIT.md`), repo scaffolded from the
  Claude chat: docs, rules, engine manifest format, m1 canary, `PlazaCore` + `plaza-spike` and tests.
  On the MacBook Pro M5: builds clean, 14/14 tests pass, engine installed (yt-dlp 2026.11.23 + Deno v2.9.8,
  hash-checked), two of Adam's videos resolved anonymously to HLS 2160p and one **played in AVPlayer**.
  **Plaza.app v0 builds and runs** (`./build.sh` / `build.command`): Home with Adam's real items (demo data), Québec and
  B/W toggles, native player with chapters + SponsorBlock, Random 10 turntable, Crate's updater (`Sources/Plaza/Updater.swift`).
  Details: `docs/SPIKE-RESULTS.md`. Double-click helpers: `check.command` (build + tests + no-account checks),
  `spike-engine.command` (engine + YouTube anonymous).
- **In git (2026-12-05, from the M5):** public repo `choselala/Plaza`, CI `check.yml` (removed 2026-12-23: tests run on Adam's Macs).
  Personal demo items moved out of the repo into `~/Library/Application Support/Plaza/demo.json` (only on the M5 so
  far: copy it to the M4 with `scp` to see the real items there). Paid-creator names scrubbed from docs/tests.
- **Milestone 2 (2026-12-06, M5):** Session 0 for YouTube done (Data API + Safari cookie jar). Live YouTube in the app:
  Subscriptions (UULF), Watch Later (jar), Random 10 from own playlists (Ignore/Re-roll), New since last open, Resume
  (positions.json), anonymous-first playback, View → Refresh YouTube (⌘R). Details: `docs/NEXT-YOUTUBE.md`,
  walkthrough bugs: `docs/WALKTHROUGH-2026-12-06.md`. Next here: Settings → Accounts tab, Random 10 ring on short windows.
- **Next (other sources):** Adam does `docs/SESSION-0.md` (Google Cloud project, Safari sign-in, Full Disk Access for Terminal, Vimeo
  token, Supercast URL). Then the remaining spike steps (`docs/PLAN.md` → Session 1) on whichever Mac Adam is on, NordVPN on.
  Tidy the 4 Swift 6 concurrency warnings in `YouTubeAPI.swift` (LoopbackReceiver `resumed`, URLComponents `c`).
