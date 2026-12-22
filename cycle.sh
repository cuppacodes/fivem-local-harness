#!/usr/bin/env bash
# cycle.sh <resource...>: quit the game, restart these resources with nobody on, start FiveM (Enhanced), join the
# local server and press Play on the character screen. Prints each step; exits non-zero where it got stuck.
# Restarting a resource with a player on has crashed the game (streamed assets): this never does.
# Env: FX_LOG (server log),
#      PLAY_XY ("0.102 0.858": the character screen's Play), SPAWN_XY ("0.115 0.889": the spawn selector's Spawn here),
#      JOIN_S (300), SETTLE_S (25: seconds in game before calling it a success). Exit 2 = the client crashed after spawning.
#      SERVER_RESTART=1: restart the whole server (txAdmin) instead of the named resources; maps need it.
#      HARNESS_OWNER (required): your lock name; the lock (lock.sh) is taken for LOCK_MIN (30) minutes, release it after.
#      SPAWN_AT_XY: a spawn selector option to pick instead of "Last location" (e.g. "0.089 0.703" Legion Square).
#      QUIET (1): no ambient traffic or peds (quiet.sh on) before joining; QUIET=0 keeps them, for tests that are about
#      traffic, ambient peds or density. Vehicles and NPCs a script spawns are never affected.
#      It also starts harness_ctl (ctl.sh) so the test can move the player, set the time and weather, place a camera.
set -uo pipefail
case "${1:-}" in -h|--help) sed -n 2,13p "$0"; exit 0 ;; esac
H="$(cd "$(dirname "$0")" && pwd -W)"   # Windows form: also right under MSYS_NO_PATHCONV=1 (needed to type /commands)
G="powershell -NoProfile -ExecutionPolicy Bypass -File $H/game.ps1"
REPO="${SERVER_REPO:-$(git rev-parse --show-toplevel 2>/dev/null || true)}"   # your server data repo: run from inside it, or set SERVER_REPO
L="${FX_LOG:-$REPO/../default/logs/fxserver.log}"   # txData/<profile>/logs: set FX_LOG if your profile is not "default"
[ -f "$L" ] || { echo "no server log at $L: set FX_LOG to your fxserver.log (or SERVER_REPO)" >&2; exit 1; }
players() { curl -s --max-time 3 http://127.0.0.1:30120/players.json; }
wait_for() { local what="$1" secs="$2"; shift 2; for _ in $(seq 1 $((secs / 2))); do "$@" && return 0; sleep 2; done; echo "stuck: $what" >&2; return 1; }
# one game, several agents: take (or extend) the harness lock first; exit 3 = someone else is driving the game
export HARNESS_OWNER="${HARNESS_OWNER:?set HARNESS_OWNER to a name for your session (lock.sh)}"
bash "$H/lock.sh" acquire "$HARNESS_OWNER" "${LOCK_MIN:-30}" || exit 3

# the game itself goes (a resource restart with a player on has crashed it); the launcher stays: after a game crash it
# shows "Connection failed ... Close" and joining again from it is quicker than a new FiveM
running_exe() { tasklist | grep -ci "^$1" >/dev/null; }   # no grep -q: with pipefail its early exit SIGPIPEs tasklist into a false 'not running'
if running_exe GTA5_Enhanced; then $G quit; fi
wait_for 'players to leave' 60 bash -c '[ "$(curl -s --max-time 3 http://127.0.0.1:30120/players.json)" = "[]" ]' || exit 1
if [ "${SERVER_RESTART:-0}" = 1 ]; then
  # the whole server: maps (data_file ITYP / interior proxy order) only load properly from a server start
  m0=$(wc -l < "$L"); bash "$H/txa.sh" server_restart
  # booted = the first "Server list query" heartbeat (every 30 s once up) after the boot's first "Starting resource"
  booted() { tail -n +"$((m0 + 1))" "$L" | awk '/Starting resource/{s=1} s && /Server list query/{f=1} END{exit !f}'; }
  wait_for 'server restart' "${BOOT_S:-900}" booted || exit 1
else
  # refresh first: without it a restart keeps the old fxmanifest file list. ensure restarts, or starts a stopped resource
  [ $# -eq 0 ] || bash "$H/txa.sh" refresh_res >/dev/null || exit 1
  for r in "$@"; do bash "$H/txa.sh" ensure_res "$r" || exit 1; done
fi
if [ "${QUIET:-1}" = 1 ]; then
  SERVER_REPO="$REPO" bash "$H/quiet.sh" on >/dev/null || exit 1; echo "quiet: ambient traffic and peds off (QUIET=0 keeps them)"
else
  SERVER_REPO="$REPO" bash "$H/quiet.sh" off >/dev/null 2>&1 || true; echo "quiet: off, ambient traffic and peds as normal"
fi
SERVER_REPO="$REPO" bash "$H/ctl.sh" on >/dev/null && echo "ctl: harness_ctl up (ctl.sh help)" || echo "ctl: harness_ctl did not start (ctl.sh on)"
sleep 3
n0=$(wc -l < "$L")
running_exe FiveM.exe || $G launch
wait_for 'the FiveM launcher' 90 bash -c "$G running | grep -q up" || exit 1
# join ONLY through the LAN entry, found by its words (Windows OCR), never a fixed spot: the server list around it
# holds other servers' Connect buttons and its layout changes between FiveM builds
# Matches "on LAN" only (no other entry has it): at a small window size the OCR dropped the word localhost
# the "Connection failed ... Close" popup (after a crash or a forced quit) dims the page, so the LAN entry can't be read until
# it is closed; the OCR can miss the word Close, then click its fixed spot: the popup is centred in the window
browser() {
  local t; t="$($G ltext 2>/dev/null)"
  if grep -qi 'Connection failed\|has crashed' <<<"$t"; then $G lclicktext Close >/dev/null 2>&1 || $G lclick 0.5 0.563 >/dev/null; return 1; fi
  grep -qi 'Connect to.*on LAN' <<<"$t"
}
wait_for 'the server browser' 60 browser || exit 1
$G lclicktext 'on LAN' || exit 1
wait_for 'joining' "${JOIN_S:-300}" bash -c '[ "$(curl -s --max-time 3 http://127.0.0.1:30120/players.json)" != "[]" ]' || exit 1
echo "joined: $(players)"
# character screen (white PLAY pill), then the spawn selector (white SPAWN HERE pill, "Last location" picked): click a
# pill only when its pixel is white, because the character screen's Delete sits just under Play
white() { set -- $($G pixel "$@" 2>/dev/null); [ "${1:-0}" -gt 220 ] && [ "${2:-0}" -gt 220 ] && [ "${3:-0}" -gt 220 ]; }
for _ in $(seq 1 60); do
  tail -n +"$((n0 + 1))" "$L" | grep -q 'Player loaded:' && break
  sleep 4
  if white ${SPAWN_PX:-0.115 0.889}; then
    # SPAWN_AT_XY: pick another spawn option first (Legion Square 0.089 0.703, LSIA 0.07 0.755, Paleto 0.09 0.808)
    [ -n "${SPAWN_AT_XY:-}" ] && $G click $SPAWN_AT_XY >/dev/null 2>&1 && sleep 2
    $G click ${SPAWN_XY:-0.115 0.889} >/dev/null 2>&1
  elif white ${PLAY_PX:-0.075 0.858}; then $G click ${PLAY_XY:-0.102 0.858} >/dev/null 2>&1; fi
done
tail -n +"$((n0 + 1))" "$L" | grep 'Player loaded:' | tail -1 || { echo 'stuck: character screen' >&2; exit 1; }
# a client crash right after spawning shows up as the player leaving
sleep "${SETTLE_S:-25}"
if tail -n +"$((n0 + 1))" "$L" | grep -q 'reason: Client crashed'; then echo 'CRASHED after spawn (newest dump: %APPDATA%\FiveM for GTAV Enhanced\gta5enhanced\crashes)' >&2; exit 2; fi
echo "in game: $(players)"
