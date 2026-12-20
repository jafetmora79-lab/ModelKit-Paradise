# V2 Phase 2A - three manufactured rhino leg parts (branch exp/manufacturing-v2)

Parts: **01 Shoulder plate, 02 Hip housing, 04 Thigh armor band**. Nothing else was made, nothing is integrated in the game, wolf and masters untouched.
Everything is scripted: `blender -b -P tools/v2/build_parts.py -- <out> 01 04 02` (parts + `qc.json` + `parts.blend`),
then `blender -b -P tools/v2/render_phase2a.py -- <out>/parts.blend <imgdir>` (`ASSEMBLY=1` for the assembly renders). No manual steps.
Connector numbers live in `tools/v2/connectors.py` (single source of truth for both mating sides).

## Method (all three)
Closed outer solid from the original exterior -> boolean EXACT minus a shrunk cavity (uniform wall) -> new geometry (pads, pegs, bosses, tab) by boolean
-> rim bevel -> clean-up -> QC. Exterior faces keep the original UVs/texture. Every face that is not on the original surface (interior, rim, connectors)
gets a flat-colour UV (one texel of the same plastic colour), so no texture stretch. The band is swept directly (outer + inner skin), not boolean.

## Per part
**01 Plate** (master shell 25): cream + orange chevron exterior untouched. Back is a hollow shell (wall 10 mm in game units x0.1 = 0.010 master), open back with bevelled rim,
flat seat pad and two round pegs (r .0075, length .016, axis -Z) with bosses inside. Plate is seated on the housing top block.
**02 Hip housing** (master shells 39 + 63, rebuilt as ONE part): octagon body hollow with open back (rim plane y=.117), axle boss with through bore on the hip axis (reserved
for the hip axle: shaft r .016, bore r .0164), three ribs, solid top block with flat seat + two peg sockets for the plate, blade tab that the band slips over,
plate rim / band relief cut with clearance. Reads complete on its own.
**04 Band** (revised): the complete olive armour piece of master shell 0 (137 connected faces; the first version used only ~100 and came out too thin and too short).
Spine and thickness were measured from the piece's silhouette (centre line per row/column), so length, bend and thickness now follow the master: lower end (.451,-.090),
bend near (.470,.019), upper end (.352,.040), thickness .032 / .035 / .038 / .024. Hollow, open lower end (sleeve over the housing tab), closed upper end.
Texture: the original olive surface (wear, edge highlights, grey top cap) is baked (Cycles, selected-to-active) onto the band's exterior with a box-mapped 6-tile UV atlas into its own 1024 px albedo `band_albedo.png`; interior and cut faces map to one flat olive patch. Reproduced by `L.bake_texture` in `build_parts.py`. Where the master band runs under the plate, the band is cut to the plate envelope (0.4 mm clearance) with the wall kept behind the cut.
**Boundary changes (documented):** (1) inboard face pulled in 2.6 mm (y width .0555 instead of .0577) to clear the housing rim plane; (2) band cut to the plate envelope where they overlap in the master.
The band has no connector at the top; it is held by the sleeve/tab at the bottom and sits under the plate rim.

## Connectors (mating pairs designed together; clearance 0.0004)
| Pair | Insertion axis | Male | Female | Seated position |
|---|---|---|---|---|
| plate -> housing | -Z (plate lowered straight down) | 2 pegs on plate at (x .391/.411, y .182) | 2 sockets, 1.6x clearance wider, deeper | plate pad on flat housing seat (0.4 mm gap) |
| band -> housing | along lower band axis (about 8 deg off vertical) | blade tab on housing (chamfered, 0.4 mm clearance) | open lower end of hollow band | band end face on housing slope |
| housing -> chassis | +Y/-Y hip axis (reserved) | future axle | boss bore through the outer wall | rim plane y=.117 on chassis |

## QC (tools/v2 `qc`, final build)
All three: non-manifold 0, open boundary 0, loose 0, zero-area faces 0, single component, not flipped, self-intersecting triangle pairs 0, UV stretch faces 0.
Assembled mutual interference (plate-housing, plate-band, housing-band): 0 triangle overlaps. Closed geometry alone was not the criterion: every part was also inspected visually
against the original (sheets `*_orig_vs_new_*.jpg`).

