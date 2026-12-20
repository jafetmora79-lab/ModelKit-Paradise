# MagnaFit feasibility: the 11 fused-shell kits (dinosaurs + Neural Frame humanoids)

Status: BLOCKED FOR NOW, not permanently incompatible. Production data of all 11 is unchanged. Zero Meshy credits.
Samples: **rex** (dinosaur) and **phantom** (humanoid). Probe: `tools/magnafit/rollout/feasibility.py` (read-only), raw numbers in `docs/magnafit/rollout_results/feasibility_{rex,phantom}.json`.

## Why the shell-grouping method does not apply
All 11 masters are a single fused shell (120k-340k faces); MagnaFit groups the master's own shells, so there is nothing to group. Their production parts were made by cutting the fused mesh and filling every cut (tools/dino, tools/mecha).

## What the existing production parts look like (measured)
| | rex | phantom |
|---|---|---|
| production parts | 53 | 69 |
| registration of parts onto master | exact (score 1.0, mean error 2e-5 of body size) | exact (1.0, 7e-6) |
| master faces owned by exactly one part | 95.3% | 95.9% |
| master faces owned by none / several | 4.6% / 0.13% | 1.1% / 2.9% |
| share of production part faces that are original master polygons | 67.8% | 38.6% |
| rest (cut fills, merged connector material) | 32.2% | 61.3% |
| parts that are closed single solids | all | all (6 have loose connector solids) |

The original polygons inside the production parts are exact copies (same positions), so original artwork, UVs and normals can be recovered from the master.

## Partition of the master by existing ownership (what options 1+2 would feed to the cap rules)
| | rex raw | rex cleaned (islands < 120 faces merged) | phantom raw | phantom cleaned |
|---|---|---|---|---|
| cut loops between parts | 310 | 129 | 412 | 228 |
| part pairs | 83 | 67 | 131 | 117 |
| loops per pair (median) | 3.7 | 1.9 | 3.2 | 2.0 |
| planar loops | 59% | 61% | 74% | 80% |
| master faces moved to another part | 0 | 9.4% | 0 | 6.1% |

A clean cut is one loop per pair. The raw transfer is ragged (small ownership fragments along the cuts); cleaning helps but moves 6-9% of the faces between neighbouring parts and still leaves about two loops per pair.

## Options
1. Reuse the existing segmentation as separation guide: **yes** for the part list, names, modules, joints and ownership of ~95% of faces (no re-segmentation, articulation and manual order stay valid).
2. Transfer ownership to the master: **works** (exact registration), but needs the cleanup above and a rule for the 1-5% unowned or multiple faces.
3. Localized cuts at natural seams: needed for the pairs that stay multi-loop or non-planar after cleanup (about 40% of rex loops, 20% of phantom loops). Not attempted here (this is where the new geometry, and the risk, is).
4. Group problematic components into larger pieces: cheapest and safest fix for pairs with many loops (raw partition: 51 of 53 rex parts and 64 of 69 phantom parts have more than 3 boundary loops in total; after cleanup 27 and 55); lowers part count, changes numbering and manual.
5. Keep satisfactory production parts and repair only defective ones: possible, a part is a candidate when all its loops are planar and single per neighbour. Not yet counted per part.

## Recommendation
Humanoid: **medium-high feasibility** (80% planar after cleanup, 61% of its present faces are fill material that MagnaFit's recessed interior would replace). Dinosaur: **medium** (61% planar). Suggested pilot, in order: (a) per-part scoring of the cleaned partition, (b) keep parts that score clean (option 5), (c) group the rest (option 4) before cutting anything (option 3), (d) run the existing MagnaFit build/prune/metrics on the ownership partition instead of shell groups (needs a face-group extractor in `build_pilot.py`), (e) re-export through the existing nf_export/dino exporter so joints and pivots are preserved. Estimated cost: one Blender tool plus a per-kit run of a few minutes, no credits.
Risks: moving boundary faces changes which part owns a surface patch (visible only at part edges); humanoid connector material and hollow fills currently supply the fit, MagnaFit forbids physical pegs, so connectors must become invisible logical markers as for the quadrupeds.
