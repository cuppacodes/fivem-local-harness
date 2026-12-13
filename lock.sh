#!/usr/bin/env bash
# One game, several agents: whoever holds this lock drives the FiveM client (cycle.sh, remote.sh, game.ps1 input).
#   lock.sh acquire <owner> [minutes=30]   take it (or extend your own); exit 3 if someone else holds a live one
#   lock.sh release <owner>                give it back (only your own)
#   lock.sh status                         "free" or "<owner> until <time>"
#   lock.sh check <owner>                  exit 3 if someone else holds a live one (what the scripts call)
# The file is ~/.claude/fivem-harness.lock: line 1 owner, line 2 expiry (epoch s). An expired lock is free.
set -uo pipefail
F="$HOME/.claude/fivem-harness.lock"
now=$(date +%s)
holder() { [ -f "$F" ] && [ "$(sed -n 2p "$F")" -gt "$now" ] 2>/dev/null && sed -n 1p "$F"; }
cmd="${1:-status}"; me="${2:-}"
case "$cmd" in
  acquire)
    [ -n "$me" ] || { echo "lock.sh acquire <owner> [minutes]" >&2; exit 1; }
    h=$(holder); if [ -n "$h" ] && [ "$h" != "$me" ]; then echo "game busy: held by $h until $(date -d @"$(sed -n 2p "$F")" +%H:%M)" >&2; exit 3; fi
    printf '%s\n%s\n' "$me" $((now + ${3:-30} * 60)) > "$F"; echo "held by $me for ${3:-30} min" ;;
  release)
    [ "$(holder)" = "$me" ] && rm -f "$F"; echo released ;;
  check)
    h=$(holder); if [ -n "$h" ] && [ "$h" != "$me" ]; then echo "game busy: held by $h until $(date -d @"$(sed -n 2p "$F")" +%H:%M) (lock.sh status)" >&2; exit 3; fi ;;
  status)
    h=$(holder); if [ -n "$h" ]; then echo "$h until $(date -d @"$(sed -n 2p "$F")" +%H:%M)"; else echo free; fi ;;
  *) sed -n 2,7p "$0"; exit 1 ;;
esac
