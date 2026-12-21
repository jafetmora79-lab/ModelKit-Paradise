#!/bin/sh
# Azure Emperor, from the untouched textured master to the installed kit.
#   sh tools/dragon/build.sh        (source/dragon/textured.glb must be present; see source/dragon/README.md)
set -e
B="${BLENDER:-/c/Program Files/Blender Foundation/Blender 5.2/blender.exe}"
[ -f source/dragon/low.blend ] || "$B" -b --factory-startup -P tools/dragon/prep.py | grep -E "^INFO"
"$B" -b --factory-startup -P tools/dragon/cut.py > source/dragon/cut.log 2>&1
grep -E "^no peg|^parts|Error|Traceback" source/dragon/cut.log | cut -c1-300
"$B" -b source/dragon/parts.blend -P tools/dino/order.py -- source/dragon/report.json | grep -E "^ORDER|Error|Traceback" | cut -c1-600
python -I tools/dragon/export_game.py | tail -8
