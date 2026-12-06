#!/bin/bash
# Double-click: moves ~/Downloads/google-oauth.json into Plaza's settings folder.
D="$HOME/Library/Application Support/Plaza"; mkdir -p "$D"
if [ -f "$HOME/Downloads/google-oauth.json" ]; then
  mv "$HOME/Downloads/google-oauth.json" "$D/google-oauth.json" && chmod 600 "$D/google-oauth.json" && echo "✓ google-oauth.json installed"
else echo "No ~/Downloads/google-oauth.json"; fi
ls -l "$D" | tee -a "$(dirname "$0")/prove-sources.log"
