#!/bin/bash
# Re-install an already exported kit (build/magnafit_rollout/<kit>/prod) and refresh every derived file: articulation, bag film, audit.
#   bash tools/magnafit/rollout/apply_kit.sh <godot_console_exe> <iso_appdata_dir> <kit>...      (run from the repo root; the first --legacy install already saved the old version)
G="$1"; ISO="$2"; shift 2; mkdir -p "$ISO"; REALAPPDATA="$APPDATA"   # python needs the real APPDATA (user site-packages: scipy); only Godot gets the isolated one
GD() { APPDATA="$(cygpath -w "$ISO")" "$G" "$@"; }
BL="/c/Program Files/Blender Foundation/Blender 5.2/blender.exe"
for k in "$@"; do python tools/magnafit/install_production.py $k build/magnafit_rollout/$k/prod || exit 1; done
GD --headless --path . --import > /dev/null 2>&1
mkdir -p work/artic
GD --headless --path . -s res://tools/articulation/dump_parts.gd -- "$@" > work/artic/dump.log 2>&1
python tools/magnafit/rollout/regen_articulation.py work/artic/dump.json "$@" || exit 1
GD --headless --path . -s res://tools/bake_bags.gd -- "$@" > work/artic/bake.log 2>&1
mkdir -p docs/magnafit/contact_audit
for k in "$@"; do "$BL" -b -P tools/magnafit/rollout/contact_audit.py -- $k docs/magnafit/contact_audit/$k.json 2>&1 | grep -E "^AUDIT|Traceback|Error"; done
