#!/usr/bin/env bash
# quiet.sh on|off: no ambient traffic or peds while testing. `on` replaces the harness_quiet resource
# in $REPO/resources/[harness]/ (kept out of git via .git/info/exclude, never committed), refreshes and ensures it;
# `off` stops it. It is never in server.cfg, so a server restart also turns it off. No streamed assets.
# The client sets population budgets to 0; it does not delete cars. Env: SERVER_REPO (default: the git repo you run it from).
set -euo pipefail
H="$(cd "$(dirname "$0")" && pwd)"
REPO="${SERVER_REPO:-$(git rev-parse --show-toplevel 2>/dev/null || true)}"
[ -d "$REPO/resources" ] || { echo "no resources/ in '$REPO': run inside your server data repo or set SERVER_REPO" >&2; exit 1; }
case "${1:-}" in
  on)
    DST="$REPO/resources/[harness]/harness_quiet"
    rm -rf "$DST"
    mkdir -p "$DST" && cp "$H/resources/harness_quiet/"* "$DST/"
    EX="$(git -C "$REPO" rev-parse --git-path info/exclude 2>/dev/null || true)"
    if [ -n "$EX" ]; then
      case "$EX" in /*|?:*) ;; *) EX="$REPO/$EX" ;; esac
      mkdir -p "$(dirname "$EX")"; grep -qxF '/resources/\[harness\]/' "$EX" 2>/dev/null || echo '/resources/\[harness\]/' >> "$EX"
    fi
    bash "$H/txa.sh" refresh_res >/dev/null && bash "$H/txa.sh" ensure_res harness_quiet ;;
  off) bash "$H/txa.sh" stop_res harness_quiet ;;
  *) echo "usage: quiet.sh on|off" >&2; exit 2 ;;
esac
