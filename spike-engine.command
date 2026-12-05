#!/bin/bash
# Double-click: installs the engine (yt-dlp + Deno, hash-checked) and runs the anonymous YouTube spike steps.
# Output is appended to spike.log (already redacted).
cd "$(dirname "$0")"
./spike.sh engine install
./spike.sh engine status
# Three of Adam's Watch Later / subscription videos, anonymous (no cookies yet), 3 s apart.
./spike.sh youtube resolve 6Ap3OF-Qj2Y kV42fuPGaXk X8nwrzf0OzA
./spike.sh sponsorblock 1a4_xdSUvRg
./spike.sh play kV42fuPGaXk
echo "━━━ spike-engine done $(date '+%H:%M:%S')" | tee -a spike.log
