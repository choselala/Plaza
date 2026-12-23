#!/bin/bash
# Builds Plaza.app into ./build (same shape as Crate's build.sh).
#   Local:  ./build.sh  (or double-click build.command) — quits the running copy, rebuilds, reopens.
#   From the app's own updater:  PLAZA_APP_OUT=build/next ./build.sh — builds there; nothing is quit or opened.
set -euo pipefail
# Sign with this Mac's Apple Development identity so Keychain items and Full Disk Access survive rebuilds
# (ad-hoc signatures change with every build). Falls back to ad-hoc when there's no such identity.
SIGN_ID="-"
DEV_ID="$(security find-identity -v -p codesigning 2>/dev/null | awk '/"Apple Development:/{print $2; exit}' || true)"
[ -n "$DEV_ID" ] && SIGN_ID="$DEV_ID"
cd "$(dirname "$0")"
if ! xcode-select -p 2>/dev/null | grep -q Xcode.app && [ -d /Applications/Xcode.app ]; then
  export DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer
fi

OUT="${PLAZA_APP_OUT:-}"

if [ -z "$OUT" ] && pgrep -x Plaza >/dev/null; then
  echo "▸ Quitting the running Plaza…"
  osascript -e 'quit app "Plaza"' >/dev/null 2>&1 || true
  sleep 1
  pkill -x Plaza 2>/dev/null || true
fi

echo "▸ Compiling (release)…"
swift build -c release --product Plaza
BIN="$(swift build -c release --show-bin-path)"

APP="${OUT:-build}/Plaza.app"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BIN/Plaza" "$APP/Contents/MacOS/Plaza"
cp Support/Info.plist "$APP/Contents/Info.plist"
# Bundled fonts (OFL), if present: Support/Fonts/*.ttf
if ls Support/Fonts/*.ttf >/dev/null 2>&1; then mkdir -p "$APP/Contents/Resources/Fonts"; cp Support/Fonts/*.ttf "$APP/Contents/Resources/Fonts/"; fi
# Rules ship inside the app so a fresh install works offline.
mkdir -p "$APP/Contents/Resources/rules"; cp rules/*.json "$APP/Contents/Resources/rules/"
cp engine/approved.json "$APP/Contents/Resources/approved.json"

# Version: Support/Info.plist, 0.MINOR.PATCH by hand. Build number = commit count, never typed in.
BUILD="$(git rev-list --count HEAD 2>/dev/null || echo 0)"
BASE="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' Support/Info.plist)"
/usr/libexec/PlistBuddy -c "Set :CFBundleVersion $BUILD" "$APP/Contents/Info.plist"
# For the updater: which commit this is and which folder to pull and build in.
/usr/libexec/PlistBuddy -c "Add :PlazaCommit string $(git rev-parse HEAD 2>/dev/null || true)" "$APP/Contents/Info.plist"
/usr/libexec/PlistBuddy -c "Add :PlazaRepo string $PWD" "$APP/Contents/Info.plist"
echo "→ version $BASE (build $BUILD)"
# App icon (from the Adonis repo, icons/final). AppIcon.icns shows on every macOS; compiling AppIcon.icon
# (needs Xcode 26 or later) adds the glass look with dark and tinted modes. If that step fails, the .icns is used.
# actool needs full paths: it resolves relative ones against its own background helper's folder.
mkdir -p "$APP/Contents/Resources"
RES="$(cd "$APP/Contents/Resources" && pwd)"
if [ -d Support/AppIcon.icon ] && xcrun actool "$PWD/Support/AppIcon.icon" --compile "$RES" --app-icon AppIcon \
     --include-all-app-icons --platform macosx --target-device mac --minimum-deployment-target 14.0 \
     --output-partial-info-plist "$(mktemp -d)/icon.plist" --output-format human-readable-text >/dev/null 2>&1 \
   && [ -f "$RES/Assets.car" ]; then
  /usr/libexec/PlistBuddy -c "Add :CFBundleIconName string AppIcon" "$APP/Contents/Info.plist"
else
  rm -f "$RES/Assets.car"
fi
if [ -f Support/AppIcon.icns ]; then
  cp Support/AppIcon.icns "$RES/AppIcon.icns"
  /usr/libexec/PlistBuddy -c "Add :CFBundleIconFile string AppIcon" "$APP/Contents/Info.plist"
fi
codesign --force --deep --sign "$SIGN_ID" "$APP" >/dev/null

echo "✓ $APP"
[ -n "$OUT" ] || open "$APP"
