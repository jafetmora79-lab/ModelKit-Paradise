#!/bin/sh
# usage: tools/paint/rollout.sh <kit> [godot-binary]   (needs a GPU; run from the project root)
set -e
K="$1"; G="${2:-godot}"; W="${TMPDIR:-/tmp}/paint_$K"; mkdir -p "$W"
python -I tools/paint/palette.py "assets/kits/$K/${K}_albedo.png" "$W/factory" auto
"$G" --path . --resolution 960x720 -s tools/paint/bake_visibility.gd -- "$K" "$W" exposed
"$G" --headless --path . -s tools/paint/make_paint_data.gd -- "$K" "$W"
"$G" --headless --path . -s tests/paint_data_test.gd -- "$K"
