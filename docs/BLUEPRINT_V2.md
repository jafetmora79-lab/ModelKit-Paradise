# Manufacturing pipeline V2 - blueprint first (lobster)

Review sheet: `docs/media/blueprint/lobster_v2_review.jpg` (original, all 28 parts, exploded leg, left/right comparison, connector close-up, reassembled).
Nothing here touches the playable kits: output goes to `work/lobster_v2/` (git-ignored). Zero Meshy credits.

## 1. Where the problems came from (original source, not the old cuts)
`source/meshy/lobster.glb` is one mesh of 22 402 triangles in 76 welded shells: one fused chassis shell (6 310 tri, the whole carapace + abdomen + tail fan), 6 leg shells, 2 claw shells and 67 small detail shells.
- **Floating geometry exists in the source.** Of the 67 detail shells, 12 touch nothing (gap 0.006-0.023 of a 1.2 diagonal; shells 7, 17, 20, 21, 27, 34, 36+42, 38, 39+51, 40, 43, 65, 72) and one is a single stray triangle (shell 73). 42 hovers 0.07 above its neighbour. These are armour plates and crest details that Meshy left hovering above the body.
- The claws are 0.025 from the chassis shell and the left front leg 0.054 (3-4 % of the diagonal); in the source they are only linked through small hip/armour shells.
- Therefore the old kit's 7 "touching nothing" parts and 22 connectors across gaps came from BOTH: floating source shells (real) and the old pipeline turning each shell/merge into a part without checking contact (made it worse: connectors across 0.3-1.3 units).

## 2. What V2 does (`tools/kitpipe/blueprint.py`, template `templates/arthropod_blueprint.json`)
1. Read the original GLB (positions, normals, UVs, texture kept; triangles only ever split along a plane, attributes interpolated).
2. Blueprint from the template, not from shells: chassis = axial segments (stations snapped to the narrowest section), every limb = the SAME recipe (leg Hip/Thigh/Foot at 0.34/0.67 of its length, pincer Palm/Claw at 0.45), axis oriented root -> tip, station moved (+-0.12) to the closest section that is a closed outline with room for a peg.
3. Every planar cut gets a flat cap (the section polygon) and ONE standard connector: peg on the child, socket tube in the parent (clearance 1.2 mm in model units, wall 4 mm).
4. Detail shells follow the nearest piece by surface distance. Floating detail is reported and joined with a printed support stem (never a connector across empty space); stray triangles are dropped and reported.
5. Limb roots (Hip, Palm) get a mount peg through the real contact into a socket tube in the chassis piece; the skin faces inside the socket mouth are removed (hidden under the root piece).
6. Instructions come from the verified tree (`blueprint_verify.py`): each step adds a part that touches the build.

## 3. Acceptance (tools/kitpipe/blueprint_verify.py, real mesh contact, tolerance 0.45 % of the diagonal)
| criterion | result |
|---|---|
| parts / connectors / planar cuts | 28 parts, 27 connectors, 19 of 19 cuts closed outlines |
| zero unsupported independent components | PASS (every part touches its parent; 1 connected assembly) |
| zero connectors spanning empty space | PASS (27/27 connect touching parts, peg ends inside the parent) |
| zero floating islands inside parts | PASS (12 floating detail shells joined by stems, listed in blueprint.json) |
| zero specks | PASS (smallest part 0.07 long, >= 150 faces; stray triangle dropped) |
| consistent equivalent limbs | PASS for piece list, connector types and mirrored construction (6 legs, 2 pincers) |
| sequence | PASS: 14 steps, each part added touches the build |
| appearance | reassembled model renders the same as the original (sheet panels 1 and 6) |

## 4. Limits / honest notes
- Added geometry that was not in the source: caps and pegs/tubes (hidden when assembled), 12 small support stems (visible as thin rods under floating plates, 6-23 mm long in a 1.2 unit model), socket holes in the chassis skin under the hips/palms.
- The abdomen is cut into 6 segments by planes across the length axis; the leg and claw cuts are planes across the limb's principal axis, so the Hip piece is long.
- Equivalent limbs follow the same template, but piece sizes differ a little because cut stations snap to the best section on each model.
- Antenna whips are part of the Head (they touch it through a small shell); they are not separate parts.
- Collision: the game uses a convex hull of each part, so pegs widen hulls slightly; no change to the physics code was made.
- Not done: other kits.

## 5. Scorpion (same pipeline, different template: `templates/arthropod_shells_blueprint.json`)
Review sheet: `docs/media/blueprint/scorpion_v2_review.jpg`. Source: 23 366 triangles, 110 shells. Same engine (`blueprint.py`), same connector spec, same verifier; only the anatomy template differs (legs and tail are chains of source shells, so they are grouped by template instead of cut from one shell).
- 32 parts, 31 peg connectors; `blueprint_verify.py` PASS on all criteria (unsupported parts 0, connectors across empty space 0, floating islands 0, specks 0, equivalent limbs consistent, 10-step sequence where every part touches the build).
- Chassis = one part; pincers = Arm/Palm/Claw (fused shells cut at the template stations, 5 of 5 cuts closed outlines); tail = chain of 8 segments by contact from the chassis (armour plates under 290 faces fold into the nearest segment); 6 legs = Hip/Thigh/Foot by position along the leg axis.
- Source problems found: the pincers float 0.054 (R) and 0.109 (L) from the chassis, and rear-left leg 3 has only 2 shells (hip floats 0.028). Mounts therefore cross those gaps with visible pegs (Pincer_L_Arm 0.14 long, Pincer_R_Arm 0.084, Leg_3_L_Hip 0.058). This is the accepted "mount rod" trade-off.
- Leg 3 L had no source shell for its Foot, so its largest shell is cut at the middle (planar cap + peg); its connector is planar while the other legs' are shell-contact pegs. Piece count and types match the other legs.
- Not done: shell-contact pegs are not exact surface fits (cylinders into the neighbouring shell), other kits.

## 6. Game export (lobster + scorpion)
`python3 -I tools/kitpipe/blueprint_export.py <work dir> <name> <kit id> <rot180 0|1>` writes `assets/kits/<id>/` (blockout, parts_flat, albedo) and `scripts/<id>_kitdata.gd` (runners, numbers, steps from the verified tree, one peg marker per connector, `"blueprint": true`).
- The V2 parts ARE the final parts: the lobster/scorpion entries were removed from `PartMerge.MAP` and `VerifiedGraphData.DATA`. The markers are the verified tree, so `Assembly` skips the AABB nearest-neighbour fallback for blueprint kits (`def.blueprint`).
- Tests: smoke wolf/rhino/scorpion/lobster/cheetah PASS; `verified_graph_test` (markers = verified contacts for blueprint kits) PASS for both; pair_input_test PASS for scorpion, lobster, wolf (after two test-geometry fixes: red case uses centres, free-drag grabs a hit spot).
- Not tested: bag drape was not re-baked (fallback collision drape is used for the new part shapes); no manual playtest of the new kits by a human; the other 7 kits are still legacy.
