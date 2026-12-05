# Plaza — resilience audit and build plan

Dec 5, 2026

## Bottom line

Plaza is buildable as designed, and YouTube is the only fragile source. Five findings change the brief; every other locked decision stands.

| # | Finding | What changes |
| --- | --- | --- |
| 1 | Google refuses sign-in inside embedded web views, and passkeys cannot run in a third-party WKWebView without an Apple-granted browser entitlement | YouTube signs in through Safari (web session) and the system browser (API consent). The in-app browser stays for Patreon, Substack, Vimeo and PBS |
| 2 | Chrome now binds Google session cookies to the device (DBSC, rolling out on macOS since Chrome 147) | Chrome cookies drop to last resort for YouTube. Safari is the cookie source |
| 3 | NordVPN has no split tunnelling on macOS | Fetch through the VPN while signed in; fall back to a relay on the m1 |
| 4 | YouTube's HLS streams are intermittent, and yt-dlp changed its default YouTube clients in three of its last four releases | The player needs two engines (AVPlayer and libmpv) plus a web-player safety net. Engine updates pass an m1 canary first |
| 5 | PBS protects part of its catalogue with DRM, and yt-dlp's PBS extractor has failed on and off since 2022 | PBS plays in PBS's own player inside Plaza. No native player for PBS in v1 |

The design in five lines:

1. Lists come from the most official route each site offers: YouTube Data API, Vimeo API, RSS for Substack, Supercast and Patreon audio. Signed-in web sessions fill the gaps (Watch Later, saved playlists, paid Patreon and Substack posts).
2. Streams are resolved at the moment of play and never cached. Plaza's own adapters go first for Patreon, Substack and Vimeo; yt-dlp is the engine for YouTube.
3. Sessions are per Mac. No secret syncs through iCloud, and the m1 holds no account credentials.
4. Self-healing has three layers: in-app probes and retries, a daily m1 canary that approves engine versions, and a weekly cloud job that may auto-ship only adapter, rules and pin changes.
5. Any challenge (captcha, bot check, device verification) goes to Adam through the P04 fix flow. Plaza never solves or sidesteps one.

## 1. Risk register per source

Likelihood and impact are rated Low, Med or High for one viewer using Plaza daily. "Needs Adam" always means the P04 fix flow, never an automated workaround.

### YouTube

