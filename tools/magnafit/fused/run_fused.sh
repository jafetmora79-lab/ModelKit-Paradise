#!/bin/bash
# one fused kit: labels -> split -> recipe -> build (flat recessed caps) -> prune -> export.  bash run_fused.sh <kit> <master> <family human|dino> <rules json name> [extra export args]
# usage from repo root. Outputs build/fused/<kit>/ (gitignored). Stages are cheap and deterministic; set FROM=<n> to restart at a stage (1 labels, 2 split, 3 recipe+build, 4 prune+export)
K=$1; MS=$2; FAM=$3; RULES=$4; shift 4; FROM=${FROM:-1}; TO=${TO:-9}
BL="/c/Program Files/Blender Foundation/Blender 5.2/blender.exe"; W=$(pwd -W)/build/fused/$K; mkdir -p $W
[ $FROM -le 1 ] && [ $TO -ge 1 ] && { "$BL" -b -P tools/magnafit/fused/stage1_labels.py -- $K $MS $W > $W/s1.log 2>&1; grep -E "unlabelled|MASTER|Traceback" $W/s1.log; }
[ $FROM -le 2 ] && [ $TO -ge 2 ] && { python tools/magnafit/fused/stage2_split.py $K $W $FAM > $W/s2.log 2>&1; grep -E "COMPONENTS|Traceback|Error" $W/s2.log | cut -c1-120; }
[ $FROM -le 3 ] && [ $TO -ge 3 ] && { python -I tools/magnafit/fused/stage3_recipe.py $K $MS $W $W/recipe.json && "$BL" -b -P tools/magnafit/build_pilot.py -- $W/recipe.json $W > $W/build.log 2>&1; grep -E "^DONE|Traceback" $W/build.log; }
[ $FROM -le 4 ] && [ $TO -ge 4 ] && { "$BL" $W/pilot.blend -b -P tools/magnafit/prune_caps.py -- $W/recipe.json $W dilate=1 min_visible_dirs=3 save=$W/pilot.blend > $W/prune.log 2>&1;
  "$BL" $W/pilot.blend -b -P tools/magnafit/export_production.py -- $K $W/recipe.json $(pwd -W)/tools/magnafit/rules/$RULES.json $W/prod "$@" > $W/export.log 2>&1; grep -E "Traceback|EXPORT_PROD|DEBRIS_EX|FRAGMENT|MERGED" $W/export.log | cut -c1-200; }
