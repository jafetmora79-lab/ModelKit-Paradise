# Phase 5C - selective cap correction and review build
## Head crown
Rule D implemented as `tools/magnafit/prune_caps.py` (see `MANUFACTURING_RULES.md`). Applied to all 38 parts; it only touched 5: head_C_1 (35 visible cap faces, 72 removed incl. edge ring, 110 hidden cap faces kept, 2 loose fragments dropped), rear_leg_R_1 (43 removed, 64 kept), rear_leg_L_1 (15/12), head_C_2 (4), front_leg_L_4 (4). Exterior geometry, UVs, normals untouched; mane blades not split; component list unchanged (38).
Comparison, identical cameras (forehead close-up, elevated 3/4, underside, isolated head from two sides): `audit/11_head_original_current_corrected.jpg` (row 1 original Meshy, row 2 5B version with the dark patch on the forehead, row 3 corrected). Row 3 matches row 1 in all assembled views.
## Diagnostics re-run (12 views)
- Textured kit vs master, pixels with a large difference: 3032 (5A) -> 1388 (5B) -> 483 (5C); mean difference <= 0.5/255 per view.
- Magenta (reconstructed surface visible): 1.1k px -> ~390 px total over 12 views at 240 px (head 335 thin slivers around the face/jaw gaps, rear_leg_R_1 46, front_leg_L_4 5, head_R_1 3, rear_leg_L_1 0). Not pursued further: invisible in the textured comparison.
- Intentional exceptions: caps hidden when assembled stay (class B), so loose parts look finished; the 23 head / 1 body open edges and non-manifold edges are class C source seams, untouched.
## Standalone checks (`audit/12_corrected_parts_sheet.jpg`)
- shoulder_L_2 / shoulder_R_2: dark flat hub face on a ring. Reads as an intentional moulded face, hidden when assembled. No change.
- front_leg_R_5 / rear_leg_R_4: clean rounded black slabs. Low poly count is not a defect. No change.
- Result: 31 PASS, 7 REVIEW, 0 FAIL (REVIEW = metric flags from the Meshy source only: hidden seams, self-overlap, thin spots; nothing visible on the sheets). Table: `audit/COMPONENT_QUALITY_TABLE.md`.
## Tests
tests/magnafit_full_test.gd 41 PASS; tests/magnafit_test.gd 46 PASS; wolf and rhino smoke PASS. The bench gained one setting (`magnafit/kit_dir`, unset in the repo project), nothing else; production code untouched.
## Playable review build
`build/MagnaFit_Lion_Review.zip` (86 MB; folder `build/MagnaFit_Lion_Review/`, not committed). Unzip, double-click `Play_MagnaFit.bat`. It is the Godot 4.5 engine plus a mini project (bench + 38-part lion + 2 sounds), Compatibility renderer, starts on Relaxed. No Windows export template is installed here, so it is not a stand-alone .exe; it needs no install. Launch was verified to run 240 frames windowed without errors; I did not drive it with a mouse or listen to the audio.
Not done: production connector mapping, web build, mirrored-pair symmetry check.
