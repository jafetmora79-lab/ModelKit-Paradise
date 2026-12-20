# Cut-only manufacturing pipeline (Eclipse reference, branch exp/magnafit-cuts)

Goal: turn one fused Meshy model into model-kit pieces without changing its exterior. Only new geometry: flat graphite caps on cut surfaces and, optionally, concealed cosmetic pegs/sockets.
Reference commit: 189b840 (33 pieces). All scripts live in `tools/magnafit/cuts/` and run headless: `blender -b ... -P script.py -- outdir`.

## Inputs (per model)
- `source/meshy/<model>.glb` (never modified) and a face label file (`labels.npy`: arm L/R, torso, head, leg L/R; humanoid labels come from the phase 8 segmentation, dinosaurs need their own labels: head, neck, torso, tail, 4 legs, jaw).
- A module table in `cut_eclipse.py` (`MODS`): label, limb axis, anatomical cut distances along the axis, names, parent chain. Right limbs reuse the left distances and mirrored axes.

## Steps
1. **Probe** (`probe.py`, `probe_all.py`): count section loops of candidate planes. Clean planes have one loop.
2. **Cut** (`cut_eclipse.py` + `cutlib.py`):
   - Weld a module, close its label boundary (`close_open`): spike triangles removed (tiny area recorded), loops closed with ear-clipping that never reuses an existing edge, projection chosen so the loop does not overlap itself.
   - `best_split` tries planes within +-0.04 of each planned cut and keeps the one with the fewest section loops and smallest section; every candidate must give two closed, manifold, single-component pieces.
   - Section caps use even-odd nesting (holes) with `tessellate_polygon`.
   - Longitudinal splits (thigh, shin, upper arm, forearm, chest, pelvis, head) are accepted only if clean, balanced (min side 30 percent) and at most 2 section loops.
   - Outputs: `eclipse_cuts.blend`, `report.json`, `connectors.json` (plane, normal, usable area, mount point, clearance for every cut).
3. **Validate** (`validate_cuts.py`): closed, manifold, one component, positive volume, no degenerate face, exterior deviation from master (BVH), exterior area ratio.
4. **Render** (`render_full.py`): normals transferred from the master onto exterior faces, caps flat graphite, assembled vs original diff, exploded, loose-piece sheets, GLB.
5. **Connectors** (`connectors_all.py`): for each plane, final pieces with caps on it are paired; mount = point of the shared mating surface with the greatest clearance to both caps; peg radius 0.45 x clearance (max 16 mm), length min(0.9 x clearance, 22 mm, 0.4 x solid depth); socket radius +14 percent, depth +3 mm. Rules: skip when clearance < 10 mm, solid depth < length + 10 mm, or too thin; connector must stay >= 5 mm from the exterior; connectors in one piece keep >= 3 mm apart (shrink 0.8/0.6 else skip); mirrored joints share one size; boolean exact union/difference with revert on any invalid result.
6. **Validate connectors + manual** (`validate_conn.py`): all pieces still closed/manifold/connected, exterior area unchanged, min distance connector-exterior, points inside unrelated pieces, spacing, install graph order, `assembly_manual.json` (per step: connectors with position, insertion direction, size; invisible snap markers where no connector exists), `validation_connectors.json`.
7. **Viewer**: `tools/magnafit/phase8/viewer` loads `eclipse_body.glb` + `pieces.json` (req = install prerequisites). Export with `godot --headless --export-pack`.

## Conventions
- Pieces: closed solids, exterior faces material 0 (kit texture), cut/connector faces material 2 (INT_graphite, flat, unpaintable: excluded from painting completion).
- Install graph: torso chest root, torso chain, head/arms from chest, legs from pelvis; split halves both require the parent, the second also requires the first.
- Joints that follow label boundaries (neck, shoulders, hips) are non-planar: no connector, invisible snap marker only.

## Adapting to a new model
1. Produce labels. 2. Write the `MODS` table (axes, distances, names, parents; dinosaurs: spine chain head-neck-torso-tail, four limbs). 3. Run steps 2-6, read `report.json` failures (a module that cannot close its label boundary is the usual blocker). 4. Review sheets, adjust distances, rerun (about 1 minute per model, no credits).
Known limits: lengthwise split planes are auto-picked and not hand-checked for fit; label-boundary caps are non-planar interior fills; shin/upper arm are thin so connectors are small or skipped.

## Running another humanoid (done for NF-01 Phantom)
```
MODEL=phantom blender -b -P tools/magnafit/cuts/cut_model.py -- build/cuts/phantom/full      # axes from PCA, cuts as fractions of module extent
MODEL=phantom bash tools/magnafit/cuts/batch_model.sh                                          # validate, render, connectors, validation, samples
MODEL=phantom bash tools/magnafit/cuts/package_viewer.sh                                       # build/cuts/PhantomCutReview (exe + pck)
```
`model.py` maps MODEL to the Meshy file, labels and albedo (eclipse, phantom, ravager, bastion, velocity). First attempt on Phantom gave 33 valid pieces with no tuning (about 2 minutes of cutting).
