#!/usr/bin/env bash
# ctl.sh: drive the local player and the world while testing, over harness_ctl's localhost HTTP endpoint.
#   ctl.sh on | off             install (copy into $REPO/resources/[harness]/, kept out of git) and ensure / stop the resource
#   ctl.sh capture on | off     install / stop straye-capture (rivo-capture v1.0.0, downloaded and patched; see SKILL.md)
#   ctl.sh [id] <command...>    run a command in that player's game (default: the one player) and print the reply
#   ctl.sh [id] snap <out.jpg>   the game frame at 1080p from straye-capture, no NUI or HUD, saved to <out>
#   ctl.sh batch [id] [file]    run a list (file, or stdin) in order on the machine; one reply. Blank lines and # comments are skipped.
#   ctl.sh help                 list the commands: where, tp, tpg, time, weather, cam, veh, npc, anim, walk, lua ...
# Needs the game lock like game.ps1 input does (export HARNESS_OWNER=<you>). Env: SERVER_REPO (default: the git repo you
# run it from), PORT (30120). Never in server.cfg: a server restart turns it off, `cycle.sh` turns it back on.
set -euo pipefail
H="$(cd "$(dirname "$0")" && pwd)"
REPO="${SERVER_REPO:-$(git rev-parse --show-toplevel 2>/dev/null || true)}"
[ -d "$REPO/resources" ] || { echo "no resources/ in '$REPO': run inside your server data repo or set SERVER_REPO" >&2; exit 1; }
DST="$REPO/resources/[harness]/harness_ctl"
CAP="$REPO/resources/[harness]/straye-capture"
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

exclude_harness() {
  local EX
  EX="$(git -C "$REPO" rev-parse --git-path info/exclude 2>/dev/null || true)"
  if [ -n "$EX" ]; then
    case "$EX" in /*|?:*) ;; *) EX="$REPO/$EX" ;; esac
    mkdir -p "$(dirname "$EX")"; grep -qxF '/resources/\[harness\]/' "$EX" 2>/dev/null || echo '/resources/\[harness\]/' >> "$EX"
  fi
}

# patch_cap <file> <sed script> <text that must be there after>: every fix below is checked, so a new upstream fails loudly
patch_cap() {
  sed -i "$2" "$CAP/dist/$1"
  grep -qF -- "$3" "$CAP/dist/$1" || { echo "straye-capture: the $1 patch did not apply (upstream changed?)" >&2; exit 1; }
}

case "${1:-}" in
  on)
    mkdir -p "$DST" && cp "$H/resources/harness_ctl/"*.lua "$DST/"
    exclude_harness
    bash "$H/txa.sh" refresh_res >/dev/null && bash "$H/txa.sh" ensure_res harness_ctl ;;
  off) bash "$H/txa.sh" stop_res harness_ctl ;;
  capture)
    case "${2:-}" in
      on)
        # pinned: the patches below are written against this exact release (sha256 = GitHub's published digest)
        ver=v1.0.0 sum=a396eb10c3087970bdba5a74d9397655244a96aac19ca7ad586f52ddaa4467af
        cache="$HOME/.cache/straye-capture-$ver"; zip="$cache/straye-capture-$ver.zip"
        [ -f "$zip" ] || { mkdir -p "$cache" && gh release download "$ver" -R RivoLabs/rivo-capture -p "straye-capture-$ver.zip" -D "$cache"; }
        echo "$sum  $zip" | sha256sum -c --quiet - || { echo "straye-capture: checksum mismatch on $zip" >&2; exit 1; }
        rm -rf "$cache/x" "$CAP"
        powershell -NoProfile -Command "Expand-Archive -LiteralPath '$(cygpath -w "$zip")' -DestinationPath '$(cygpath -w "$cache/x")'"
        src="$cache/x/straye-capture"
        mkdir -p "$CAP/dist"
        cp "$src/fxmanifest.lua" "$src/LICENSE" "$CAP/"
        # its fxmanifest.lua loads these from dist/, but the release zip has them at the top level
        cp "$src/server.js" "$src/client.js" "$src/ui.html" "$src/ui.js" "$src/ui.js.LICENSE.txt" "$CAP/dist/"
        cp "$H/resources/straye-capture/config.js" "$CAP/"
        # its server script makes cache/cfx-capture at start, which FXServer's fs sandbox refuses (a resource may write
        # only inside its own folder) and the script then fails to load: point it at <resource>/out. `snap` itself
        # never uploads over HTTP (see server.lua), so upstream's upload path needs no fixing here.
        patch_cap server.js "s|cfx_capture_output_dir', 'cache/cfx-capture')|cfx_capture_output_dir', GetResourcePath(GetCurrentResourceName()) + '/out')|" \
          "GetResourcePath(GetCurrentResourceName()) + '/out')"
        exclude_harness
        bash "$H/txa.sh" refresh_res >/dev/null && bash "$H/txa.sh" ensure_res straye-capture ;;
      off) bash "$H/txa.sh" stop_res straye-capture ;;
      *) echo "usage: ctl.sh capture on|off" >&2; exit 2 ;;
    esac ;;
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
  ""|-h|--help) sed -n 2,11p "$0"; exit 2 ;;
  *)
    bash "$H/lock.sh" check "${HARNESS_OWNER:-}" || exit 3
    id=me
    if [[ "$1" =~ ^[0-9]+$ ]]; then id="$1"; shift; fi
    T="$(cat "$DST/.token" 2>/dev/null)" || { echo "no token: run 'ctl.sh on' first (and wait a second for the resource to start)" >&2; exit 1; }
    secs=25
    run() {
      local deadline=$(( $(date +%s) + secs )) ans
      ans="$(curl -s -m "$secs" -G "$BASE/do" --data-urlencode "token=$T" --data-urlencode "id=$id" --data-urlencode "cmd=$*" || true)"
      wait_job "$ans" "$T" "$deadline" "$secs"
    }
    if [ "${1:-}" = snap ]; then
      case "${2:-}" in *.jpg|*.jpeg) ;; *) echo "usage: ctl.sh [id] snap <out.jpg>" >&2; exit 2 ;; esac
      r="$(run snap "harness_snap_$$.jpg")"
      # the reply is the path of the saved base64 (D:/...), or an error to pass on
      case "$r" in [A-Za-z]:*) ;; *) echo "$r"; exit 1 ;; esac
      b64="$(cygpath -u "$r")"
      base64 -d < "$b64" > "$2" && rm -f "$b64" && echo "$2"
    else
      run "$@"
    fi
    ;;
esac
