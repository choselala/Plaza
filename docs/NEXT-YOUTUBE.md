# Next: live YouTube in Plaza (milestone 2)

Session 0 for YouTube is DONE on the M5 (2026-12-06):
- Data API: google-oauth.json in ~/Library/Application Support/Plaza, refresh token in Keychain (google-refresh).
  `youtube api` → 164 subscriptions, 89 own playlists, UULF works.
- Safari cookies: `youtube session` → Watch Later 874 videos, 60 playlists. Jar at support/sessions/youtube.cookies.
- Client: Google Cloud project `plaza-516909`, app In production (unverified, sensitive scope youtube.readonly).

## Finding that changes the player plan
Signed-in resolve (Safari jar) of kV42fuPGaXk returned **split streams only (hls=0)**; anonymous resolve of the same
video returns HLS 2160p. AVPlayer can't play split. So:
1. Playback resolves **anonymously first** (HLS), falls back to the cookie jar only on errors that need sign-in
   (age-gate, members-only, "sign in to confirm") — add a signature rule for that.
2. Cookies are for **lists** (Watch Later, history/watched sync), not for streams.
3. Log which path was used (redacted) so the weekly job can see if anonymous HLS starts disappearing.

## Build (in this order, small commits)
1. `LiveYouTube` source in the app replacing DemoLibrary when the refresh token exists:
   - Subscriptions shelf = latest long-form uploads across subscriptions via UULF playlists
     (Data API, 1 unit per call; cache 30 min; cap calls per refresh per CLAUDE.md rate rules).
   - Watch Later shelf = `:ytwatchlater` via yt-dlp flat-playlist with the jar (API can't read WL).
   - Random 10 = one item per own playlist (API playlists + playlistItems), ignored-playlists list honoured.
   - New since last open = uploads newer than the stored last-open date.
   - Québec filter applies to subscriptions only (already in QuebecFilter).
   - Keep DemoLibrary as the fallback when not connected.
2. Resume: store playback position per video (UserDefaults or a small JSON in support), Continue bar reads it,
   Resume seeks there. (Walkthrough item 1.)
3. Settings → Accounts tab (see WALKTHROUGH-2026-12-06.md + chat): YouTube row shows "Connected · 874 in Watch Later",
   buttons Re-import from Safari / Reconnect Google.
4. Commit PRIVACY.md (Google consent screen links to it) and the *.command helpers; keep prove-sources.log ignored.
5. Rebuild, run prove-sources.command, update SPIKE-RESULTS.md.

## Status 2026-12-06 (committed and pushed from the M5)
Done and verified in the running app: live Subscriptions (UULF, deduped, Shorts/live removed, durations + language
from videos.list), live Watch Later (cookie jar), Random 10 from own-playlist pools with Ignore/Re-roll,
New-since-last-open by publish date, Resume (positions.json, Continue bar), anonymous-first playback,
View → Refresh YouTube (⌘R). Files: Sources/Plaza/LiveLibrary.swift (new), AppModel, PlayerView, HomeView,
OtherViews, PlazaApp, PlazaCore YouTubeAPI (videoDetails, isoDuration, maxResults), YtDlp (Entry.channel).
Still to do: Settings → Accounts tab; Random 10 ring clips in windows under ~900 px tall.
