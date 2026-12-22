#!/usr/bin/env bash
# Restart resources only when nobody is on or joining: a restart with a player connected or still loading has crashed
# the game. Checked right before each restart (an install can take minutes, someone may join meanwhile):
#   - players.json is [] (it leaves out clients that are still connecting / loading), and
#   - the server log has no "Player connected" from the last 10 minutes newer than the last leave / removal.
# Refreshes first: the server re-reads fxmanifest files {} only on refresh, and a restart without it serves the new
# manifest's data_file lines with the old file list ("Unknown file in resource" / "Failed to load data file" on clients).
# usage: safe_restart.sh <resource...>     exit 3: someone is on or joining, that resource and the rest not restarted
set -euo pipefail
case "${1:-}" in ""|-h|--help) sed -n 2,8p "$0"; exit 2 ;; esac
HERE="$(cd "$(dirname "$0")" && pwd)"
REPO="${SERVER_REPO:-$(git rev-parse --show-toplevel 2>/dev/null || true)}"   # your server data repo: run from inside it, or set SERVER_REPO
LOG="${FX_LOG:-$REPO/../default/logs/fxserver.log}"
[ -f "$LOG" ] || { echo "no server log at $LOG: set FX_LOG to your fxserver.log (or SERVER_REPO)" >&2; exit 1; }
secs() { IFS=: read -r h m s <<< "$1"; echo $((10#$h * 3600 + 10#$m * 60 + 10#$s)); }
for res in "$@"; do
  p="$(curl -s --max-time 5 http://localhost:30120/players.json || echo '?')"
  [ "$p" = "[]" ] || { echo "not restarting $res: players $p" >&2; exit 3; }
  c="$(grep -n 'Player connected' "$LOG" | tail -1 || true)"
  r="$(grep -nE 'Player saved and removed|left the server' "$LOG" | tail -1 | cut -d: -f1 || true)"
  if [ -n "$c" ] && [ "${c%%:*}" -gt "${r:-0}" ]; then
    ts="$(printf '%s' "$c" | sed -n 's/^[0-9]*:\[\([0-9:]*\)\].*/\1/p')"
    age=$(( ($(secs "$(date +%H:%M:%S)") - $(secs "${ts:-00:00:00}") + 86400) % 86400 ))
    [ "$age" -ge 600 ] || { echo "not restarting $res: a player is joining (connected ${age}s ago)" >&2; exit 3; }
  fi
  [ -n "${refreshed:-}" ] || { bash "$HERE/txa.sh" refresh_res; refreshed=1; }
  bash "$HERE/txa.sh" restart_res "$res"
done
