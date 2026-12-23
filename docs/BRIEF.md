# Plaza — product brief (decisions)

Full brief with context: https://claude.ai/artifact/3VTCnXZAZoeJDc9eAh3xau
Design canvas (v1, approved 2026-12-05): https://claude.ai/artifact/GCKhxShJHaRrfEKf1zp91N
Every line below is a decision Adam made. Treat them as requirements. The audit (`AUDIT.md`) adjusts a few: see
`DECISIONS.md`.

## Sources (v1)
| Source | Adam's account | Plaza shows |
| --- | --- | --- |
| YouTube | Premium (Canada) | Subscriptions newest first, his own playlists, Watch Later (~874), Liked (empty today), Shorts he saved |
| Patreon | Adam's paid creators (list kept locally) | Video and audio posts only (no text, image, poll posts) |
| Substack | Paid and free publications (list kept locally) | Video and audio posts only |
| Vimeo | Signed-in account | Follows and likes |
| PBS Passport | Active | Shows and episodes he can stream |
| Apple Podcasts | Shows followed in the Podcasts app | Newest episodes (Supercast dropped 2026-12-23) |

Round 2: The Economist weekly audio, paid learning sites (Teachable / Crosstalk U, Udemy-type), a Plex row from the m1,
iPhone / Apple TV version.

## Home and views
- Home = rows per source with a "New since last open" strip on top (watch / save for later / dismiss per item, plus
  save-all and dismiss-all; cleared items fall into the shelves). Slim Continue bar under it.
- Inside a row: newest first, pinned creators first, light lift for unwatched.
- Seven views in one top-bar switcher. Browse: Home, Creators (one face per creator, merged), Genres (stacks from
  YouTube category + tags), By length (bento sized by running time). Pick: Random 10 (turntable), Tonight's bill
  (time budget → lineup), One at a time (cover flow).
- Card size slider. Normal window + menu-bar mini, full screen available. Dark by default, light optional.
- Opening screen toggles between what's new, continue watching and Random 10.

## Filtering
- Never: recommendations, comments, view/like counts, autoplay.
- Shorts hidden except ones he saved in his YouTube account.
- Québec toggle: hides French-language Québec content (e.g. Radio-Canada) from Subscriptions only, never from
  playlists. Quiet drawn fleurdelisé icon in the top bar on every screen, hidden during playback.
- Cross-platform duplicates merge, playing the paid copy (e.g. a creator on both Patreon and YouTube).

## Player
- Clean native player. SponsorBlock auto-skip (sponsor, self-promo, interaction reminders on by default; set in
  Settings). Chapter strip on the progress bar. No speed control. PiP, AirPlay, full screen.
- Audio: mini-player while browsing, or full screen with cover art.
- Manual download only (never automatic). Not for YouTube (see DECISIONS.md).

## Random 10
- Ten picks, one per playlist max, skip watched, includes Patreon and Vimeo. Re-roll one slot or all. Right-click a
  playlist to add it to an ignore list.

## Appearance
- Greyscale thumbnails mode, off by default; hovering fades colour in quickly but gradually.
- Motion between subtle springs and Apple TV-rich.

## Sign-in, sync, updates
- Sign in once per site; stay signed in across restarts, reboots and macOS updates (per Mac). Touch ID fills saved
  logins/passkeys from the Passwords app.
- iCloud syncs watched state, pins and ignores between m4 and m5. m1 = helper/server.
- Weekly job researches site changes, fixes and ships automatically when tests pass. Update button visible only when an
  update exists (version + notes, installs, restarts). Engine updates silently, outside app releases.
- Single user, no profiles.
