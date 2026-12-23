# Decisions after the audit (2026-12-05)

Made in the Claude chat so the build can start without more questions. Change any by editing this file.

| # | Decision | Why |
| --- | --- | --- |
| 1 | Accept every audit finding and its seven answers as written (`AUDIT.md` sections 2–5) | Adam approved the audit and asked for no further choices |
| 2 | YouTube plays in the native player by default; a Settings switch makes the official player the default | Native playback was a core ask. The audit's terms flag is real, so the safer route is one switch away and is always the fallback |
| 3 | No download button on YouTube items | Audit flag: the clearest terms breach. Downloads stay for Patreon, Substack and podcasts |
| 4 | Repo `choselala/Plaza` is **public**, with no secrets in it | Crate's updater reads GitHub Releases without a token; a private repo would need a token on every Mac. Secrets live in Keychain only |
| 5 | Bundle id `com.adamwilcox.plaza` | Matches Crate (`com.adamwilcox.crate`); the audit's `com.choselala.Plaza` was a placeholder |
| 6 | Releases are built and signed on the m1 with the Apple Development identity | Crate's CI releases are ad-hoc signed, which would re-prompt Keychain and drop Full Disk Access after every Plaza update |
| 7 | SponsorBlock segments apply only when the YouTube copy plays, or both copies' durations match within 1 s | Audit flag on merged duplicates |
| 8 | Watched state pushes back to YouTube only in v1; everything else stays local + iCloud | Audit flag |
| 9 | Québec filter = per-channel rules (seeded with Radio-Canada) + NaturalLanguage title hint + right-click override | Audit note: YouTube language fields are often blank |
| 10 | Spike first (command line), app second | Audit section 8: prove each source on the m4 with the VPN on before any screen |
| 11 | Shared code is a copy in `Vendor/AdonisKit`, made by `tools/sync-adoniskit.sh` (2026-12-23) | The package is private and this repo is public, so CI can't fetch it. Same approach as Crate |
| 12 | Vimeo plays in Vimeo's own embedded player inside Plaza, not in the native player (2026-12-23) | `player.vimeo.com/video/<id>/config` now answers 403 to anything but that player, for ordinary public videos too. The embed is the supported way, and still gives the position for Resume |
| 13 | Substack lists come from its JSON (subscriptions in the session, posts from each public archive), not `/feed` (2026-12-23) | The archive says which posts are video and which are paid, so free plans never show posts Adam can't open |
| 14 | `engine/approved.json` approved by hand for yt-dlp 2026.11.23 and Deno 2.9.8 (2026-12-23) | The m1 canary isn't running yet and a new Mac had no way to install the engine without Terminal. Both hashes match the makers' own lists |
| 15 | PBS plays in Plaza's viewer through PBS's own page and player; ads are blocked there (Adam, 2026-12-23) | Audit finding 5 still holds: no stream lookup, and PBS decides what Passport opens. Same idea as Vimeo's player (12) |
| 16 | Apple Podcasts instead of Supercast, read from the Podcasts app's library on the Mac (Adam, 2026-12-23) | Adam follows shows there, not on Supercast. No links or sign-in, and nothing to poll. The audit's Supercast rows no longer apply |
| 17 | No GitHub-hosted Mac runners: build and tests run on Adam's own Macs before a merge (Adam, 2026-12-23) | Runs queued 15+ minutes for lack of a free Mac, then failed without starting. The m1 stays the machine for releases |
| 18 | Plaza updates itself from the Mac's own checkout, built and signed there, instead of GitHub Releases (2026-12-23; replaces the releases part of 6) | No release was ever made, so the updater had nothing to find. Building on each Mac keeps the signature that Keychain and Full Disk Access depend on |
| 19 | Always the highest resolution a source offers, with automatic quality only as the fallback (2026-12-23) | AVPlayer otherwise picks by window size and its own guess at the connection |
| 20 | One volume for all of Plaza, top right in the top bar and over every player (2026-12-23) | Same place everywhere, and no jumps in loudness setting between sources |
| 21 | The same Plaza control bar on every source; Vimeo's and PBS's own bars are hidden and their players take commands from Plaza (Adam, 2026-12-23) | One set of buttons to learn. The players themselves stay (12 and 15), so Passport, ad blocking and Resume don't change |
| 22 | Esc is one step back: out of full screen, then out of the player. Picture in picture has only its button; no AirPlay button (Adam, 2026-12-23) | Esc means "leave this" everywhere on the Mac, and never opens something new |
| 23 | The window takes the shape of the video while it plays, and goes back to its old size afterwards (Adam, 2026-12-23) | No black bars. In full screen the screen's shape decides, so other shapes keep bars there rather than losing part of the picture |
| 24 | Kanopy is its own site inside Plaza: no lists read, nothing started by Plaza (2026-12-23) | Its terms rule out automated tools and framing, and every play spends one of the library's monthly tickets. More than this is Adam's decision |
| 25 | Kanopy works like the other sources: Sign In…, its two lists on Home, films in Plaza's viewer through Kanopy's own watch page (Adam, 2026-12-23; replaces 24) | Adam asked for it knowing the terms and tickets. Plaza asks little (his own lists, every 6 hours), and always asks before a play that may use tickets. No Next button into a Kanopy film |
| 26 | Every row on Home opens as a full page: click its heading (Adam, 2026-12-23) | Bigger tiles that scroll down instead of sideways. Back button or Esc returns to Home; after a video the page is where he left it |
| 27 | Search covers everything already on this Mac, from every source, and changes with every letter (Adam, 2026-12-23) | "Super zippy", like iTunes: no Enter, no request to any site. The sites themselves are not searched |
| 28 | Creators: everyone Adam follows on YouTube, Patreon, Substack and Podcasts, plus channels with 5 or more videos in his playlists (Adam, 2026-12-23, three rounds of questions) | In: hosted shows, outlets' news shows, teams, news channels, film and TV brands. Out: fan archives, late-night clips, musicians (Music has them), Kanopy and PBS. One tile per creator over all platforms, the same episode once. Favourites on top, then newest first; no marks for new things. Right-click corrects a wrong guess |
| 29 | What Adam decides about creators is shared by his Macs through iCloud Drive (2026-12-23) | One small file per decision that is never edited, so two Macs can't conflict. Only names and yes/no: no address, token or list goes there |
| 30 | Topics instead of Genres: 24 subjects from Adam's playlists and subscriptions, as drawn symbols over a grid; new things first, then his playlists (Adam, 2026-12-23, 16 questions) | One topic per tech playlist and per city. Whole films, old footage and vintage gadgets stay out. Playlists he leaves out sit in the Playlists menu |
| 31 | ChatGPT sorts the topics, on Adam's own subscription through the ChatGPT app's Codex program (Adam, 2026-12-23) | No key and no extra cost. It gets titles, creators and playlist names, never addresses, Poetry, Friends or a playlist left out. Right-click corrects it and always wins |
| 32 | A creator's picture is their logo or show cover, else a clear face found on this Mac, else initials; never a random video frame (Adam, 2026-12-23) | macOS finds the face; nobody is named and nothing is sent |
