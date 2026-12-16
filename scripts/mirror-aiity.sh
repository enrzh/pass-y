#!/usr/bin/env bash
# Copies this site to https://aiity.de/pass-y/ (Caddy on the VPS serves /root/apps_edge_vps/caddy/sites/aiity as aiity.de).
# Run it after `python3 scripts/home.py` and pushing (add --dry-run to look). Only /pass-y/ is written, and --delete only
# works inside it. Caddy needs no restart.
set -euo pipefail
cd "$(dirname "$0")/.."
DEST="vps:/root/apps_edge_vps/caddy/sites/aiity/pass-y/"
EXTRA=("$@")
rsync -rlt --delete --exclude '.*' --exclude 'scripts' --exclude '*.md' ${EXTRA[@]+"${EXTRA[@]}"} ./ "$DEST"
if [[ " ${EXTRA[*]:-} " != *" --dry-run "* ]]; then
  ssh vps 'chmod -R a+rX /root/apps_edge_vps/caddy/sites/aiity/pass-y' < /dev/null
  for path in "" en/ privacy.html en/privacy.html home.js images/de/iphone-home.jpg; do
    printf '%s  ' "https://aiity.de/pass-y/$path"; curl -s -o /dev/null -m 15 -w '%{http_code}\n' "https://aiity.de/pass-y/$path"
  done
fi
