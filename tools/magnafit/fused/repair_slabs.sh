#!/bin/bash
# repair iteration (max two per kit): move the body slab cuts and keep the variant with the lowest rim roughness (strictly lower than the current one, else the current stays)
# bash repair_slabs.sh <kit> <master> <family> <rules> "<SLAB_D trial A>" "<SLAB_D trial B>"
K=$1; MS=$2; FAM=$3; RU=$4; A=$5; B=$6; W=build/fused/$K
mx() { python -I -c "import json;q=json.load(open('$W/qc.json'))['components'];print(max([x for r in q.values() for s,x in r.get('rim_rough',[]) if s>=0.02] or [0]))"; }
best=$(mx); bestdir=current; mkdir -p $W/var; rm -rf $W/var/current; mkdir -p $W/var/current; cp -r $W/prod $W/qc.json $W/comp.npy $W/stage2.json $W/recipe.json $W/pilot.blend $W/var/current/ 2>/dev/null
for T in "$A" "$B"; do
  SLAB_D=$T SLAB_H=$T FROM=2 bash tools/magnafit/fused/run_fused.sh $K $MS $FAM $RU $(python -I tools/magnafit/fused/plan.py $W) > $W/repair.log 2>&1
  r=$(mx); echo "$K trial $T rough $r (best $best)"; d=$W/var/t_$T; rm -rf $d; mkdir -p $d; cp -r $W/prod $W/qc.json $W/comp.npy $W/stage2.json $W/recipe.json $W/pilot.blend $d/
  if python -I -c "import sys;sys.exit(0 if $r < $best - 0.02 else 1)"; then best=$r; bestdir=t_$T; fi
done
rm -rf $W/prod; cp -r $W/var/$bestdir/prod $W/prod; cp $W/var/$bestdir/qc.json $W/var/$bestdir/comp.npy $W/var/$bestdir/stage2.json $W/var/$bestdir/recipe.json $W/var/$bestdir/pilot.blend $W/
echo "$K REPAIR chosen=$bestdir rough=$best"
