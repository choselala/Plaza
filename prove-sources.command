#!/bin/bash
# Double-click: checks every source Plaza knows about. Appends to prove-sources.log (redacted by plaza-spike).
cd "$(dirname "$0")"
LOG=prove-sources.log
T() { perl -e 'alarm shift; exec @ARGV' "$@"; }
{
echo "════ prove-sources $(date '+%Y-%m-%d %H:%M:%S') on $(scutil --get LocalHostName)"
echo "── Session 0 state"
SUP="$HOME/Library/Application Support/com.adamwilcox.plaza"; [ -d "$SUP" ] || SUP="$HOME/Library/Application Support/Plaza"
echo "support dir: $SUP"; ls "$SUP" 2>&1 | sed 's/^/   /'
for a in vimeo supercast-feed google-refresh; do
  if security find-generic-password -a "$a" -s com.adamwilcox.plaza >/dev/null 2>&1; then echo "keychain $a: present"; else echo "keychain $a: MISSING"; fi
done
[ -f "$SUP/google-oauth.json" ] && echo "google-oauth.json: present" || echo "google-oauth.json: MISSING"
} 2>&1 | tee -a $LOG
./spike.sh engine status 2>&1 | tee -a $LOG >/dev/null
./spike.sh rules check 2>&1 | tee -a $LOG >/dev/null
echo "── YouTube (playback engine)" | tee -a $LOG
T 240 ./spike.sh youtube resolve aqz-KE-bpKQ X8nwrzf0OzA 2>&1 | tee -a $LOG >/dev/null
./spike.sh sponsorblock 1a4_xdSUvRg 2>&1 | tee -a $LOG >/dev/null
echo "── YouTube (Safari session)" | tee -a $LOG
T 180 ./spike.sh youtube session 2>&1 | tee -a $LOG >/dev/null
echo "── YouTube (Data API)" | tee -a $LOG
T 150 ./spike.sh youtube api 2>&1 | tee -a $LOG >/dev/null
echo "── Vimeo" | tee -a $LOG
T 90 ./spike.sh vimeo list 2>&1 | tee -a $LOG >/dev/null
echo "── Supercast" | tee -a $LOG
T 90 ./spike.sh feeds list 2>&1 | tee -a $LOG >/dev/null
echo "── Substack" | tee -a $LOG
T 90 ./spike.sh substack list martyrmade 2>&1 | tee -a $LOG >/dev/null
echo "── Patreon / PBS: no adapter in the spike yet (milestone 3)" | tee -a $LOG
echo "════ done $(date '+%H:%M:%S')" | tee -a $LOG
