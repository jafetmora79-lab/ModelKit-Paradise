# Reaper (NF-08, catalogue 026) source

`master.glb.part00..` is the owner's textured Meshy model (supplied as Dragon.part001-006), split because it is over GitHub's 100 MB file limit.
Joined (`cat master.glb.part* > master.glb`) it is byte for byte the supplied file (139052744 bytes). It is the immutable master: nothing writes to it.

Rebuild: `blender -b --factory-startup -P tools/humanoid/prep.py -- reaper source/reaper/master.glb 500000`, then `HKEY=reaper sh tools/humanoid/build.sh`
and `HMASTER=source/reaper/master.glb python -I tools/humanoid/export_game.py reaper`.
