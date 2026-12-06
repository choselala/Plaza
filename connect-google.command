#!/bin/bash
# Double-click: opens Google consent for Plaza (youtube.readonly), saves the refresh token in Keychain, lists subscriptions.
cd "$(dirname "$0")"
echo "── YouTube (Data API)" | tee -a prove-sources.log
./spike.sh youtube api 2>&1 | tee -a prove-sources.log >/dev/null
tail -4 prove-sources.log