| Failure | Likelihood | Impact | Detection | Self-heal, then human step |
| --- | --- | --- | --- | --- |
| Extraction breaks after a player change (JS challenge, client churn, SABR-only formats). yt-dlp changed default clients in [2026.08.19, 2026.10.21](https://github.com/yt-dlp/yt-dlp/releases) and [2026.11.23](https://newreleases.io/project/github/yt-dlp/yt-dlp/release/2026.11.23) | High | High | Engine output contains `challenge solving failed` or `Unable to extract`, or returns no playable format; m1 canary fails | Switch client order from the rules file; pull the m1-approved engine (stable, then nightly); play through the web-player fallback meanwhile |
| Bot check ("Sign in to confirm you're not a bot") on a NordVPN exit | Med signed in, High anonymous | High | That string in engine output; a login wall in the session probe | Retry with a fresh cookie snapshot; resolve and stream through the m1 relay; if the web session itself is challenged, badge and Adam completes it |
| Web session lost (Google security event, password change, cookies rotated after YouTube is opened in Safari) | Med | High for Watch Later and saved playlists, Med for playback | Library probe returns signed-out; Watch Later returns "playlist does not exist", which is yt-dlp's [misleading wording for an auth failure](https://github.com/kouko/youtube-summarize-scraper/pull/65) | Re-import cookies from Safari; if Safari is signed out, badge and Adam signs in there |
| API refresh token rejected. Tokens last [7 days while the Google project is in Testing](https://discuss.google.dev/t/oauth2-refresh-token-expiration-and-youtube-api-v3/160874) | High in Testing, Low in production | Med | 400 `invalid_grant` on refresh | None; badge, then one consent click in the system browser |
| Data API quota spent (10,000 units a day; list calls cost 1) | Low | Med | 403 `quotaExceeded` | Serve the cache; fall back to channel RSS; resume after midnight Pacific |
| Channel RSS returns 404 ([intermittent since December 2025](https://github.com/RSS-Bridge/rss-bridge/pull/5117)) | Med | Low | HTTP 404 on `feeds/videos.xml` | RSS is only the fallback; retry next cycle |
| Stream URL stops working (signed, short-lived, tied to the IP that resolved it) | High, normal | Low | 403 on a segment or at resume | Re-resolve and seek back to position. Never cache stream URLs. Resolver and player must leave through the same IP |
| No HLS manifest for a video ([web\_safari HLS is intermittent and being locked down](https://github.com/yt-dlp/yt-dlp/issues/17143)) | Med | Med | Resolver returns only split video and audio streams | Play through libmpv; else lower-quality progressive; else web player |
| Undocumented playlist prefixes stop working ([UULF long-form, UUSH Shorts](https://retubeapp.com/tools/youtube-channel-id-finder)) | Low | Med: Shorts leak into rows | 404 on the UULF playlist | Use the UU uploads playlist and filter by duration plus a `/shorts/` URL check |
| Google restricts the account for automated access (the [yt-dlp wiki](https://github.com/yt-dlp/yt-dlp/wiki/Extractors) warns of temporary or permanent bans) | Low at this volume | Very high | Repeated challenges; a Google security email | Rate caps below; no bulk or scheduled downloads. Human only |

Rate caps for YouTube: one resolve per play plus one hover prefetch at a time; subscriptions refresh at most hourly; Watch Later full sync at most daily, with a first-page check at launch; 2 to 5 seconds between engine calls in any batch. The yt-dlp wiki puts account sessions at roughly 2,000 videos an hour, so Plaza sits about two orders of magnitude below the limit.

### Patreon

| Failure | Likelihood | Impact | Detection | Self-heal, then human step |
| --- | --- | --- | --- | --- |
| Session expires or Patreon asks for a new-device check | Med | High | Authenticated probe returns 401 or redirects to login | Reload the session page once; then badge and Adam signs in |
| Bot-protection interstitial on a VPN exit | Med | High | HTML challenge body where JSON was expected | Load the page in the in-app browser, where a real browser passes passive checks; an interactive challenge goes to Adam |
| The web app's JSON changes shape (posts and stream endpoints are undocumented) | Med | High | Schema check fails against recorded fixtures | Weekly job patches the adapter; yt-dlp fallback meanwhile |
| Video URL returns 403 (Mux token is short-lived and [referrer-restricted](https://github.com/chrisclarks/video-grabber/pull/1)) | High, normal | Low | 403 on the manifest | Resolve at play, send Patreon as referrer, re-resolve on resume |
| yt-dlp's Patreon extractor breaks ([403 with cookies](https://github.com/yt-dlp/yt-dlp/issues/17010), [no media found](https://github.com/yt-dlp/yt-dlp/issues/17470), [app-version gate](https://github.com/yt-dlp/yt-dlp/issues/16111)) | High | Low, because it is only the fallback | Engine error on a Patreon URL | Own adapter is primary; approved engine update |
| Post embeds a YouTube or Vimeo link instead of a native upload | High, normal | Low | Post JSON has an embed URL | Route to that source's resolver; it still counts as the paid copy |
| Membership lapses or a tier changes | Low | Med | 403 on one creator while the session probe passes | Show a "membership" state, not a broken connection |

### Substack

| Failure | Likelihood | Impact | Detection | Self-heal, then human step |
| --- | --- | --- | --- | --- |
| Session cookie expires ([about three months](https://mcpservers.org/servers/cotletdev/substack-api-mcp-server)) | Med, quarterly | Med: paid posts only | Paid post returns a paywall preview | Badge; Adam signs in with the emailed code |
| The sign-in email link opens in Chrome, not Plaza | High at sign-in | Low | n/a | Fix panel says to type the 6-digit code, not click the link |
| A paid publication on its own domain does not see the session | Med | Med | Paywall on that domain only | After sign-in, visit each paid publication once in the in-app browser; use the private podcast feed for audio |
| Undocumented `/api/v1` endpoints change | Med | Med | Schema check fails | Discovery falls back to each publication's public `/feed`; weekly job patches the adapter |
| 429 from polling many publications | Low | Low | HTTP 429 | Hourly polling with conditional requests; back off |

### Vimeo

| Failure | Likelihood | Impact | Detection | Self-heal, then human step |
| --- | --- | --- | --- | --- |
| yt-dlp's Vimeo extractor breaks ([anonymous client dead since July 2026](https://github.com/yt-dlp/yt-dlp/issues/17271), [still failing in November](https://github.com/yt-dlp/yt-dlp/issues/18139)) | High | Low, because it is only the fallback | Engine error on a Vimeo URL | Player-config route is primary; approved engine update |
| Player config blocked for a private or domain-restricted video | Med | Low | 401 or 403 from the player URL | Retry inside the signed-in in-app session with the embedding page as referrer |
| API token revoked or rate-limited | Low | Med | 401, or 429 with rate-limit headers | Back off on 429; on 401 badge and Adam pastes a new token |
| Web session expires (needed only for private videos) | Low | Low | Login wall in probe | Badge; in-app sign-in |

### PBS Passport

| Failure | Likelihood | Impact | Detection | Self-heal, then human step |
| --- | --- | --- | --- | --- |
| Title is DRM-protected (PBS uses [a multi-DRM service](https://castlabs.com/press/drmtoday-used-by-pbs-to-protect-their-valuable-content/)) | High for part of the catalogue | Med | Manifest carries a DRM key system | No workaround. PBS's own player handles it in the in-app browser |
| Geo block: Passport streams only in the U.S. and Canada, and [the Canadian catalogue is smaller](https://help.pbs.org/support/solutions/articles/12000073169-using-pbs-passport-as-a-canadian-member) | High when NordVPN exits elsewhere | High | Geo error page | Message: "PBS needs a U.S. or Canada connection". Adam switches the VPN server |
| yt-dlp's PBS extractor fails ([open since 2022](https://github.com/yt-dlp/yt-dlp/issues/2606), [reported again August 2026](https://github.com/yt-dlp/yt-dlp/issues/17485)) | High | None: Plaza does not use it | n/a | n/a |
| Session or Passport activation lapses (tied to station membership) | Low to Med, yearly | High | Passport badge missing in probe | Badge; Adam signs in or renews |
| "Sign in with Google" inside the in-app browser is refused | High if he uses that method | Med | Google's "browser may not be secure" page | Use the PBS account's email and password instead |
| PBS redesigns My List or show pages | Med | Med | Schema check fails | Weekly job patches the adapter; the web view still works meanwhile |

### Supercast

| Failure | Likelihood | Impact | Detection | Self-heal, then human step |
| --- | --- | --- | --- | --- |
| Feed URL revoked or replaced when a subscription ends or restarts | Low | Med | 401, 403 or 404 on the feed | Badge; Adam pastes the new URL from his Supercast dashboard |
| Feed flagged for sharing because several Macs poll it from different IPs | Low | Med | Feed suddenly empty or blocked | One Mac polls at a time, hourly, with conditional requests |
| Feed URL leaks (it is a credential) | Low | Med | n/a | Store in Keychain; never in logs, the repo or synced settings |

## 2. Sign-in and session design

Each source has one session owner, and Plaza's engines only ever receive a read-only snapshot of it. Four sources sign in inside Plaza; YouTube signs in through Safari, because Google blocks embedded web views.

### Where each session lives

| Source | Sign-in happens in | Session lives in | Expected life | Touch ID appears |
| --- | --- | --- | --- | --- |
| YouTube, web session | Safari, once per Mac | Safari. Plaza imports the YouTube and Google cookies into its own jar and re-imports only when the jar stops working | Months; ends on a Google security event | In Safari, for the passkey or saved password |
| YouTube, Data API | System browser sheet (ASWebAuthenticationSession), once per Mac | Refresh token in Keychain | Until revoked, provided the Google project is set to "In production" | Usually not at all: Safari is already signed in |
| Patreon | In-app browser | Patreon's own WebKit data store | Weeks to months | When he fills the saved password |
| Substack | In-app browser, with the emailed 6-digit code | Substack's own WebKit data store | About three months | Never |
| Vimeo | Personal access token pasted once; in-app browser only if a followed video is private | Keychain; Vimeo's WebKit data store | Long | Only for the optional web sign-in |
| PBS Passport | In-app browser, PBS account email and password | PBS's WebKit data store | Long; Passport follows the station membership | When he fills the saved password |
| Supercast | Paste the private feed URL | Keychain | Until the subscription ends | Never |

### Why YouTube is different

- Google rejects sign-in from embedded web views. A stock WKWebView is [answered with "This browser or app may not be secure"](https://github.com/xiaoxinghu/portal/issues/133), and Google has [blocked embedded sign-in by policy since 2021](https://www.alphonsolabs.com/browser-or-app-may-not-be-secure-google-fix/).
- The proof in the brief does not transfer. The Claude desktop browser is Chromium; Plaza's in-app browser is WebKit.
- Passkeys cannot run in the in-app browser. A third-party WKWebView may use WebAuthn only for the app's own domains unless Apple grants [a restricted browser entitlement](https://github.com/diffplug/dormouse/issues/1906), which Plaza will not get.
- Chrome is a poor cookie source for Google now. [Device Bound Session Credentials](https://scotthelme.co.uk/device-bound-session-credentials-lands-in-chrome-on-macos/) tie session renewal to a key in the Secure Enclave, so cookies copied out of Chrome stop being renewable. Safari has no such binding, and Adam rarely opens it, so its YouTube cookies are not rotated under Plaza.
- Reading Safari's cookie file needs Full Disk Access for Plaza. That is one switch in System Settings, granted once per Mac.

Fallback order for the YouTube web session: Safari, then an in-app sign-in with a Safari-style user agent (works in other WebKit apps today, but against Google's sign-in policy, so off unless Adam turns it on), then Chrome.

### Storage rules

1. One persistent `WKWebsiteDataStore(forIdentifier:)` per source (macOS 14 or later), so "sign out of Patreon" wipes one store and nothing else.
2. Tokens, feed URLs and the YouTube cookie jar key go in Keychain with after-first-unlock, this-device-only access. Nothing secret goes into iCloud, the repo, logs or crash reports.
3. Sessions are per Mac. m4 and m5 each sign in once. iCloud syncs watched state, pins and ignores only.
4. Engines get cookies as a temporary Netscape `cookies.txt` with mode 0600, written just before the call and deleted after. The web store stays the source of truth.
5. No scripts are injected on any sign-in page, and Plaza never reads form fields. This is what "the app never sees the password" means in a web view, so make it a hard rule with a test.

### Surviving restarts, reboots and updates

- App restarts and reboots: WebKit stores and Keychain items persist. FileVault unlock at login already gates both viewing Macs.
- App updates: keep the bundle identifier fixed (`com.choselala.Plaza`) and sign every build with the same identity. An ad-hoc signature changes with each build, which makes Keychain ask again and can drop the Full Disk Access grant.
- macOS updates: stores and Keychain carry over. A major upgrade can reset privacy grants, so the YouTube probe treats "cannot read Safari cookies" as its own state with a button that opens the right Settings pane.
- Keep-alive: at launch and every 6 to 12 hours while running, load one light signed-in page per source in a hidden web view. This lets each site rotate its own cookies and doubles as the health probe.

### Touch ID

Touch ID appears in two places only: the system Passwords sheet when Adam fills a saved login, and the passkey prompt in Safari. Since macOS 14, [AutoFill > Passwords is in the right-click menu of any text field in any app](https://sixcolors.com/post/2023/10/quick-tip-macos-sonoma-ios-17s-autofill-everywhere-is-a-lifesaver/), which is how saved logins reach the in-app browser. The inline key-icon dropdown is Safari-only, so the amber "Use Touch ID" button in P04 becomes a one-line hint: "Right-click the field, then AutoFill > Passwords".

### Fix-connection flow (P04)

1. A probe fails. Plaza classifies it as engine, session, network or VPN, or membership. Only "session" can light "Needs you".
2. Silent repair, at most three tries over 30 minutes: reload the session page, re-import or re-snapshot cookies, re-probe.
3. Still failing: the Sources icon gets a dot and the row turns amber. Cached items from that source stay visible; play buttons show a lock.
4. Adam clicks Fix. The right panel opens the site's own sign-in page in that source's store. For YouTube the panel has two buttons instead: "Open Safari to sign in" and "Recheck".
5. He signs in. Any captcha, emailed code or device check appears on that page and he completes it himself.
6. Plaza sees the probe pass, closes the panel, turns the row green and runs the queued refresh.

## 3. Engine and dependency map

yt-dlp is confirmed as the YouTube engine and demoted to fallback everywhere else. Nothing is forked; everything outside Apple's frameworks is pinned to an exact version and hash.

| Job | Build on | Why | How it updates | Pin or fork |
| --- | --- | --- | --- | --- |
| YouTube stream resolving, Watch Later, saved playlists, chapters | [yt-dlp](https://github.com/yt-dlp/yt-dlp), official `yt-dlp_macos` build (the unpacked `.zip` variant starts faster) | The only project that tracks YouTube's changes within days. Latest stable is 2026.11.23 | Silently, outside app releases: Plaza installs only the version named in the m1-approved manifest, after checking its SHA-256 | Pin version and hash. Stable channel; nightly only while stable fails the canary. Never run `yt-dlp -U`: the 2026.10.21 notes [advise against the self-updater](https://github.com/yt-dlp/yt-dlp/releases/tag/2026.10.21) on older builds, and one app's in-app updater [pulled a build that hung](https://github.com/archisvaze/arcdlp/issues/40) |
| JavaScript challenges for yt-dlp | [Deno](https://github.com/yt-dlp/yt-dlp/wiki/EJS) 2.3 or later, one bundled binary | yt-dlp's default and recommended runtime; the solver scripts already ship inside the official yt-dlp binary | Same manifest as yt-dlp; changes only when yt-dlp raises its minimum | Pin. Leave `--remote-components` off |
| PO tokens | Nothing in v1 | The [PO Token Guide](https://github.com/yt-dlp/yt-dlp/wiki/PO-Token-Guide) says Premium subscribers do not need a stream token, and the `tv` clients need none. Token generators exist to get past the bot check, which the brief rules out | n/a | n/a |
| YouTube subscriptions, own playlists, liked, new uploads | YouTube Data API v3 over URLSession; consent through ASWebAuthenticationSession with PKCE | Stable contract, 1 unit per list call, 10,000 a day. New uploads come from each channel's UULF playlist, so Shorts never enter | Apple frameworks; no library | Own Google Cloud project, scope `youtube.readonly`, publishing status "In production" |
| YouTube new-upload fallback | Channel RSS `feeds/videos.xml` | Free and unauthenticated, so the m1 can poll it | n/a | Fallback only: it returns 404 in bursts and mixes Shorts in |
| Sponsor segments and community chapters | [SponsorBlock API](https://wiki.sponsor.ajay.app/w/API_Docs), called directly | One GET per video using the 4-character hash-prefix route, so the server never learns which video. Ask for `sponsor`, `selfpromo`, `interaction`; action types `skip` and `chapter` | n/a | No library. Cache per video; a miss or outage means no skips, never an error. Follow the attribution template linked from the docs |
| Patreon posts and video | Own adapter on the web app's JSON, fetched inside the signed-in in-app session; private audio RSS where the creator offers it | Patreon's official API is creator-side: [patrons cannot list the posts they pay for](https://nicholas.cloud/blog/following-patreon-creators-via-rss/). yt-dlp's Patreon extractor broke three ways in 2026 | Weekly job, tested against recorded fixtures | yt-dlp as fallback only |
| Substack posts, video and audio | Public `/feed` RSS for discovery; private podcast feed for paid audio; `/api/v1` inside the session for paid video | Substack's official API [only looks up public profiles](https://dev.to/equinoxaifinancergb/does-substack-have-an-api-2026-and-what-you-can-actually-get-29il) | Weekly job, fixtures | yt-dlp as fallback only |
| Vimeo follows, likes, watch later | Vimeo API with a personal access token (scopes `public`, `private`); playback from the `player.vimeo.com` config | Documented API and rate limits. The player URL kept working when yt-dlp's anonymous client died | Weekly job checks the endpoints | yt-dlp as fallback only |
| PBS Passport | PBS's own web player in the in-app browser; lists read from My List and show pages in the session | DRM and the broken extractor make any other route unreliable | Weekly job, fixtures | yt-dlp not used |
| Supercast and other podcast feeds | [FeedKit](https://github.com/nmdias/FeedKit) through Swift Package Manager | Plain RSS with enclosures | Dependabot-style bump in the weekly job | Pin the tag |
| Cookie handling | WebKit's `WKHTTPCookieStore`; a small in-house Netscape `cookies.txt` writer; `yt-dlp --cookies-from-browser safari --cookies <jar>` for the Safari import | No third-party cookie library touches a session | With the engine | n/a |
| Playback | AVPlayer for HLS and progressive streams (PiP and AirPlay built in); [MPVKit](https://github.com/mpvkit/MPVKit) (libmpv) for split video and audio streams; chromeless official player in a web view as last resort | Patreon, Substack, Vimeo and podcasts are HLS or MP3 and go straight to AVPlayer. YouTube gives HLS only some of the time. [nanoyt](https://github.com/vietphuon/nanoyt) shows the AVPlayer plus yt-dlp HLS route working on 2026.11.23 | SPM pin, bumped by the weekly job | Pin. AirPlay and PiP are guaranteed only on the AVPlayer path |
| App updates | The existing Adonis updater | One pattern across his apps | As today | n/a |

Rejected: YouTube.js and YouTubeKit (a second moving part that breaks on the same YouTube changes, with fewer maintainers), public Invidious or Piped instances (blocked often, and they would see his viewing), and gallery-dl for Patreon (built for bulk archiving).

Engine layout on disk: `~/Library/Application Support/Plaza/engine/<version>/` with a `current` symlink and the two previous versions kept for rollback. The app bundle carries a baseline copy so a fresh install plays before its first manifest check.

## 4. Self-healing loop

Three layers heal Plaza, each slower and more powerful than the one before: the app repairs a session or switches engine in seconds, the m1 approves engine versions daily, and a weekly cloud job changes code.

### Layer 1: in the app (m4 and m5)

Every engine or adapter error is matched to a signature in `rules/signatures.json`, and the signature picks the repair. The app walks this ladder and stops at the first step that works:

1. Retry once after a short wait.
2. Re-resolve the stream (covers expired and IP-bound URLs).
3. Refresh the cookie snapshot from the session owner.
4. Try the next entry in the source's `clientOrder` or the next adapter (own adapter, then yt-dlp).
5. Install a newer approved engine if the manifest names one.
6. For YouTube only: resolve and stream through the m1 relay.
7. Play through the site's own player in a web view.
8. Mark the source "Needs you" (session) or "Being fixed" (engine), and report the signature to the m1.

The app posts one redacted health line per source to the m1 when it is reachable on the LAN: source, state, signature, engine version, time. No URLs, titles, cookies or tokens.

### Layer 2: the m1, daily

A launchd job at 05:40, ahead of the 6 am Plex jobs, runs `plaza-canary`. The m1 has no VPN and no account sessions, so every test is anonymous and from the home IP.

| Step | What it does | Pass means |
| --- | --- | --- |
| Check upstream | Read the latest yt-dlp stable and nightly tags and the Deno version | n/a |
| Fetch and verify | Download a candidate; compare its SHA-256 with the release's `SHA2-256SUMS` | Hash matches |
| Smoke test | Resolve three fixed public YouTube videos (plain, with chapters, long); fetch one stream segment each; one public Vimeo video through the player URL; one SponsorBlock lookup; one public Substack video post | Every resolve returns a playable format and the segment downloads |
| Cool-off | A new stable waits 24 hours before approval unless the current engine is failing | n/a |
| Approve | Write `engine/approved.json` (version, hash, client order, date) and commit it | m4 and m5 pick it up at next launch or within 6 hours |
| Report | Merge the apps' health lines into `health/latest.json` and commit | The weekly job has real field data |

If every candidate fails, the m1 keeps the current approval and opens a GitHub issue labelled `engine-broken`. The same helper process serves the LAN relay for decision 6.

### Layer 3: the weekly cloud job

A cloud scheduled task runs on Mondays at 04:20 Montréal time on Opus 5.5, beside the daily audit. It cannot reach signed-in sites and its IP would be bot-checked, so it reads and writes code only.

1. Read `health/latest.json`, open `engine-broken` issues, and upstream changes since the last run (yt-dlp release notes and issues for YouTube, Patreon, Vimeo and Substack; the SponsorBlock docs).
2. If nothing is failing and nothing relevant changed, write a three-line report and stop. No churn.
3. Otherwise patch adapters, rules, pins or fixtures on a branch `auto/<year>-W<week>` and open a pull request with release notes written for Adam.

### Gates for an automatic release

All four must be green, or the pull request waits for Adam.

| Gate | Check | Run by |
| --- | --- | --- |
| Scope | The diff touches only `Sources/Adapters/`, `rules/`, `engine/`, `Tests/Fixtures/` and the changelog | Script in CI |
| Build and unit tests | App builds; adapter tests pass against recorded fixtures for all six sources | m1 as a self-hosted GitHub runner |
| Live smoke | The canary suite passes on the built branch | m1 |
| Launch check | The built app starts, loads its database and shows Home without a crash in 60 seconds | m1 |

Anything that touches sign-in, cookies, Keychain, the updater, entitlements or `Info.plist` is never auto-shipped. It goes to Adam as a pull request he approves from his phone.

### Rollback

- Engine: point `approved.json` back to the previous version. The apps keep the last three engines on disk, so the switch needs no download.
- App: the updater keeps the previous build as `Plaza.previous.app`. A new build that fails its own launch check twice restores the previous one and reports it.
- Code: revert the merge on `main`; the m1 ships the revert as a patch release.
- Kill switch: `"autoShip": false` in `rules/release.json` turns every automatic release into a pull request.

## 5. The seven delegated decisions

| # | Decision | Reason | Fallback |
| --- | --- | --- | --- |
| 1. Touch ID | At sign-in only. Never to open Plaza, never at relaunch. Expect three or four prompts per Mac on day one, then one only when a site really signs him out | macOS login and FileVault already gate both viewing Macs, and an app lock would add prompts without protecting sessions that Safari holds anyway | If he later wants a lock, add an optional "require Touch ID after 7 days idle" switch; it changes nothing in the session design |
| 2. Broken-session alert | Both, in tiers. The P04 badge and amber row appear at once. One macOS notification per source per break, sent only after silent repair has failed for 24 hours, and only for sources he pays for | A trusted app does not notify about things it can fix itself, and never repeats itself | Settings switch: badge only |
| 3. Fetching per source | A blend. YouTube: Data API for subscriptions, own playlists, liked and new uploads; signed-in session through yt-dlp for Watch Later, saved playlists, saved Shorts and stream resolving. Patreon and Substack: signed-in in-app session, plus RSS where it exists. Vimeo: official API. PBS: in-app session and PBS's player. Supercast: RSS | The official route is used wherever one exists because it has a contract; sessions are used only for what no API exposes | YouTube lists fall back to the session (yt-dlp `:ytsubs`) and then to RSS; every source falls back to its site's own page in the in-app browser |
| 4. Weekly job split | Cloud task on Opus 5.5, Mondays 04:20: reads health data and upstream changes, patches adapters, rules and pins, opens a pull request. m1: daily canary, engine approval, health aggregation, CI runner, release builds, LAN relay. The m1 holds no account credentials | The cloud cannot reach signed-in sites and would be bot-checked; the m1 is always on, has a home IP and no VPN, but has FileVault off, so no sessions belong there | If the m1 is down, apps keep their current approved engine and the cloud job's pull requests wait. Escalate a fix that fails twice to Fable by hand |
| 5. New-upload notifications | None. The "New since last open" strip is the notification. One addition: a dock badge counting new items from pinned creators, on by default, with a switch | Plaza is meant to be calm and click-driven, and pins already mark who matters | A daily digest is a round-2 item if he misses things |
| 6. NordVPN | Fetch straight from the viewing Mac, through the VPN, signed in. If YouTube challenges that Mac, Plaza resolves and streams through a small relay on the m1 for that session. No split tunnelling: [NordVPN's macOS app does not have it](https://machow2.com/split-tunneling-mac/) | Stream URLs are tied to the IP that resolved them, so resolve and playback must share one exit. A signed-in Premium session is far less likely to be bot-checked than an anonymous one | Away from home on the m5, where the m1 is unreachable: play through the official player in the in-app browser, or Adam pauses the VPN |
| 7. Engine choice | Extraction: yt-dlp with Deno for YouTube only; own adapters for Patreon, Substack and Vimeo; PBS's web player. SponsorBlock: its API directly. Feeds: RSS with FeedKit. Cookies: WebKit's store plus a snapshot file | Section 3 has the full map | Section 3 lists the fallback per job |

The relay in decision 6 is a plain HTTP service on the m1, bound to the LAN address, with a shared secret kept in each Mac's Keychain. It resolves anonymously with the approved engine and proxies the stream bytes. It never receives cookies.

## 6. Flags

Twelve items in the brief are risky, against a site's terms, or likely to break. Each has a safer alternative that is already built into the design as a fallback or a default.

| Flag | Why it matters | Safer alternative |
| --- | --- | --- |
| Native YouTube playback through yt-dlp | [YouTube's terms](https://www.youtube.com/static?gl=GB&template=terms) allow access only as the service permits, and the yt-dlp wiki warns that accounts used this way can be banned. The stake is a Premium account on his main Google identity | The official player in the in-app browser is ad-free with Premium and within the terms. It ships as the fallback; a Settings switch can make it the default for YouTube |
| Download button on YouTube items | Saving YouTube video outside the YouTube app is the clearest terms breach in the brief | Offer downloads for Patreon, Substack and podcast items only, where creators provide files or feeds. Leave YouTube offline viewing to the YouTube app |
| One app mixing Data API results with scraped YouTube data | Google can disable an API project it judges non-compliant | Keep the API project personal and read-only. Plaza still works without it, through the session and RSS |
| In-app Google sign-in with a Safari-style user agent | Works in other WebKit apps today but goes around Google's embedded-browser block, and Google can close it at any time | Safari sign-in plus cookie import. The in-app route stays off unless Adam turns it on |
| Full Disk Access for Plaza | Needed to read Safari's cookie file. It also lets Plaza, and the engines it launches, read everything in his home folder | Run only hash-verified engines from the approved manifest. Round 2: move the import into a separate helper so the main app holds no such grant |
| Auto-shipping code written by an AI job into an app that holds sessions | A bad change could leak or break sign-in on both Macs | The scope gate in section 4: only adapters, rules, pins and fixtures ship unattended |
| SponsorBlock on merged duplicates | Segments are timed for the YouTube upload. The Patreon cut of the same video is often a different length, so skips would land in the wrong place | Apply segments only when the YouTube copy is playing, or when both copies' durations match within one second |
| Pushing watched state back to each site | Only YouTube has a known route (yt-dlp `--mark-watched`). Elsewhere it means undocumented write calls on paid accounts | v1: mark watched on YouTube only; keep the rest local and in iCloud |
| Undocumented Patreon and Substack endpoints | Both sites' terms restrict automated access, and both change these endpoints without notice | Keep volume to one viewer's use, fetch inside the signed-in browser session, and prefer the private RSS feeds each site documents |
| Private feed URLs (Supercast, Patreon audio, Substack podcast) | Each URL is a credential, and Patreon [counts the devices using a feed](https://support.patreon.com/hc/en-us/articles/360001830391-RSS-feed-security-protection) | Keychain only; poll from one Mac at a time; never sync or log them |
| Google Cloud project left in "Testing" | The API connection would break every 7 days | Set publishing status to "In production" on day one and expect the "unverified app" screen once per Mac |
| NordVPN exit country | PBS streams only to the U.S. and Canada, and catalogue and bot-check behaviour change with the exit | Show the exit country beside the PBS row when a geo error appears; keep a Canadian server as his default |

Two smaller notes. "Liked videos" is empty on his account, so treat an empty Liked list as normal. The Québec filter cannot rely on YouTube's language fields, which many channels leave blank; use a per-channel rule seeded with Radio-Canada's channels, detect language from titles with Apple's NaturalLanguage framework as a hint, and let a right-click override either way.

## 7. Not verified

Nothing below was tested on Adam's Macs or accounts; this audit read documentation, release notes and issue trackers only. The first build session settles items 1 to 8.

| # | Open point | How to settle it |
| --- | --- | --- |
| 1 | Which stream formats his Premium account gets per yt-dlp client: whether HLS is present, the top resolution, and whether signed-in requests through NordVPN are bot-checked | Run `yt-dlp -F` with Safari cookies on the m4 (VPN on) for five of his videos |
| 2 | Whether cookies copied from Chrome still work for YouTube on his Macs. The DBSC conclusion is reasoned from how it works, not tested, and the rollout is staged | Try `--cookies-from-browser chrome` once and again an hour later |
| 3 | Whether the right-click AutoFill > Passwords item appears in a WKWebView form field on his macOS version. The source says "any app"; an Apple forum thread reports no inline dropdown in web views | Open a sign-in page in a bare WKWebView test window |
| 4 | Whether Google refuses sign-in in a stock WKWebView on macOS today. Reports from October and November 2026 say yes | Same test window, `accounts.google.com` |
| 5 | Patreon: whether his three creators post native video or YouTube and Vimeo embeds, whether they offer private RSS, the current JSON shapes, and whether Patreon shows a challenge in the in-app browser | Sign in and record one posts response per creator as a fixture |
| 6 | Substack: the video endpoints, whether a paid publication sits on its own domain, and whether the session carries over to it | Sign in and record fixtures |
| 7 | PBS: his station, which of his titles are DRM-protected, how he signs in, and whether PBS's player runs correctly in a WKWebView | Sign in and play one Passport episode in the test window |
| 8 | Vimeo: that `/me/feed`, `/me/likes` and `/me/watchlater` work on a free account, and how he signs in | Three API calls with the personal access token |
| 9 | How the Adonis updater signs builds and reaches private repos. This decides whether Keychain and Full Disk Access survive updates, and how apps read `approved.json` | Read the updater code in an existing Adonis app |
| 10 | Whether the m1 has Xcode and can act as a self-hosted GitHub runner | Check on the m1 over SSH |
| 11 | SponsorBlock's licence wording and any limit on read requests. The docs name an attribution template and give no read limit | Read the linked licence page before release |
| 12 | Google's rules on unverified apps in production for the `youtube.readonly` scope. Forum answers say personal use under 100 users works with a warning screen | Publish the project and complete one consent |
| 13 | The full 2026.11.23 changelog and whatever shipped after 1 December. Default clients move with every release | The canary reads release notes daily |
| 14 | Maintenance status of FeedKit and MPVKit | Check last release dates when adding the packages |
| 15 | The canvas itself was read as source and index only (P04 in full). H01, P01, P03 and P05 were not rendered or reviewed | Opus builds the interface from the canvas directly |

Some figures come from search-result summaries rather than pages read in full: the Substack cookie lifetime, the UULF and UUSH prefixes, and the DBSC rollout dates.

## 8. What Opus builds first

Build the connection layer before any interface: a command-line spike that proves each source on the m4 with the VPN on. If a source fails here, no screen can save it.

### Session 0: accounts and repo (Adam, about 30 minutes)

1. Create the private repo `choselala/Plaza` and clone it to `~/Developer/Plaza` on m4, m5 and m1.
2. In Google Cloud: new project, enable YouTube Data API v3, configure the consent screen as External, add scope `youtube.readonly`, create an OAuth client, then set publishing status to "In production".
3. Sign in to YouTube in Safari on the m4.
4. On Vimeo's developer site: create an app and a personal access token with scopes `public` and `private`.
5. Copy his Supercast feed URL from the Supercast dashboard.

### Session 1: the spike (Claude Code on the m4)

A Swift package `PlazaCore` with a `plaza-spike` command. Each subcommand prints PASS or FAIL and saves a redacted fixture.

| Order | Command | Passes when |
| --- | --- | --- |
| 1 | `engine install` | yt-dlp and Deno are downloaded, hash-checked and run from Application Support |
| 2 | `youtube api` | Consent completes; subscriptions, own playlists and one UULF playlist list correctly |
| 3 | `youtube session` | Safari cookies import; Watch Later returns about 874 items; saved playlists list |
| 4 | `youtube resolve <id>` | Returns a playable URL with the VPN on, and prints which client and format type it got |
| 5 | `play <url>` | 30 seconds play in a bare AVPlayer window; a split-stream video plays in libmpv |
| 6 | `sponsorblock <id>` | Segments and chapters return through the hash-prefix route |
| 7 | `webview <source>` | A test window signs in to Patreon, Substack and PBS, survives an app restart, and shows whether AutoFill > Passwords appears |
| 8 | `patreon list`, `substack list`, `vimeo list`, `feeds list` | Each returns his real items and resolves one to a stream that plays |

The spike's results replace section 7. Opus then writes the architecture and milestone plan from facts.

### After the spike, in this order

1. Engine manager and `approved.json`, then the m1 canary and relay. Self-healing exists before there is anything to heal.
2. Session layer and the P04 Sources screen, including the fix flow.
3. Local database and sync for the six sources.
4. Player with both engines, SponsorBlock and the chapter strip (P01).
5. Home (H01), then the other six views.
6. Weekly cloud job and release gates, once there is a release to gate.

### Hard rules for Plaza's CLAUDE.md

- Never solve, skip or automate a captcha, bot check or device verification. Show it to Adam.
- Never inject scripts into, or read fields from, a sign-in page.
- Never write cookies, tokens, feed URLs or full request URLs to logs, fixtures, the repo or iCloud.
- Resolve streams at play time. Never store a stream URL.
- Run only engines named in `approved.json` whose hash matches. Never call `yt-dlp -U`.
- Respect the YouTube rate caps in section 1.
- The m1 holds no account cookies or tokens.
- Unattended releases may change only adapters, rules, pins and fixtures.

## Sources

Read on 5 December 2026. Stored copies of some pages were a few weeks old.

- yt-dlp: [PO Token Guide](https://github.com/yt-dlp/yt-dlp/wiki/PO-Token-Guide), [Extractors wiki](https://github.com/yt-dlp/yt-dlp/wiki/Extractors), [EJS wiki](https://github.com/yt-dlp/yt-dlp/wiki/EJS), [releases](https://github.com/yt-dlp/yt-dlp/releases), [2026.10.21 notes](https://github.com/yt-dlp/yt-dlp/releases/tag/2026.10.21), [2026.11.23 notes](https://newreleases.io/project/github/yt-dlp/yt-dlp/release/2026.11.23)
- yt-dlp issues: [HLS manifest missing #17143](https://github.com/yt-dlp/yt-dlp/issues/17143), [Vimeo #17271](https://github.com/yt-dlp/yt-dlp/issues/17271), [Vimeo #18139](https://github.com/yt-dlp/yt-dlp/issues/18139), [Patreon #17010](https://github.com/yt-dlp/yt-dlp/issues/17010), [Patreon #17470](https://github.com/yt-dlp/yt-dlp/issues/17470), [Patreon #16111](https://github.com/yt-dlp/yt-dlp/issues/16111), [PBS #2606](https://github.com/yt-dlp/yt-dlp/issues/2606), [PBS #17485](https://github.com/yt-dlp/yt-dlp/issues/17485)
- Google and YouTube: [playlists.list reference](https://developers.google.com/youtube/v3/docs/playlists/list), [Data API revision history](https://developers.google.com/youtube/v3/revision_history), [refresh-token expiry thread](https://discuss.google.dev/t/oauth2-refresh-token-expiration-and-youtube-api-v3/160874), [YouTube Terms of Service](https://www.youtube.com/static?gl=GB&template=terms), [RSS 404 report](https://github.com/RSS-Bridge/rss-bridge/pull/5117), [UULF and UUSH prefixes](https://retubeapp.com/tools/youtube-channel-id-finder)
- Sign-in on macOS: [Google blocks WKWebView sign-in](https://github.com/xiaoxinghu/portal/issues/133), [embedded-browser policy history](https://www.alphonsolabs.com/browser-or-app-may-not-be-secure-google-fix/), [passkey entitlement for WKWebView](https://github.com/diffplug/dormouse/issues/1906), [AutoFill in any app](https://sixcolors.com/post/2023/10/quick-tip-macos-sonoma-ios-17s-autofill-everywhere-is-a-lifesaver/), [DBSC on macOS](https://scotthelme.co.uk/device-bound-session-credentials-lands-in-chrome-on-macos/), [DBSC explained](https://www.corbado.com/blog/device-bound-session-credentials-dbsc), [Keychain failure reads as missing playlist](https://github.com/kouko/youtube-summarize-scraper/pull/65)
- Other sources: [SponsorBlock API](https://wiki.sponsor.ajay.app/w/API_Docs), [Patreon API scopes](https://docs.patreon.com/), [Patreon private RSS](https://support.patreon.com/hc/en-us/articles/213557023-Enable-audio-RSS-feeds-for-my-members), [Patreon feed security](https://support.patreon.com/hc/en-us/articles/360001830391-RSS-feed-security-protection), [Patreon Mux tokens](https://github.com/chrisclarks/video-grabber/pull/1), [Substack API scope](https://dev.to/equinoxaifinancergb/does-substack-have-an-api-2026-and-what-you-can-actually-get-29il), [Substack sign-in by emailed code](https://dev.to/niamtokik/substack0-authentication-and-content-management-119n), [Substack cookie lifetime](https://mcpservers.org/servers/cotletdev/substack-api-mcp-server), [Vimeo rate limits](https://help.vimeo.com/hc/en-us/articles/12427783954065-Rate-limits), [Vimeo personal access tokens](https://help.vimeo.com/hc/en-us/articles/12427789081745-How-do-I-generate-a-personal-access-token), [PBS Passport in Canada](https://help.pbs.org/support/solutions/articles/12000073169-using-pbs-passport-as-a-canadian-member), [PBS DRM vendor](https://castlabs.com/press/drmtoday-used-by-pbs-to-protect-their-valuable-content/), [Supercast feeds](https://supercast.com/blog/what-is-a-private-rss-feed)
- Network and tooling: [NordVPN split tunnelling on Mac](https://machow2.com/split-tunneling-mac/), [in-app updater pulled a broken yt-dlp build](https://github.com/archisvaze/arcdlp/issues/40), [nanoyt](https://github.com/vietphuon/nanoyt)
- Adam's documents: [Plaza audit brief](https://claude.ai/artifact/3VTCnXZAZoeJDc9eAh3xau), [Plaza design canvas](https://claude.ai/artifact/GCKhxShJHaRrfEKf1zp91N)
