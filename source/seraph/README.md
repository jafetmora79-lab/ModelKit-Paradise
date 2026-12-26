# Seraph (NF-06, catalogue 022) source

`master.glb.part00..` is the owner's textured Meshy model (set 2), split because it is over GitHub's 100 MB file limit.
Joined (`cat master.glb.part* > master.glb`) it is byte for byte the supplied file (118358268 bytes). It is the immutable master: nothing writes to it.

Rebuild: `blender -b --factory-startup -P tools/humanoid/prep.py -- seraph master.glb 500000`, then `HNOPEG=1 HKEY=seraph blender -b --factory-startup -P tools/humanoid/cut.py`,
`blender -b source/seraph/parts.blend -P tools/dino/order.py -- source/seraph/report.json`,
`HMASTER=master.glb python -I tools/humanoid/export_game.py seraph`
and last `blender -b -P tools/magnafit/peg_joints.py -- seraph <repo> <outdir>` for the pins and holes.
