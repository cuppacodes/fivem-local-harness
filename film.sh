#!/usr/bin/env bash
# film.sh <outdir> <steps> '<command with @T@>' [maxWidth=640] [cols=4]
#   A filmstrip of a pose or animation: for t = 0 .. 1 in <steps> steps it runs the command with @T@ replaced by t (a
#   scrub: `bash $HARN/ctl.sh animt @T@`, or the project's own, e.g. `bash $HARN/ctl.sh cmd 'phoneprop scrub unfold @T@'`;
#   $HARN is this folder; run film.sh from the server repo, where ctl.sh finds its token), waits a moment, takes a
#   screenshot, and ends with <outdir>/sheet.png: every frame in a grid with its t on it (sheet.py). Set the camera
#   first (`ctl.sh cam orbit 1.6 20 0.3 chest 50`) and play the clip (`ctl.sh anim ...`) before you start.
#   Needs the game lock (the commands it runs check it).
set -uo pipefail
here="$(cd "$(dirname "$0")" && pwd)"; export HARN="$here"
out="${1:?outdir}"; steps="${2:?steps}"; cmd="${3:?command with @T@}"; width="${4:-640}"; cols="${5:-4}"
mkdir -p "$out"; rm -f "$out"/f_*.png
for ((i = 0; i < steps; i++)); do
  t=$(awk -v i="$i" -v n="$steps" 'BEGIN { printf "%.3f", (n > 1 ? i / (n - 1) : 0) }')
  (eval "${cmd//@T@/$t}") > "$out/step_$i.log" 2>&1
  sleep 0.6
  powershell -NoProfile -File "$(cygpath -w "$here/game.ps1")" shot "$(cygpath -w "$out")/f_$(printf %02d "$i")_$t.png" "$width" > /dev/null
done
python -I "$(cygpath -m "$here")/sheet.py" "$out" "$cols"
