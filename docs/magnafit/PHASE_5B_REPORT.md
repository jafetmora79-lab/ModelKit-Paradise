# Phase 5B - component quality audit (lion, 38 parts)
Branch exp/magnafit-v1. Production snapping, config and gameplay untouched. Not mapped to production connectors.

## Deliverables (docs/magnafit/audit/)
- `audit_sheet_1..3.jpg`: all 38 parts, 4 tiles each (exterior 3/4, interior 3/4, underside, clay with cavity shading), border colour = status.
- `08_magenta_12views.jpg`: 12 directions (6 around at +20 deg, 3 elevated at +60, 2 underside at -30, 1 straight down). Left = uncut master (grey clay), right = assembled kit with every cap/interior surface magenta.
- `09_original_vs_assembled_textured.jpg`: same 12 cameras, textured, master vs kit.
- `10_godot_full_lion_assembled.jpg`: real windowed Godot screenshots of the assembled lion.
- `COMPONENT_QUALITY_TABLE.md`, `status.json`, `metrics.json`, `magenta_attrib.json`, `edge_visibility.json`; scripts in `tools/magnafit/` (`audit_parts.py`, `diag_views.py`, `diag_islands.py`, `diag_edges.py`, `zoom_diag.py`, `tex_diff.py`, `report_5b.py`, `run_5b.sh`).

## Result: 22 PASS, 15 REVIEW, 1 FAIL
Statuses come from deterministic rules (see `report_5b.py`) plus my reading of the sheets. REVIEW mostly means "a metric flagged it, nothing visibly wrong on the sheet"; the ray-parity "self-overlap" flags are inherited Meshy self-intersections, not new defects.
- Texture stretch: none (all parts <0.1%). Normals: identical to master (dot 1.0). Floating fragments: none (welded shell count equals expected for all 38). Walls: median thickness is not paper-thin anywhere; a few parts have 3-4% thin samples (source).
- FAIL head_C_1: the head/mane crown cap is still visible through gaps between mane blades (969 px over 12 views at 240 px, ~0.3% of the frame area per view at worst).
- REVIEW rear_leg_R_1 (164 px), rear_leg_L_1 (132 px), front_leg_L_4 (22 px): small cap patches visible at the hip joints. head_R_1 is down to 3 px (PASS).
- REVIEW shoulder_L_2 / shoulder_R_2: a flat disc cap is 26% of the surface when the part is loose (hidden when assembled). front_leg_R_5 / rear_leg_R_4: 60-face plain slabs from the source.

## What I found about the defect
In the master those spots are real see-through gaps showing dark inner walls. The kit filled them with a light beige cap, which is what showed. Repairs (local, exterior geometry/UVs/normals unchanged):
1. Caps of big non-planar mouths are sunk deeper into the part (up to 50% of mouth size, never more than 45% of the free room behind the mouth) - only on the five parts that showed magenta (`cap_opts` in the recipe).
2. All interior (cap) plastic is now moulded dark (`int_shade` 0.2), matching the dark inner walls the master shows.
Measured, textured kit vs master over the 12 views, pixels with a large colour difference: 3032 before -> 1388 after (-54%); mean difference 0.02-1.3 / 255 per view. Geometry of the visible cap patches is still present, so the head crown remains FAIL until the owner picks an approach (below).

## Open head / body edges
- head_C_1: 23 open edges + 3 non-manifold; body_C_1: 1 open + 3 non-manifold; four leg parts 1 non-manifold each. All on original exterior faces (material 0), none on caps. Faces touching them are visible in at most 58 px (head) / 153 px (body) over 12 views, and a zoom of the largest (body, 4.9 cm seam) is identical to the master. They are seams where the Meshy source surfaces overlap or abut, not holes. Left untouched: welding them would rewrite the original normals. Classified intentional/source.

## Decision needed for head_C_1 (not done)
A. Leave the cap only where it is hidden and delete the visible cap faces (matches the master's real opening; loose head shows a hole at the crown).
B. Split the mane blades off the head as their own parts (bigger change, new connections).
C. Accept as is (dark patch, 54% less visible difference, still visible from the top).

## 0.14 s seating issue (bench vs production)
- Cause (bench only): `MagnaFitBench.seat()` computes a child's target from the parent's current transform while the parent may still be easing in over 0.14 s, so a child seated within that window lands against a half-arrived parent. I found it while scripting screenshots (parts ended up scattered).
- Production: not affected. `Kit._place()` tweens each part to `piece_target(key)`, an absolute world target from the master, and modules finish pending tweens before parenting (`_module_done`). No parent-relative seating exists there.
- Bench fix (experimental bench only, production untouched): `parent_now()` now uses the parent's final seated transform. Not covered by a headless test (headless seats instantly); verified only by the windowed screenshot script.

## Validation
`tests/magnafit_full_test.gd` 41 PASS, `tests/magnafit_test.gd` 46 PASS (note: the previous commit claimed 46 before section 7b actually ran; it had a bug and is fixed now), wolf and rhino smoke tests PASS.
Not tested: real mouse play on the full kit, audio, web export.
