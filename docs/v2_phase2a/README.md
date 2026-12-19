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
**04 Band**: the clean olive bar of master shell 0 only (~100 of the 450 faces); the other ~350 faces in that area are chassis, shards and cream wing plate and were NOT used.
Rebuilt as a swept chamfered bar along the measured spine; hollow, open lower end (sleeve over the housing tab), closed upper end.
**Boundary change (documented):** the master band runs into the plate; in the kit its upper end is shortened to 60 % of the upper segment so it stops just short of the plate rim
(`TOP_TRIM` in `part04_band.py`). It has no connector at the top: it only rests near the plate and is held by the sleeve/tab at the bottom.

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
* The band is a clean simplified bar: the original olive art wear is only partly transferred (flat olive on interior and sidewalls). Needs the owner's eye.
* The band's upper end is 40 % shorter than the master (see above); bringing it back needs a seat on the plate rim.
* Not yet checked against the not-yet-made parts (hubs 28/31, knee hub 7): contact analysis says they touch only the housing outer face / lower front; keep-out volume for the knee link is respected by the housing.
* Interior colours are flat plastic colours, plate interior cream, housing interior dark grey.