## Known limits / open questions
* The band is a clean swept bar: the master's extra facets/bevels are simplified. Its albedo is baked, so it uses its own texture file (not the shared kit atlas); some dark smears from the original's hidden inner surfaces appear on faces that are never visible.
* Not yet checked against the not-yet-made parts (hubs 28/31, knee hub 7): contact analysis says they touch only the housing outer face / lower front; keep-out volume for the knee link is respected by the housing.
* Interior colours are flat plastic colours, plate interior cream, housing interior dark grey.

## Parts 03 and 05 (added)
Contact sheet: `parts_03_05_hubs.jpg` (five parts assembled; original vs new for each hub). `qc.json` now has all five parts.
**03 Hip hub** (master shell 28): the visible outer ring cap rebuilt as a hollow axle-head cap (round pocket, boss) with an axle (r .016, bore .0164) that runs through the housing bore along Y
and ends in a chamfered tip (y .099) for the chassis boss (reserved). Back plane 0.7 mm off the housing outer face. The loose inner cap (shell 31) is not a separate part: the axle tip replaces it.
**05 Knee hub** (master shell 7): original exterior kept; inner end opened into a hollow pocket (lower half; the upper half stays solid because the housing and hip cap bite into the master hub),
axle tube + blind bore (r .0124, stops short of the outer face art). The master hub overlaps the housing and the hip cap, so it is cut to their envelopes with 0.4 mm clearance.
QC: all five parts manifold, closed, 1 component, 0 self-intersections; mutual interference between all 10 pairs: 0.
Not covered: part numbering 03-05 was read as 03 hip hub and 05 knee hub (04 is the band, already done). The knee hub's far end and the axle bore have no mating part yet.

## Parts 06, 07, 08 (added)
Sheet: `parts_06_08_guard_shin_ankle.jpg` (top row: all eight parts assembled; then original / new outboard / new inboard). `qc.json` has all eight parts. Code: `tools/v2/part_leg2.py`.
**06 Knee guard** (shell 54): original exterior, inner end opened into a hollow shell (wall .005), trimmed to clear 05, 02, 03 (clearance .0004).
**07 Shin plate** (shell 13, a fused cluster with 56 self-intersections in the master): fused clean, same hollow recipe, trimmed to clear 05, 06, 02, 03.
**08 Ankle hub** (shell 8): same recipe as the knee hub (pocket on the lower half, axle tube r .019, blind bore r .011), trimmed to clear 07.
QC: all eight parts closed, manifold, 1 component, 0 self-intersections; interference between all 28 pairs: 0.
Known limits: the master knee hub bites into the dark end of the guard, so the guard has a visible notch there (clearance cut, not a mating feature yet).
No connectors (pegs/sockets) between 05-06-07-08 yet; the foot shells (35, 49) are not built and were not trimmed against.

## Parts 09, 10, 11 and the lower-leg connectors (added)
Sheet: `parts_09_11_foot_toes_connectors.jpg` (all eleven parts assembled; foot and toe A shown apart, pegs visible). `qc.json` has all eleven parts. Code: `tools/v2/part_leg2.py` (parts), `tools/v2/part_conn.py` (connectors).
Build everything: `CONN=1 V2_OUT=<dir> blender -b -P tools/v2/build_parts.py -- <dir> 01 04 02 03 05 06 07 08 09 10 11` (without `CONN` the connectors are skipped).
**09 Foot** (shells 35 + 49, fused): hollow heel block (35); the second block (49) is mostly hidden inside the ankle/shin in the master, so after clearing 07 and 08 only a ragged remnant of it is left. A 1 mm tip is trimmed by a measured box. **10/11 Toe armour A/B** (43, 46): original exteriors, hollow, trimmed against the foot.
**Connectors** (round pegs r .006, length .009, socket clearance .0004/side; position and axis measured from the finished parts): 06 to 05, 07 to 05, 07 to 08 (the foot also gets a clearance hole for this peg), 09 to 08, 10 to 09, 11 to 09.
QC: all eleven parts closed, manifold, 1 component, 0 self-intersections; interference between all 55 pairs: 0.
Known limits: the foot's second block is a remnant, the guard has a notch where the knee hub bites into it (see 06), toe pegs sit on whatever surface faces the foot in the master (placement not yet reviewed for how it looks or snaps in game scale), no UV/texture rework for the new inner faces beyond flat colour, nothing imported into Godot.

