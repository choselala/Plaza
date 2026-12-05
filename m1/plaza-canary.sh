#!/bin/bash
# [M1] plaza-canary — daily at 05:40 (launchd), before the 6 am Plex jobs.
# Anonymous, home IP, no VPN, no account sessions (the m1 holds no cookies or tokens).
#   1. read latest yt-dlp stable + Deno tags
#   2. download candidates, verify SHA-256 against the projects' own checksum files
#   3. smoke test: resolve 3 fixed public YouTube videos + fetch one segment each; SponsorBlock lookup
#   4. new stable waits 24 h (cool-off) unless the current approval is failing
#   5. write engine/approved.json, commit and push; on total failure open an `engine-broken` issue
set -uo pipefail
REPO="${PLAZA_REPO:-$HOME/Developer/Plaza}"
WORK="$HOME/Library/Application Support/Plaza/canary"
LOG="$HOME/Library/Logs/plaza-canary.log"
mkdir -p "$WORK"
exec >>"$LOG" 2>&1
echo "━━━ $(date '+%Y-%m-%d %H:%M:%S') [M1] plaza-canary"

# Fixed public test videos (plain, with chapters, long). Edit here if one disappears.
VIDEOS=("jNQXAC9IVRw" "aircAruvnKk" "zjkBMFhNj_g")

cd "$REPO" || { echo "no repo at $REPO"; exit 1; }
git pull --ff-only --quiet || { echo "pull failed"; exit 1; }

gh_latest() { curl -fsSL "https://api.github.com/repos/$1/releases/latest" | /usr/bin/python3 -c 'import sys,json;print(json.load(sys.stdin)["tag_name"])'; }
YV="$(gh_latest yt-dlp/yt-dlp)" || { echo "cannot read yt-dlp tag"; exit 1; }
DV="$(gh_latest denoland/deno)" || { echo "cannot read deno tag"; exit 1; }
CUR_YV="$(/usr/bin/python3 -c 'import json;print(json.load(open("engine/approved.json"))["ytdlp"]["version"])' 2>/dev/null)"
echo "upstream yt-dlp $YV, deno $DV; approved $CUR_YV"

CAND="$WORK/$YV"; mkdir -p "$CAND"
YASSET="yt-dlp_macos.zip"; DASSET="deno-aarch64-apple-darwin.zip"
curl -fsSL -o "$CAND/$YASSET" "https://github.com/yt-dlp/yt-dlp/releases/download/$YV/$YASSET" || exit 1
curl -fsSL -o "$CAND/SHA2-256SUMS" "https://github.com/yt-dlp/yt-dlp/releases/download/$YV/SHA2-256SUMS" || exit 1
YSHA="$(shasum -a 256 "$CAND/$YASSET" | cut -d' ' -f1)"
grep -q "^$YSHA  *$YASSET\$" "$CAND/SHA2-256SUMS" || { echo "yt-dlp hash mismatch"; exit 1; }
curl -fsSL -o "$CAND/$DASSET" "https://github.com/denoland/deno/releases/download/$DV/$DASSET" || exit 1
DSUM="$(curl -fsSL "https://github.com/denoland/deno/releases/download/$DV/$DASSET.sha256sum" | grep -Eo '[0-9a-f]{64}' | head -1)"
DSHA="$(shasum -a 256 "$CAND/$DASSET" | cut -d' ' -f1)"
[ "$DSUM" = "$DSHA" ] || { echo "deno hash mismatch"; exit 1; }
echo "hashes ok"

rm -rf "$CAND/x" && mkdir -p "$CAND/x/yt" "$CAND/x/deno"
ditto -x -k "$CAND/$YASSET" "$CAND/x/yt"; ditto -x -k "$CAND/$DASSET" "$CAND/x/deno"
YT="$(find "$CAND/x/yt" -type f -name yt-dlp_macos | head -1)"; DENO="$(find "$CAND/x/deno" -type f -name deno | head -1)"
chmod +x "$YT" "$DENO"; xattr -dr com.apple.quarantine "$CAND/x" 2>/dev/null

