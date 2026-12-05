#!/bin/bash
# Double-click: builds Plaza's package, runs the tests and the spike checks that need no accounts.
# Everything goes to check.log beside this file.
cd "$(dirname "$0")"
LOG=check.log; : > "$LOG"
if ! xcode-select -p 2>/dev/null | grep -q Xcode.app && [ -d /Applications/Xcode.app ]; then
  export DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer
fi
{
  echo "━━━ $(date '+%Y-%m-%d %H:%M:%S') check on $(scutil --get LocalHostName 2>/dev/null)"
  echo "▸ swift build"
  swift build 2>&1 | grep -E "error:|warning:|Build complete|Compiling" | tail -80
  echo "BUILD EXIT ${PIPESTATUS[0]}"
  echo "▸ swift test"
  swift test 2>&1 | grep -E "error:|failed|passed|Executed|Test Suite" | tail -60
  echo "TEST EXIT ${PIPESTATUS[0]}"
  BIN="$(swift build --show-bin-path)/plaza-spike"
  if [ -x "$BIN" ]; then
    echo "▸ rules check";   "$BIN" rules check
    echo "▸ sponsorblock";  "$BIN" sponsorblock 1a4_xdSUvRg
    echo "▸ quebec";        "$BIN" quebec "L'esprit impressionniste de la maison et des jardins de Monet"
    echo "▸ quebec";        "$BIN" quebec "The Absolute Debacle of Person of the Century"
    echo "▸ substack";      "$BIN" substack list tedgioia
  fi
  echo "━━━ done $(date '+%H:%M:%S')"
} 2>&1 | tee -a "$LOG"
