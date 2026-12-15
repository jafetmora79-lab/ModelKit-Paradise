# kitpipe - one Meshy GLB -> proposed model kit (semi-automatic)

Workflow: `analyze` (once per GLB, ~2 s) -> `classify <template>` (instant, re-runnable) -> `kit_preview.py` (~16 s) -> correct in `kit.config.json` -> re-run classify + preview.
```
P=python   # a Python with bpy, numpy, scipy, pillow
$P tools/kitpipe/kitpipe.py analyze  source/meshy/lion.glb work/lion
$P tools/kitpipe/kitpipe.py classify work/lion quadruped [--forward -x]   # forward = direction the creature faces; auto-guess must be confirmed
$P tools/kitpipe/kit_preview.py -- source/meshy/lion.glb work/lion work/lion/pv
```
Source GLB is only read. `work/<kit>/kit.config.json` is the saved state (copy: `configs/lion/kit.config.json`).

## What each stage does
1. **analyze** - weld, find geometry islands, contact points between islands (1.5% of model size), and for fused islands (>900 faces) a cross-section profile along the long axis.
2. **classify** - template rules (`templates/*.json`, body-normalised coordinates, first match wins) assign each island to a module. Armor follows the limb it touches most; small islands follow their strongest neighbour; fused islands are cut at **necks** (cross-section minima; L/R partners get mirrored cuts); smallest details merge into touching same-module parts until the count is inside the template target. Then parts are named, a parent tree is built per module, and every connection gets a connector computed from the real contact patch (PCA of contact points -> centre + insertion axis; ring-shaped patch for neck cuts; axle if a round disc sits at the joint; radius from patch size and part thickness).
3. **kit_preview.py** - original-texture render with part boundaries and numbers, exploded textured view with assembly arrows and red low-confidence rings, male/female close-ups, and a wall-clearance check written back to the config. Prints timings.

## Config overrides (kept across re-runs)
`assign {island: module}`, `merge {island: island}`, `cuts {island: [bins]}` (replace auto necks), `no_cut [island]`, `resolved [island]` (silence fused flag), `forward`, `target_parts`, `approved_connectors`.

## Not built yet
Geometry output (Boolean cuts, real peg/hole meshes, sprue layout, game export), original-vs-assembled regression render, other templates (only `quadruped.json` exists), Region Painter changes (connected-island pick, joint axis placement).

## Complete chain (V3)
`run.sh model.glb work/NAME [corrections.json] [-x]` runs analyze, classify, apply, cut, preview, build, verify. Outputs: `work/NAME/build/{parts,connectors.glb,game/}` and verification images `br_*.png`.
`kit_export_game.py work/NAME/build/game <godot project>` installs the kit into the Godot project (GLBs, albedo PNG, `scripts/<kit>_kitdata.gd` with modules, part numbers, runners, steps, markers).
`kit_build.py` = connector refine/validation (assembly-order aware), connector solids, caps, sprue layout, game export. `kit_build_render.py` = reassembly check, assembled-vs-original diff, close-ups.
