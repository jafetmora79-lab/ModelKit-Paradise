#!/bin/bash
# every fused kit, sequentially. bash tools/magnafit/fused/run_all.sh [kit:master:family:rules ...]
KITS="${@:-rex:rex:dino:dino_biped riftspine:riftspine:dino:dino_biped hellhorn:hellhorn:dino:dino_biped ironjaw:ironjaw:dino:dino_quad ironcrest:ironcrest:dino:dino_quad shatterback:shatterback:dino:dino_quad phantom:nf01_phantom:human:human ravager:nf02_ravager:human:human bastion:nf03_bastion:human:human velocity:nf04_velocity:human:human eclipse:nf05_eclipse:human:human}"
for e in $KITS; do IFS=: read K MS FAM RU <<< "$e"; W=build/fused/$K; mkdir -p $W
  FROM=1 TO=1 bash tools/magnafit/fused/run_fused.sh $K $MS $FAM $RU > $W/run.log 2>&1
  # stage 1 must exist before plan.py: re-run stages 2-4 with the planned arguments
  FROM=2 bash tools/magnafit/fused/run_fused.sh $K $MS $FAM $RU $(python -I tools/magnafit/fused/plan.py $W) >> $W/run.log 2>&1
  echo "DONE $K $(tail -1 $W/run.log | cut -c1-100)"
done