PASS=0
for v in "${VIDEOS[@]}"; do
  sleep 4
  J="$("$YT" --no-warnings --ignore-config --js-runtimes "deno:$DENO" -J --skip-download "https://www.youtube.com/watch?v=$v" 2>"$CAND/err.txt")"
  if [ -n "$J" ]; then
    SEG="$(printf '%s' "$J" | /usr/bin/python3 -c '
import sys,json
j=json.load(sys.stdin); f=[x for x in j.get("formats",[]) if x.get("vcodec","none")!="none" and x.get("url")]
f.sort(key=lambda x:(x.get("protocol","").startswith("m3u8"), x.get("height") or 0))
print(f[-1]["url"] if f else "")')"
    if [ -n "$SEG" ] && curl -fsS -r 0-65535 -o /dev/null "$SEG"; then PASS=$((PASS+1)); echo "  ok $v"; else echo "  segment failed $v"; fi
  else
    echo "  resolve failed $v: $(head -c 300 "$CAND/err.txt" | sed -E 's#https?://[^ ]+#‹url›#g')"
  fi
done
SB="$(curl -fsS "https://sponsor.ajay.app/api/skipSegments/$(printf 'aircAruvnKk' | shasum -a 256 | cut -c1-4)" >/dev/null && echo ok || echo fail)"
echo "smoke: $PASS/${#VIDEOS[@]} videos, sponsorblock $SB"

if [ "$PASS" -lt "${#VIDEOS[@]}" ]; then
  echo "candidate failed"
  if command -v gh >/dev/null; then
    gh issue list --label engine-broken --state open --json number -q '.[0].number' | grep -q . || \
      gh issue create --label engine-broken --title "Engine canary failed: yt-dlp $YV" --body "plaza-canary on the m1: $PASS/${#VIDEOS[@]} videos passed. See ~/Library/Logs/plaza-canary.log on the m1."
  fi
  exit 1
fi

# Cool-off: a new stable waits 24 h unless the approved one is failing too.
STAMP="$WORK/first-seen-$YV"; [ -f "$STAMP" ] || date +%s > "$STAMP"
AGE=$(( $(date +%s) - $(cat "$STAMP") ))
if [ "$YV" != "$CUR_YV" ] && [ "$AGE" -lt 86400 ] && [ "${FORCE_APPROVE:-0}" != 1 ]; then
  echo "new version in cool-off ($((AGE/3600)) h); not approving yet"; exit 0
fi

/usr/bin/python3 - "$YV" "$YSHA" "$DV" "$DSHA" <<'PY'
import json, sys, datetime
yv, ysha, dv, dsha = sys.argv[1:5]
p = "engine/approved.json"
m = json.load(open(p))
m.update({
  "approvedAt": datetime.datetime.now(datetime.timezone.utc).strftime("%Y-%m-%dT%H:%M:%SZ"),
  "approvedBy": "m1-canary",
  "notes": "Smoke-tested anonymously from the m1 (home IP, no VPN).",
})
m["ytdlp"] = {"version": yv, "asset": "yt-dlp_macos.zip", "sha256": ysha,
              "url": f"https://github.com/yt-dlp/yt-dlp/releases/download/{yv}/yt-dlp_macos.zip"}
m["deno"] = {"version": dv, "asset": "deno-aarch64-apple-darwin.zip", "sha256": dsha,
             "url": f"https://github.com/denoland/deno/releases/download/{dv}/deno-aarch64-apple-darwin.zip"}
json.dump(m, open(p, "w"), indent=2, sort_keys=True); open(p, "a").write("\n")
PY

if git diff --quiet engine/approved.json; then echo "approval unchanged"; exit 0; fi
git add engine/approved.json
git commit -q -m "Engine: approve yt-dlp $YV + Deno $DV (m1 canary)"
git push -q && echo "approved and pushed yt-dlp $YV"
