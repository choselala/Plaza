# Session 0 — Adam's 30 minutes, click by click

Everything here needs your own accounts, so only you can do it. Do it on the Mac you're using (the MacBook Pro m5 is
fine). Nothing here goes into the repo or a chat: tokens and IDs go where each step says.

Per-Mac vs once: steps 3 (Google Cloud project) and 4 (creating the Vimeo token) happen once. Sign-ins and Keychain
entries are per Mac by design, so on the m4 later you repeat only steps 1, 2 and the two `security add-generic-password`
lines, and copy `google-oauth.json` over (AirDrop is fine).

## 1. YouTube: sign in to Safari (2 minutes)
1. Open **Safari** (not Chrome). Go to youtube.com and sign in with your Premium Google account.
2. Play any video for a few seconds so YouTube sets its cookies. Close Safari. You don't need to open it again.

## 2. Full Disk Access for the spike (1 minute)
Plaza reads YouTube cookies from Safari's cookie file, which macOS protects.
1. System Settings → Privacy & Security → **Full Disk Access**.
2. Turn on **Terminal** (the spike runs in Terminal). Later, the Plaza app itself gets the same switch.

## 3. Google Cloud project for the YouTube Data API (15 minutes)
1. Go to https://console.cloud.google.com and sign in with the same Google account.
2. Top bar → project picker → **New project** → name `Plaza` → Create. Make sure `Plaza` is selected.
3. Left menu → **APIs & Services → Library** → search "YouTube Data API v3" → **Enable**.
4. **APIs & Services → OAuth consent screen** (may be called "Google Auth Platform"):
   - User type **External** → app name `Plaza`, your email for support and developer contact → Save.
   - **Data access / Scopes** → Add → `.../auth/youtube.readonly` → Save.
   - **Audience**: add yourself as a test user, then click **Publish app** so the status is **In production**.
     (Testing mode expires the connection every 7 days.) Google will show an "unverified app" screen once per Mac —
     that's expected for a personal app.
5. **APIs & Services → Credentials → Create credentials → OAuth client ID** → type **Desktop app** → name `Plaza`.
6. Click **Download JSON**. Rename the file to `google-oauth.json` and move it to
   `~/Library/Application Support/Plaza/google-oauth.json` (create the `Plaza` folder if needed;
   in Finder: Go → Go to Folder → `~/Library/Application Support`).

## 4. Vimeo token (5 minutes)
1. Go to https://developer.vimeo.com/apps → **Create an app** (name `Plaza`, personal use, no other users).
2. In the app → **Generate an access token** → **Authenticated (you)** → scopes **Public** and **Private** → Generate.
3. Copy the token. In Terminal, run (paste the token where it says):
   `security add-generic-password -a vimeo -s com.adamwilcox.plaza -w 'PASTE_TOKEN_HERE'`

## 5. Supercast feed (2 minutes)
1. Sign in at supercast.com → your subscriptions → the show → copy the **private RSS feed** link.
2. In Terminal: `security add-generic-password -a supercast-feed -s com.adamwilcox.plaza -w 'PASTE_URL_HERE'`

## 6. Patreon, Substack, PBS
Nothing to do yet: you'll sign in to these inside Plaza's own window once the app exists.
For Substack, type the 6-digit code from the email instead of clicking the link.
For PBS, use your PBS account email and password, not "Sign in with Google".

## 7. Tell Claude Code you're done
Open Claude Code in `~/Developer/Plaza` and say: "Session 0 is done, run the spike."
