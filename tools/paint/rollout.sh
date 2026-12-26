#!/bin/sh
# Regenerate the painting data of one or more kits (needs a GPU window for the bake). Run from the project root:
#   GODOT=/path/to/godot tools/paint/rollout.sh wolf scorpion        # regenerate the given kits
#   GODOT=/path/to/godot tools/paint/rollout.sh --stale              # regenerate every kit whose data is missing or outdated
# For each kit: factory palette -> exposed-surface bake -> assets/paint/<kit>/ -> data test.
G="${GODOT:-godot}"
WORK="${PAINT_WORK:-${TMPDIR:-/tmp}/mkp_paint}"
if [ "$1" = "--stale" ]; then
  KITS=$("$G" --headless --audio-driver Dummy --path . -s tools/paint/stale_kits.gd 2>/dev/null | sed -n 's/^STALE //p')
  echo "stale kits: $KITS"
else
  KITS="$*"
fi
FAILED=""
for K in $KITS; do
  W="$WORK/$K"; mkdir -p "$W"
  echo "== $K"
  if [ -f "assets/paint/$K/factory.bin" ]; then
    # keep the factory colours of existing data (players may have painted against them); only the visibility is re-baked
    cp "assets/paint/$K/factory.bin" "$W/factory.bin"
    python -I -c "import json,sys;d=json.load(open(sys.argv[1]));json.dump({'names':d['names'],'colors':d['colors']},open(sys.argv[2],'w'))" "assets/paint/$K/paint.json" "$W/factory.json" || { FAILED="$FAILED $K"; continue; }
  else
    python -I tools/paint/palette.py "assets/kits/$K/${K}_albedo.png" "$W/factory" auto >/dev/null || { FAILED="$FAILED $K"; continue; }
  fi
  "$G" --audio-driver Dummy --path . --resolution 960x720 -s tools/paint/bake_visibility.gd -- "$K" "$W" exposed >"$W/bake.log" 2>&1 || { FAILED="$FAILED $K"; continue; }
  "$G" --headless --audio-driver Dummy --path . -s tools/paint/make_paint_data.gd -- "$K" "$W" >"$W/make.log" 2>&1 || { FAILED="$FAILED $K"; continue; }
  "$G" --headless --audio-driver Dummy --path . -s tests/paint_data_test.gd -- "$K" 2>&1 | grep -E "^FAILS 0" >/dev/null || FAILED="$FAILED $K"
done
[ -z "$FAILED" ] && echo "all done" || { echo "FAILED:$FAILED"; exit 1; }
