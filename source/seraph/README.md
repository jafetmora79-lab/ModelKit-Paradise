# Seraph (NF-06, catalogue 022) source

`master.glb.part00..` is the owner's textured Meshy model (set 2), split because it is over GitHub's 100 MB file limit.
Joined (`cat master.glb.part* > master.glb`) it is byte for byte the supplied file (118358268 bytes). It is the immutable master: nothing writes to it.

Rebuild: `blender -b --factory-startup -P tools/humanoid/prep.py -- seraph master.glb 500000`, then `HKEY=seraph sh tools/humanoid/build.sh`
and `HMASTER=master.glb python -I tools/humanoid/export_game.py seraph`.
