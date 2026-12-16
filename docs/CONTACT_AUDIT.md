# Physical contact audit (scorpion, lobster)

Rule: a connection exists only where two parts really touch. Proximity, same module/limb,
bounding boxes, origins and nearest-neighbour distance never create a connection.

## Method
`tools/kitpipe/kit_contacts.py <kit> [--write]` samples the real surfaces of
`assets/kits/<kit>/<kit>_blockout.glb` (trimesh + KD-tree). A pair touches when at least 6 samples
on each side lie within 0.4 % of the model diagonal. Output: contacts, markers across empty
space, touching pairs without a marker, parts touching nothing, components, per-module contact
signatures, and a step plan that only adds parts touching the built set (or starts a valid
sub-assembly; a part with no partner yet is deferred, never forced). `--write` generates
`scripts/verified_graph_data.gd`; at runtime `VerifiedGraph` drops unverified markers, rewrites
the manual steps, and `Assembly` builds one joint per verified contact (no bounding-box fallback).
Colours, hints and snapping all use those joints.

## Findings (raw 44-part models)
| | scorpion | lobster |
|---|---|---|
| real contact pairs | 61 | 44 |
| connector markers across empty space (gap 0.06-1.34) | 14 of 43 | 22 of 43 |
| touching pairs with no marker | 32 | 23 |
| parts touching nothing | 0 | 7 |
| contact components | 1 | 8 |
| original manual steps adding a part that touches nothing built | 15 | 16 |

After the change: 0 joints between non-touching parts, 0 invalid manual steps, every part reachable
and present in the manual (tests/verified_graph_test.gd).

## Needs review (reported, not silently accepted)
- Lobster parts touching nothing, attached permanently to the nearest same-module part (real gap):
  Pincer_R_Block_07 -> Pincer_R_Block_08 (0.36), Pincer_L_Group_01 -> Pincer_L_Disc_01 (0.63),
  Pincer_L_Block_07 -> Pincer_L_Block_06 (0.33), Pincer_L_Block_05 -> Pincer_L_Block_04 (0.18).
  The gaps mean the separation boundary is wrong; redesign it in the pipeline.
- Equivalent limbs have unequal contact graphs (scorpion Leg 1 L [0,1,1,2,2] vs Leg 1 R [0,1,1,2];
  lobster pincers 10 vs 12 parts). The deconstruction template must segment equivalent limbs
  identically; not fixed here.
- Dropped markers are kept in `kd["dropped_markers"]`; full lists via the tool output.

## Not done
Other seven kits still use the legacy graph. Revised scorpion/lobster construction (visual
comparison) not produced. UI tested headless/xvfb only, not in a real browser.
