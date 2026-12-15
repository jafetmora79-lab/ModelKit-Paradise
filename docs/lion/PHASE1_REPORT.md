# Sabertooth / Lion - Pipeline V2, Phase 1 report (v0, NOT approved)

Source: `source/meshy/lion.glb` (sha256 `bd3a1f6badda60fb576271a22ca70e7f803df9cdd85f70782bda55540dd44eab`, file never modified; all tools read it only).
Mesh: 23,116 faces, 2048x2048 texture, custom normals, one material. Axes: nose at -X, tail at +X, Z up, +Y = the lion's right.

## What the file looks like
96 welded connected islands (about half are closed solids). Large ones are fused groups, small ones are armor plates/spikes/discs.
| Island | Faces | What it really is | Verdict |
|---|---|---|---|
| 0 | 3034 | head + face + mane base fused (open surface) | **flag: Region Painter** |
| 1 | 1500 | chassis core (torso, belly) | **flag: Region Painter** (only if we want the torso split into sections) |
| 2, 3 | 1341 / 1306 | whole hind-leg unit per side (thigh armor + hip + upper leg) | **flag** (thigh vs hip vs knee) |
| 4 | 1174 | tail: every segment is fused into one closed solid | **flag** (cut at the visible segment joints, needs approval) |
| 5 | 692 | back weapon: cannon + pylon + upper rack fused | **flag** (cannon / pylon / rack) |
| rest | <700 | individual armor plates, mane blades, fangs, grey knee/ankle discs, claws | usable as they are |

Nothing has been cut. No geometry was generated.

## v0 classification (tools/blender/lion/lion_plan.py)
Method: weld, find islands, build a contact graph (islands whose vertices are within 6 mm), assign each island to a module by position and attachment (module = Chassis, Head, Front Leg L/R, Hind Leg L/R, Tail, Weapon), merge details under 90 faces into the island they touch most ("mechanical ownership"), record contact points.
Result: **59 parts** (target was 36, "not mandatory"): Head 40 islands (mane blades and fangs are separate natural parts), Chassis 18, legs 7-9 each, Tail 4, Weapon 1.
Layout with connectors: `docs/lion/layout_v0.json`. Exploded preview: `docs/lion/exploded_side.png`, `exploded_3q.png`. Islands: `islands_*.png`.

## Known weaknesses of v0
- Part count is higher than 36 and many chassis plates are still loose pieces; a human should decide which to merge.
- Module assignment is positional with a contact tie-break. Shoulder armor plates currently land in Chassis, not the leg modules.
- Connector types in the preview are heuristic (ball for module roots, keyed for the weapon, hinge/tabs/peg by size and flatness). The connector placement uses contact centroids, not yet insertion axes, clearances or wall thickness.
- Preview only; the 36-part layout referenced in the brief was not attached, so it was not used.

## Not done yet (Phases 2-5)
Connector library geometry, validation (fit, clearance, hidden after assembly, collision-free paths, L/R symmetry), subassembly data model in the game, Region Painter V2, and the original-vs-assembled comparison renders.
