#!/bin/sh
# Humanoid kit from prepared low-poly body to installed kit.   HKEY=ronin sh tools/humanoid/build.sh
set -e
B="${BLENDER:-/c/Program Files/Blender Foundation/Blender 5.2/blender.exe}"
"$B" -b --factory-startup -P tools/humanoid/cut.py > source/$HKEY/cut.log 2>&1
grep -E "^no peg|^parts|Error|Traceback" source/$HKEY/cut.log | cut -c1-300
[ "$HKEY" = ronin ] && "$B" -b --factory-startup -P tools/humanoid/daisho.py 2>&1 | grep -E "^DAISHO|Error|Traceback" | cut -c1-400
HKEY=$HKEY "$B" -b --factory-startup -P tools/humanoid/fixparts.py 2>&1 | grep -E "^FIX|Error|Traceback" | cut -c1-300
"$B" -b source/$HKEY/parts.blend -P tools/dino/order.py -- source/$HKEY/report.json | grep -E "^ORDER|Error|Traceback" | cut -c1-600