## Mirror and fixes (added)
`both_front_legs_mirrored.jpg`: left leg and its mirror (right leg). `tools/v2/mirror_legs.py <parts.blend> <out.glb>` writes both legs (suffix _L/_R); mirrored parts keep QC (closed, positive volume, 0 self-intersections). The 5.5 MB GLB is not committed (no game integration yet). Only the front pair is covered: rear legs were never inspected.
Guard (06): cavity now stays 4 mm further from the neighbours, so the wall near the knee hub is thicker (QC unchanged).
Not fixed: the foot's second block is still the trimmed remnant (a convex-hull rebuild created overlaps and was dropped); the knee hub (05) has a saddle cut where the housing sits on it, and one hairline see-through slit in that cut (two clearance cuts meet), seen only from above at the inner end.

## Rear legs (partial)
Sheet: `rear_leg_parts_and_mirror.jpg` (rear left leg assembled, then both rear legs, left + mirror). `qc_rear.json`. Code: `tools/v2/part_rear.py`; build with `CONN=1 V2OUT=<dir> V2_OUT=<dir> blender -b -P tools/v2/build_parts.py -- <dir> R` (note: `go.sh` style `V2OUT` picks the out dir). Mirror: `mirror_legs.py` (handles the `R..` names).
The rear leg is a different design from the front one (its own shells), not a copy of it. Built from master shells: R33 hip cap, R16 hip housing, R14 thigh plate (cream + orange chevron), R74 hip skirt, R95 hip block, R37 foot, R48 / R41 toes. Same recipe as the front leg; pegs/sockets: R33-R16, R16-R14, R95-R16, toes-foot (R74 has no contact patch, so no peg).
QC: all 8 closed, manifold, 1 component, 0 self-intersections (R41: 1), interference between all pairs 0; mirrored set the same.
NOT done: shell 3 (the rear lower leg: knee hub, guard, shin and ankle fused into one open, self-intersecting shell with 24 open edges; every automatic split I tried gave garbage) - the foot and toes therefore have nothing to attach to yet. R14 and R16 are solid, not hollow (cavity boolean fails on their fused, self-intersecting source shells; R16 had a sub-block dropped during repair, volume .00065 vs .00087). Shells 70 (orange arch) and 56 (rear body panel) sit on the body and are left out. The rear leg has no thigh band equivalent checked. Nothing integrated into Godot.

## Rear lower-leg shell (3): what the hand split found
Shell 3 is two edge-connected pieces. (a) 112 faces: a clean closed block, the rear knee guard. It is now part `R54_Knee_guard` (hollow, trimmed to clear the hip parts; 0 overlaps with the other rear parts, QC clean).
(b) 742 faces: the fused remainder = ankle hub (grey cylinder, axis y, centre x -.086 z -.2653, r .0327), a cream diagonal plate and two dark blocks, pushed into each other with the inner faces still present (211 self-intersections, one 24-edge open gap). NOT split yet. Tried: colour classes, UV charts, edge connectivity, per-block hole filling, exact self-union with repair, and an exposed-skin filter (630 of 742 faces are visible from outside; image `rear_lower_leg_exposed_skin.jpg`, the skin itself is clean but cannot be closed into a manifold solid automatically: hole fills leave 46 open edges, fuse + repair drops half the volume). Replacing the hub with the front ankle hub (island 8) was rejected: median surface mismatch 1.4 mm, so it is not the same shape.
Next real step is manual: model the plate and the two dark blocks as separate closed solids around the skin (cut planes or hand-built hulls), or accept a hand-sculpted stand-in for the hidden junction between them.

## FINAL deliverable (legs)
`rhino_four_legs_final.glb` (6 MB, 42 meshes: `L_`/`R_` prefix = left/right; 11 front + 10 rear parts per side) and `four_legs_final.jpg`. Rear part `R03_Lower_leg_AS_IS` is the original fused rear lower-leg remainder, NOT manufactured (not hollow, not clean, no connectors); everything else is as described above. Front-leg known defects (foot second block, knee-hub slit) and rear R14/R16 solid still apply. Not integrated into Godot.
