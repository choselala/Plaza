# Walkthrough 2026-12-06 (MacBook M5, Plaza v0 build 15:52)

## Bugs / surprises to fix
1. **Resume doesn't resume.** Continue bar shows ~40% watched, Resume starts at 0:11; bar doesn't move after watching. Progress isn't stored or read.
2. **Check for Updates… is silent** when there's no release (repo has 0 releases). Manual check should say "Plaza 0.1 is up to date" (P03).
3. **One at a time is off-centre.** Card hugs the left edge (x=0); the Play button sits alone at the far right.
4. **Switcher pill shifts while animating.** The selected pill widens and the other icons slide, so a quick second click lands on the wrong view. Give pills a fixed width, or keep icons in place.
5. **View cross-fade overlaps text** (e.g. "CREATORS"/"GENRES" labels drawn on top of each other mid-transition).
6. **Top bar is transparent on scroll.** Home content slides under the PLAZA bar; needs the bar background/material.
7. **Player controls cover burned-in subtitles** and don't auto-hide while the pointer is still.
8. **No Settings (⌘,) and no Sources screen.** P04/P05 are designed but not reachable; there's nowhere in the app to see source health.
9. **Plaza opens into its own full-screen Space**, which hides other windows. Probably fine, but worth deciding.
10. **`youtube session` reports PASS for the cookie import even when nothing usable was imported.** Watch Later then fails "playlist does not exist" (signed out / no FDA). Count YouTube cookies after import and FAIL on zero.
11. The right-click menu has Save / Mark watched / Copy link / Open on YouTube. **"Ignore this playlist"** (Random 10 says "right-click any playlist") isn't there yet.
12. **B/W mode greys thumbnails** (hover brings colour back ✓) but the amber accents stay. Decide whether mono should be fully grey.

## Works
Home, New-since strip, Québec toggle (5 hidden, also hides from New ✓), B/W + hover, By length, Random 10 spin (draws from several playlists ✓), One at a time arrows, player with chapters, playback start in about 10–15 s (warm engine).

## Sources (prove-sources.command → prove-sources.log)
| Source | Result |
|---|---|
| YouTube playback (anonymous) | PASS: HLS 2160p, 2/2 |
| SponsorBlock | PASS: 3 segments |
| YouTube Safari session | FAIL: Watch Later "playlist does not exist" (Session 0 steps 1–2 not done) |
| YouTube Data API | FAIL: no google-oauth.json (Session 0 step 3) |
| Vimeo | FAIL: no token (Session 0 step 4) |
| Supercast | FAIL: no feed URL (Session 0 step 5) |
| Substack (martyrmade, public) | PASS: 1 media post |
| Patreon, PBS Passport | not built (no adapter yet) |
