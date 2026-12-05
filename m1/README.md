# m1 helper

The headless Mac mini M1 approves engine versions daily and (later) serves the LAN relay and builds signed releases.
It holds **no** account cookies or tokens.

## Install the canary (once, over SSH: `ssh m1`)
```
cd ~/Developer && git clone https://github.com/choselala/Plaza.git   # or git pull if already there
chmod +x ~/Developer/Plaza/m1/plaza-canary.sh
cp ~/Developer/Plaza/m1/com.adamwilcox.plaza-canary.plist ~/Library/LaunchAgents/
launchctl bootstrap gui/$(id -u) ~/Library/LaunchAgents/com.adamwilcox.plaza-canary.plist
# first run now (skips the 24 h cool-off):
FORCE_APPROVE=1 ~/Developer/Plaza/m1/plaza-canary.sh; tail -30 ~/Library/Logs/plaza-canary.log
```
Needs: `gh` signed in (for pushes and the `engine-broken` issue), git push access to choselala/Plaza.
The m1 has no Xcode requirement for the canary; release builds (milestone 6) need Xcode.

## Later (milestones 1 and 6)
- `plaza-relay`: resolves anonymously with the approved engine and proxies stream bytes on the LAN, shared secret in
  each Mac's Keychain (`m1-relay-secret`). Never receives cookies.
- Self-hosted GitHub runner: builds, tests, launch-checks and signs releases with the Apple Development identity.
