#!/bin/bash
# Builds and runs the spike, appending everything (already redacted by the tool) to spike.log.
#   ./spike.sh engine install
#   ./spike.sh youtube resolve <id> <id>…
set -uo pipefail
cd "$(dirname "$0")"
if ! xcode-select -p 2>/dev/null | grep -q Xcode.app && [ -d /Applications/Xcode.app ]; then
  export DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer
fi
{
  echo "━━━ $(date '+%Y-%m-%d %H:%M:%S') [$(scutil --get LocalHostName 2>/dev/null || hostname -s)] plaza-spike $*"
  swift build --product plaza-spike 2>&1 | grep -E "error:|warning: unre|Compiling|Build complete" | tail -40
} | tee -a spike.log
BIN="$(swift build --show-bin-path)/plaza-spike"
[ -x "$BIN" ] || { echo "build failed — see above" | tee -a spike.log; exit 1; }
"$BIN" "$@" 2>&1 | tee -a spike.log
exit "${PIPESTATUS[0]}"
