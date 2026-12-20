#!/bin/bash
# full 5B pipeline. usage: run_5b.sh <scratch_out_dir>
S=$1; B="/c/Program Files/Blender Foundation/Blender 5.2/blender.exe"; R=tools/magnafit/recipes/lion_full.json; T=tools/magnafit
unset TEX RES INT_SCALE
"$B" -b -P $T/build_pilot.py -- $R $S > $S/b.log 2>&1
MF_GLB=lion_full.glb "$B" -b $S/pilot.blend -P $T/export_kit.py -- $S assets/kits/lion_magnafit_full > $S/e.log 2>&1
"$B" -b $S/pilot.blend -P $T/audit_parts.py -- $R $S > $S/a.log 2>&1
"$B" -b $S/pilot.blend -P $T/diag_views.py -- asm $R $S > $S/d1.log 2>&1
"$B" -b -P $T/diag_views.py -- master lion $S > $S/d2.log 2>&1
"$B" -b $S/pilot.blend -P $T/diag_views.py -- attrib $R $S > $S/d3.log 2>&1
export TEX=1 RES=340
"$B" -b $S/pilot.blend -P $T/diag_views.py -- asm $R $S > $S/d4.log 2>&1
"$B" -b -P $T/diag_views.py -- master lion $S > $S/d5.log 2>&1
echo PIPE_DONE > $S/pipe.done
