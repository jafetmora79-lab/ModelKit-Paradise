# Ronin (NF-07, catalogue 023) source

`master.glb.part00..` is the owner's textured Meshy model (set 1), split because it is over GitHub's 100 MB file limit.
Joined (`cat master.glb.part* > master.glb`) it is byte for byte the supplied file (142797880 bytes). It is the immutable master: nothing writes to it.
The corrected Daisho (katana, wakizashi and both scabbards) is the owner's own repaired GLB, stored at `assets/kits/ronin_src/ronin_daisho.glb`.

Rebuild: `blender -b --factory-startup -P tools/humanoid/prep.py -- ronin master.glb 450000`, then `tools/humanoid/ronin_fix.py` (removes the fused sword hardware and rebuilds the left hand) and `tools/humanoid/ronin_body.py` (drops the hilts, writes body.blend),
then `HKEY=ronin sh tools/humanoid/build.sh` and `HMASTER=master.glb python -I tools/humanoid/export_game.py ronin`.
