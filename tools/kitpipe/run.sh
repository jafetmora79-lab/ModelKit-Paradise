#!/usr/bin/env bash
# One command from a Meshy GLB to a built kit.  Automatic processing time is measured here; manual correction time comes from the corrector (kit.config.json -> manual_correction).
#   tools/kitpipe/run.sh model.glb work/NAME [corrections.json] [forward]      (needs the bpy venv: PY=/path/to/python)
set -e
PY=${PY:-python3}; HERE=$(cd "$(dirname "$0")" && pwd); GLB=$1; W=$2; CORR=$3; FWD=${4:+--forward=$4}
t0=$(date +%s.%N); lap() { printf '  %-10s %5.1f s\n' "$1" "$(echo "$(date +%s.%N) - $t0" | bc)"; t0=$(date +%s.%N); }
mkdir -p "$W"; [ -f "$W/analysis.json" ] || { $PY -I "$HERE/kitpipe.py" analyze "$GLB" "$W" >/dev/null; lap analyze; }
$PY -I "$HERE/kitpipe.py" classify "$W" ${TEMPLATE:-quadruped} $FWD >/dev/null; lap classify
if [ -n "$CORR" ]; then $PY -I "$HERE/kitpipe.py" apply "$W" "$CORR" >/dev/null; lap apply; fi
$PY -I "$HERE/kitpipe.py" cut "$GLB" "$W" >/dev/null; $PY -I "$HERE/kitpipe.py" classify "$W" ${TEMPLATE:-quadruped} $FWD >/dev/null; lap cut+classify
$PY "$HERE/kit_preview.py" -- "$GLB" "$W" "$W/pv" >/dev/null 2>&1; lap preview
$PY "$HERE/kit_build.py" -- "$GLB" "$W" "$W/build" >/dev/null 2>&1; lap build
$PY "$HERE/kit_build_render.py" -- "$GLB" "$W" "$W/build" "$W/br" >/dev/null 2>&1; lap verify+render
