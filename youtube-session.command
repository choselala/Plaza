#!/bin/bash
# Double-click: imports YouTube sign-in from Safari, checks Watch Later + playlists, resolves one video signed-in.
cd "$(dirname "$0")"
echo "── YouTube (Safari session)" | tee -a prove-sources.log
./spike.sh youtube session 2>&1 | tee -a prove-sources.log >/dev/null
sleep 3
./spike.sh youtube resolve kV42fuPGaXk 2>&1 | tee -a prove-sources.log >/dev/null
echo "════ done $(date '+%H:%M:%S')" | tee -a prove-sources.log
