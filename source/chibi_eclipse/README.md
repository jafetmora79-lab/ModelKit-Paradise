# Chibi eclipse (CF) source

`master.glb` is the owner's textured Meshy chibi model, unmodified (immutable master).
Rebuild: `blender -b --factory-startup -P tools/humanoid/prep.py -- chibi_eclipse master.glb 160000`, copy `low.blend` to `body.blend`,
`HKEY=chibi_eclipse sh tools/humanoid/build.sh`, then `HSCALE=1.7 HMASTER=master.glb python -I tools/humanoid/export_game.py chibi_eclipse`.
Blueprint: `tools/humanoid/bp_chibi.py` (shared simple cuts) with the levels in `bp_chibi_eclipse.py`.
