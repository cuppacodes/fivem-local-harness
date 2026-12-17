#!/usr/bin/env bash
# ctl.sh: drive the local player and the world while testing, over harness_ctl's localhost HTTP endpoint.
#   ctl.sh on | off             install (copy into $REPO/resources/[harness]/, kept out of git) and ensure / stop the resource
#   ctl.sh [id] <command...>    run a command in that player's game (default: the one player) and print the reply
#   ctl.sh batch [id] [file]    run a list (file, or stdin) in order on the machine; one reply. Blank lines and # comments are skipped.
#   ctl.sh help                 list the commands: where, tp, tpg, time, weather, cam, veh, npc, anim, walk, lua ...
# Needs the game lock like game.ps1 input does (export HARNESS_OWNER=<you>). Env: SERVER_REPO (default: the git repo you
# run it from), PORT (30120). Never in server.cfg: a server restart turns it off, `cycle.sh` turns it back on.
set -euo pipefail
H="$(cd "$(dirname "$0")" && pwd)"
REPO="${SERVER_REPO:-$(git rev-parse --show-toplevel 2>/dev/null || true)}"
[ -d "$REPO/resources" ] || { echo "no resources/ in '$REPO': run inside your server data repo or set SERVER_REPO" >&2; exit 1; }
DST="$REPO/resources/[harness]/harness_ctl"
BASE="http://127.0.0.1:${PORT:-30120}/harness_ctl"

wait_job() {
  local ans="$1" tok="$2" deadline="$3" secs="$4" jid
  if ! [[ "$ans" =~ ^job:[0-9]+$ ]]; then
    printf '%s\n' "$ans"
    exit 1
  fi
  jid="${ans#job:}"
  while :; do
    ans="$(curl -s -m "$secs" "$BASE/result?token=$tok&job=$jid" || true)"
    if [ "$ans" != "pending" ]; then printf '%s\n' "$ans"; return 0; fi
    if [ "$(date +%s)" -ge "$deadline" ]; then
      echo "timeout: no reply after $secs s"
      exit 1
    fi
    sleep 0.3
  done
}

case "${1:-}" in
  on)
    mkdir -p "$DST" && cp "$H/resources/harness_ctl/"*.lua "$DST/"
    EX="$(git -C "$REPO" rev-parse --git-path info/exclude 2>/dev/null || true)"
    if [ -n "$EX" ]; then
      case "$EX" in /*|?:*) ;; *) EX="$REPO/$EX" ;; esac
      mkdir -p "$(dirname "$EX")"; grep -qxF '/resources/\[harness\]/' "$EX" 2>/dev/null || echo '/resources/\[harness\]/' >> "$EX"
    fi
    bash "$H/txa.sh" refresh_res >/dev/null && bash "$H/txa.sh" ensure_res harness_ctl ;;
  off) bash "$H/txa.sh" stop_res harness_ctl ;;
  batch)
    bash "$H/lock.sh" check "${HARNESS_OWNER:-}" || exit 3
    shift
    id=me
    if [[ "${1:-}" =~ ^[0-9]+$ ]]; then id="$1"; shift; fi
    if [ -n "${1:-}" ]; then script=$(cat -- "$1"); else script=$(cat); fi
    T="$(cat "$DST/.token" 2>/dev/null)" || { echo "no token: run 'ctl.sh on' first (and wait a second for the resource to start)" >&2; exit 1; }
    n=$(printf '%s\n' "$script" | awk 'NF && $1 !~ /^#/ {c++} END {print c+0}')
    secs=$(( n * 15 + 10 )); [ "$secs" -lt 25 ] && secs=25
    deadline=$(( $(date +%s) + secs ))
    ans="$(curl -s -m "$secs" -X POST "$BASE/batch?token=$T&id=$id" --data-binary "$script" || true)"
    wait_job "$ans" "$T" "$deadline" "$secs"
    ;;
  ""|-h|--help) sed -n 2,8p "$0"; exit 2 ;;
  *)
    bash "$H/lock.sh" check "${HARNESS_OWNER:-}" || exit 3
    id=me
    if [[ "$1" =~ ^[0-9]+$ ]]; then id="$1"; shift; fi
    T="$(cat "$DST/.token" 2>/dev/null)" || { echo "no token: run 'ctl.sh on' first (and wait a second for the resource to start)" >&2; exit 1; }
    deadline=$(( $(date +%s) + 25 ))
    ans="$(curl -s -m 25 -G "$BASE/do" --data-urlencode "token=$T" --data-urlencode "id=$id" --data-urlencode "cmd=$*" || true)"
    wait_job "$ans" "$T" "$deadline" 25
    ;;
esac
