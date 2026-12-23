# Plaza — approved design (v1, 2026-12-05)

Canvas: https://claude.ai/artifact/GCKhxShJHaRrfEKf1zp91N — build from the **Home v2** and **Screens** pages.
The Appearance and Layouts pages are history (Layouts frames still show the old top bar; use H01's on every screen
except the player).

## Look
| Token | Value |
| --- | --- |
| Background | `#21160f` (walnut) |
| Deep surface | `#1a110b` |
| Card surface | `#33241a` |
| Hairline | `#3d2b1f` |
| Text | `#f3e3cc` |
| Muted text | `#b59a7c` |
| Accent | `#e08a3c` (amber); text on accent `#21160f` |
| Display font | Michroma (Google Fonts, OFL), uppercase, tracking ~0.14em |
| Body font | Nunito 400 / 700 / 800 (Google Fonts, OFL) |
| Shape | Cards 16–18 pt radius; buttons, chips, segmented controls fully rounded. Row titles plain text, never coloured pills |
| Icons | SF Symbols, emoji accents. Québec = small drawn fleurdelisé (no Apple emoji exists) |
| Greyscale mode | off by default; `saturation(0)` → hover animates to colour over ~0.45 s ease |

The same values live in code: `Sources/PlazaCore/Design/Tokens.swift`. Bundle both fonts in the app's Resources
(OFL permits it) and register them with `CTFontManagerRegisterFontsForURL`.

## Screens → canvas frames
| Screen | Frame |
| --- | --- |
| Home (shelves + New since last open + Continue bar) | `#artboard-H01-Home` |
| Topics (was Genres; symbols over a grid, decision 30) | `#artboard-H02-Genre-stacks` |
| Random 10 (turntable) | `#artboard-L03-Turntable` |
| Creators (wall, merged, paid star) | `#artboard-L04-Creator-wall` |
| By length (bento) | `#artboard-L06-Bento-by-length` |
| Triage pattern | `#artboard-L07-Inbox-zero` |
| Tonight's bill | `#artboard-L08-Tonights-bill` |
| One at a time (cover flow) | `#artboard-L10-One-at-a-time` |
| Player (chapter strip, SponsorBlock hatching, no top bar) | `#artboard-P01-Player` |
| Right-click menus (video, playlist/row) | `#artboard-P02-Right-click-menus` |
| Update pop-up | `#artboard-P03-Update-pop-up` |
| Sources + fix connection | `#artboard-P04-Sources-fix-connection` |
| Settings | `#artboard-P05-Settings` |

Append each anchor to the canvas URL above.

## Top bar (every screen except the player)
Wordmark PLAZA (Michroma) with the version under it · search field (⌘F, Esc clears) · one pill holding eight view icons (Home, Creators, Genres, By length, Music | Random 10,
Tonight's bill, One at a time; active shows its name) · volume fader (also top right over a playing video) · Québec flag toggle · B/W toggle · update button (always there: check; green 5 s = up
to date; maroon pulsing = install; blue = restart).

## Creators (decision 28)
A wall of round pictures: favourites big (168 pt), a line, then everyone else (112 pt), each with its name and small platform logos. Right-click: Favourite, Same as…,
Not a creator. A creator's page: back button, picture, name, logos, star; their newest things, then "In your playlists". Esc: video → page → wall.

## Row page (decision 26)
A row's logo and title on Home are a button (small chevron). It opens the whole list under the top bar: back button, logo, title, count, then a grid
of tiles about half as big again as Home's, scrolling down. Esc: video → list → Home.

## Changes from the audit to apply to the screens
- P04: the amber "Use Touch ID" button becomes a one-line hint: "Right-click the field, then AutoFill > Passwords".
  For YouTube the fix panel shows two buttons instead: "Open Safari to sign in" and "Recheck".
- P04: a source can be in four states, not two: OK, Needs you (session), Being fixed (engine), Membership/geo
  (e.g. "PBS needs a U.S. or Canada connection").
- P01: one control bar for every source, PBS and Vimeo included (decision 21): previous/next in the list, previous/next chapter, back/ahead 10 s,
  play, time (click: time left), subtitles where there are any, picture in picture (not on PBS or Vimeo). The progress bar can be dragged.
  Controls fade after 2 s without the mouse. Space or right-click: pause · double-click: full screen · Esc: one step back (2026-12-23).
  The window takes the video's shape, so there are no black bars; Home gets its old size back (decision 23).
- P01: the download button appears only for Patreon, Substack and podcast items.
- P05: add a "Play YouTube in the official player" switch (Settings → Viewing) and show the Full Disk Access state
  with an "Open Settings" button.
