# MagnaFit V1 - lion pilot, phases 1-3 (branch exp/magnafit-v1)

Master: `source/meshy/lion.glb` (23118 faces, 73 welded shells). Zero Meshy credits. Nothing integrated into the game.

## Phase 1 finding that changed the plan
The lion master is NOT a fused lump. 72 of 73 shells are already separate pieces (armour plates, joints, claws, mane blades). Only shell 0 (head with the fused mane, 4912 faces) is fused. So the pilot needs almost no cutting: it is grouping, capping a few open mouths, and connection metadata. Exterior geometry, UVs and normals are the original ones, untouched (see numbers below). Sheets: `00_plan_overview.jpg`, `00_plan_zoom.jpg` (shell ids in white).

## The 12 pilot components (recipe: `tools/magnafit/recipes/lion_pilot.json`)
| component | shells | cat | note |
|---|---|---|---|
| head_core | 0,41,42,50,51,37,38,72 | D | head + fused mane kept whole; brows/teeth/fangs grouped. Not split on purpose. |
| crest | 21,20 | B | crest plate + horn |
| mane_plate | 14,69,70 | B | plate + 2 small spikes (they touch this, not the crest) |
| jaw_blade_L / _R | 8 / 9 | A | open back capped |
| shoulder_mount_L | 33,46 | B | planar open back capped |
| shoulder_plate_L | 23 | A | clean |
| knee_joint_L | 7,62,64 | B | ball joint + its two housing blocks, clean |
| shin_armor_L | 17 | A | two open mouths capped |
| ankle_roller_L | 12 | A | clean |
| foot_base_L | 55 | A | clean |
| toe_armor_L | 24,43 | B | clean (source has 1 non-manifold edge) |
Paw decision: 3 components (roller, foot base, toe armour) because the master already has them as separate closed shells.

## What the pipeline does (all in `tools/magnafit/`, model-specific data only in the recipe)
`mlib.py` helpers, `audit.py` shell table, `build_pilot.py` (group shells, cap open loops, recentre each part so its origin = stored rest transform, contact markers, QC, metadata), `sheets.py` + `sheets_orig.py` (renders), no per-model code.
- Capping: ordered boundary loops, best-fit plane, ear-clip triangulation that follows the loop in 3D, then interior subdivide + relax. Cap faces use a separate interior plastic material (colour = area-weighted mean of the part's own texture). No vertex welding on the exterior (welding rewrites custom normals - found and fixed).
- Connections: `kit_meta.json` has id, part, target, local source/target points, approach axis, connection scale, tolerance ratio 0.07 / 12 deg / 0.14 s, requires. Markers sit on real exterior vertices. No magnetic symbol was drawn (not needed for the pilot; contact patches are small).

## Validation (Phase 3)
- Exterior preserved: per-component normals dot vs master = 1.0, exterior area delta 0, UVs identical (head_core: a handful of coincident duplicate faces make the UV match ambiguous, not checked per face).
- Original vs manufactured, same camera (`01_...jpg`, `compare_metrics.json`): silhouette IoU 0.994-1.000, mean abs colour diff 0.04-0.8 of 255 inside the silhouette; remaining differing pixels are the head caps.
- Open boundary edges: head_core 107 -> 23 (leftover are tiny unclosed slivers in the source, not loops), every other part 0. Non-manifold: 3 in head_core, 1 shin, 1 toe, all from the source. Welded shell count == expected for every part (no stray fragments).
- Self-intersecting triangle pairs are high in the SOURCE too (Meshy fuses sub-shapes: head 692, mane plate 54, toe 48). Caps add some: head +315, jaw R +37, shin +22, mane plate +9. They are hidden inside shells.

## Remaining visual problems (honest list)
1. Head crown: the head's 84-vertex back opening is non-planar (saddle). Its cap is visible as magenta through gaps in the mane when viewed from above, even with the whole lion present: 543 px in the top view, 205 px in the 3/4 view (`04b_...jpg`). It is the main defect. Options: recess the cap deeper, or build a proper inner shell for the head.
2. head_core is still the fused head+mane. A proper mane/head split (blades as parts) was not attempted.
3. Cap shapes are interior-only and not pretty (faceted membranes); fine for hidden spots, not for anything a player rotates to see.
4. 4 of the 14 connection markers fall on real source gaps (crest 2.1 mm, plate-to-knee 5.7 mm, mane plate 7.2 mm, toe 1.4 mm); the marker uses the nearest points, which is right for the metadata but those gaps are visible in the assembled pose by design of the master.
5. Not done: contact symbols, GLB export of the kit, Godot side (phase 4), right-side leg (mirror recipe), remaining lion.

## Reusable vs model-specific
Reusable and automatic: shell table, extraction, loop capping, interior material, recentring, marker/metadata generation, QC, all sheets. Model-specific (human decisions): which shells form a component, which pairs connect. Effort for this pilot after the pipeline existed: one recipe edit + 3 script runs.
