# V2 proposal - rhino FRONT LEG (left), phase 1: inspection only

Master used: `source/meshy/rhino.glb` (untouched since the initial import; single mesh, 22,388 faces, one 2048 texture). The earlier kitpipe cuts were NOT used. Nothing was cut, rebuilt, installed or exported. Images were rendered from the master with Blender (EEVEE), so they are close to, but not identical to, in-game lighting.

Images (this folder): `A_orig_*` original leg (outer, front, 3/4, rear, inner with centre mass cut away for visibility); `B_coded_*` proposed boundaries (numbers = component ids below); `C_exploded_coded/tex` conceptual exploded view; `G_parts_alone_as_extracted.png` every candidate part alone, 3 angles, EXACTLY as it exists in the master today (not manufactured).

## E. What the original geometry really is
- The model is 110 welded shells, not one lump: the leg is built from closed, clean, mostly chunky blocks (shoulder plate, hubs, shin, foot). Those are good donors.
- **Fused:** the green thigh C-band, the grey "wing" plate behind the shoulder and the hip bracket are part of the 5,200-face chassis shell. In the leg area it is 450 faces (L) vs 181 (R mirror region): the left leg is not a mirror of the right. Isolated (image G4) it is a spiky, hollow-backed mess: long shards, open inside, no thickness.
- **Fused cluster:** the "shin plate" shell (13) is really 4 fused pieces: cream plate, two olive side guards and an orange block.
- **Symmetry:** 5 of 20 leg shells have a mirror partner of a different size (e.g. 7: 366 faces vs 246; 13: 292 vs 270; 53: 120 vs 84). The foot toe blocks differ inside one foot (152 vs 142 faces).
- **Damaged topology:** hip inner cap (31) has an open boundary (17 edges); the chassis shell has 86 open boundary edges and 4 non-manifold edges nearby.
- **Hubs:** the hip "hub" is two separate loose caps, not an axle; knee and ankle hubs are full-width cylinders with a ring only at the outer end.
- **Texture limits:** every hidden face carries baked dark/AO paint at low resolution (see undersides in G). Anything we expose or reconstruct has no real texture. Outer faces are fine (flat colour regions + soft wear), so zoomed art survives. Reconstructed faces must use flat palette colours (already approved).

## D. Proposed components (left front leg; right leg = mirror, one mould)
Insertion axes: +Y = outward (away from body centreline), -Z = down. Order = assembly order.

| # | Component | Purpose | Method | Original surfaces kept | New surfaces needed | Connector | Attach to | Insert dir | Order |
|---|---|---|---|---|---|---|---|---|---|
| 1 | Hip housing (islands 39+63) | structural core of the leg, carries hip axle and the armour | extracted block, add bore + 2 locating pegs | all outside faces | back face (flat, wall ~1 mm game scale), axle bore, peg sockets | axle bore + 2 D pegs | chassis hip boss | -Y | 1 |
| 2 | Hip hub (28 + 31) | hip joint: visible ring cap that locks the housing on | procedural axle (round, flange head) + extracted ring cap as the head; inner loose cap 31 is hidden -> replaced by the axle tip | outer ring cap | axle shaft, tip with snap collar | round axle, snap | housing -> chassis | -Y | 2 |
| 3 | Thigh armour band (green C, from chassis shell) | upper leg cover | extract outer band only, reconstruct whole back/underside, trim shards; this one needs REBUILD of ~60% of its surface | green outer faces + bevels | inner shell face, thickness, end faces, 2 pegs | 2 round pegs | housing front | +X to -X | 3 |
| 4 | Shoulder plate (25) | big visual cover of the hip | extracted solid shell, hollow back | all outer faces incl. orange chevron | reconstructed back with 2 sockets | 2 pegs on housing top | housing + chassis flank | -Y | 4 |
| 5 | Knee hub (7) | knee joint | already a clean cylinder: keep, add axle bore/keyway | complete | end faces, bore | axle through leg blocks | housing / shin | -Y | 5 |
| 6 | Knee guard (54) | front knee cover | extracted solid | all | flat back + 1 peg | peg into knee hub flange | knee hub | +X to -X | 6 |
| 7 | Shin plate (13 split in 4) | lower leg cover | split fused cluster at creases; keep cream plate as main part, olive guards as one small mirrored pair OR merged | cream/olive/orange outer faces | back faces, 2 pegs | 2 pegs | knee/ankle hubs | -Y | 7 |
| 8 | Ankle hub (8) | ankle joint | keep cylinder, add axle | complete | bore | axle | shin / foot | -Y | 8 |
| 9 | Foot (35 + 49) | ground contact | extracted blocks fused into one moulded foot (same black) | all outer faces | underside sole (flat, small bevel), ankle socket | 1 round peg + key | ankle hub | -Z | 9 |
| 10,11 | Toe armour A/B (43, 46) | front toe covers | extracted solids; make L/R equal by mirroring one | outer | back faces + peg each | 1 peg each | foot | +X to -X | 10 |

Count: 11 pieces (7 distinct moulds after mirroring the toes). Lean alternative: merge 6 into 5 and 10+11 into the foot = 8 pieces; I recommend the lean version unless the owner wants more pieces to build. No parts invented: every item is a real block or hub of the original design; only the axles are new.

## F. Extract / partial rebuild / procedural
- **Extract as-is (clean donors):** 4 shoulder plate, 5 knee hub, 6 knee guard, 8 ankle hub, 10/11 toes, 9 foot. Need only new backs/connectors.
- **Partial reconstruction:** 1 hip housing (open interior, dark baked back), 2 hip hub (two loose caps -> one axle part), 7 shin cluster (must be split).
- **Heavy reconstruction:** 3 thigh band (fused, shards, open). Highest risk.
- **Procedural:** the axles/pins for hip, knee, ankle; all peg/socket pairs; any wall and back face. Sizes from game scale and the working camera distance (about 1/4 of the part's thickness, not real mm).

## G. How the parts will look on the bench
`G_parts_alone_as_extracted.png` shows today's state, which exposes the problems: baked-dark rear faces, hollow cups, the spiky band. Target after manufacturing (not shown, nothing built): every piece gets a flat, bevelled back plane with one deliberate wall, visible round sockets/pegs, same flat colour as its outer face, no stray fragments. Hubs read as proper pins with heads; the thigh band reads as a curved shell with a rim.

## Biggest risks
1. Thigh band: the fused chassis geometry is too damaged for extraction; the reconstructed surface will be essentially new modelling and must be zoom-checked against the original (lesson from the rhino face).
2. Left and right legs are not mirrors in the master: pick the cleaner side and mirror it, which changes the other leg's silhouette slightly.
3. Baked-dark undersides: reconstructed faces will use flat colour; check they do not look pasted next to the textured outside.
4. The shin cluster split must follow its real creases or shows arbitrary cuts.
5. Connector sizes are not yet validated against the game camera; do that on one part first.

Not tested: nothing in-engine; no assembly collision check (no connectors exist yet).
