#!/bin/bash
B="/c/Program Files/Blender Foundation/Blender 5.2/blender.exe"; out=$1; mkdir -p $out
for m in rhino wolf scorpion cheetah hyena panther bull lobster ironjaw rex ironcrest riftspine shatterback hellhorn nf01_phantom nf02_ravager nf03_bastion nf04_velocity nf05_eclipse; do
  [ -f $out/$m.json ] || timeout 600 "$B" -b -P tools/magnafit/rollout/survey_master.py -- source/meshy/$m.glb $out/$m.json > $out/$m.log 2>&1
done; echo DONE > $out/done
