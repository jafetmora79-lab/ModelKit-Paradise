# Chibi phantom (CF) source

`master.glb` is the owner's textured Meshy chibi model, unmodified (immutable master).
Rebuild: `blender -b --factory-startup -P tools/humanoid/prep.py -- chibi_phantom master.glb 160000`, copy `low.blend` to `body.blend`,
`HKEY=chibi_phantom sh tools/humanoid/build.sh`, then `HSCALE=1.7 HMASTER=master.glb python -I tools/humanoid/export_game.py chibi_phantom`.
Blueprint: `tools/humanoid/bp_chibi.py` (shared simple cuts) with the levels in `bp_chibi_phantom.py`.
