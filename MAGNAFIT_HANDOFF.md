# MAGNAFIT handoff (branch exp/magnafit-v1; not merged to main)
State: phases 1-3 of the MagnaFit brief done for the lion pilot (head, front-left knee/leg, front-left paw). STOP for visual approval before phase 4 (Godot connection system) - report in `docs/magnafit/PHASE_REPORT.md`.
Run (Blender 5.2): `blender -b -P tools/magnafit/build_pilot.py -- tools/magnafit/recipes/lion_pilot.json <outdir>` then `blender -b <outdir>/pilot.blend -P tools/magnafit/sheets.py -- <recipe> <outdir>` and `blender -b -P tools/magnafit/sheets_orig.py -- <recipe> <outdir>`; tiles in `<outdir>/tiles` get composed into sheets (compose script lives in the session scratchpad, easy to rewrite: PIL grids of the tiles).
Rules learned: never weld exterior verts (kills custom normals); never set smooth shading; extract keeps face order; `load_master` wipes the Blender scene (render original in a separate run).
Key finding: lion master is already ~72 separate shells; cutting is rarely needed, grouping + capping is. Check this first for every new kit with `tools/magnafit/audit.py`.
Open defects: head crown cap visible from above (see report). Next: phase 4 = Godot magnet snapping using `docs/magnafit/kit_meta.json` (rest transform = node location; local_source/local_target in part space).
Credits: zero Meshy credits used.

## Phase 4 (done): Godot bench
`scenes/magnafit_test.tscn` runs the isolated bench. Maths in `scripts/magnafit/magnafit.gd`, data in `assets/kits/lion_magnafit/` (regenerate: build_pilot.py then export_kit.py). Tests: `godot --headless --path . -s res://tests/magnafit_test.gd` (43 checks, PASS) and `tests/magnafit_shots.gd` (windowed screenshots). Next: owner plays the bench by hand, then phase 5 (whole lion) - needs the head crown cap fixed and the right-side leg mirrored.

## Phase 5 (done, geometry only): full lion
`tools/magnafit/auto_recipe.py` then `build_pilot.py` (recipe `lion_full.json`) then `export_kit.py` (env `MF_GLB=lion_full.glb`) -> `assets/kits/lion_magnafit_full/`. Test: `tests/magnafit_full_test.gd -- kit=res://assets/kits/lion_magnafit_full/`. Gameplay systems untouched by design. Next: owner review of parts, head cap re-measure, map to production connector data if approved.

## Phase 5B (done): quality audit of the 38 parts
See `docs/magnafit/PHASE_5B_REPORT.md`. Run everything: `bash tools/magnafit/run_5b.sh <scratchdir>` (needs the scratch dir with cam.json from diag_views asm). 22 PASS / 15 REVIEW / 1 FAIL (head crown cap still visible, owner decision pending). Next: owner picks the head option, then map to production connectors.

## Phase 5C (done): selective cap correction
Rule D in `tools/magnafit/prune_caps.py`, rules in `docs/magnafit/MANUFACTURING_RULES.md`, report `PHASE_5C_REPORT.md`. 31 PASS / 7 REVIEW / 0 FAIL. Review build: `build/MagnaFit_Lion_Review.zip` (gitignored; recreate by copying scripts/magnafit, scenes/magnafit_test.tscn, assets/kits/lion_magnafit_full, lion_albedo.png, peg_1/tick_1 into a project with setting magnafit/kit_dir). Next: owner plays the build, then map to production connectors.
