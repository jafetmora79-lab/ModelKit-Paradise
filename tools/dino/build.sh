#!/bin/sh
# cut -> assembly order -> export, for the given kits:  sh tools/dino/build.sh rex hellhorn
B="${BLENDER:-/c/Program Files/Blender Foundation/Blender 5.2/blender.exe}"
for k in "$@"; do
  echo "== $k"
  "$B" -b --factory-startup -P tools/dino/cut.py -- $k 2>&1 | grep -E "^parts|^bad|no peg|Error|Traceback" | cut -c1-300
  "$B" -b source/dino/$k/parts.blend -P tools/dino/order.py -- source/dino/$k/report.json 2>&1 | grep -E "^ORDER|Error|Traceback" | cut -c1-200
  python -I tools/dino/export_game.py $k 2>&1 | tail -1
done
