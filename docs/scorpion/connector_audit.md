# Venomstrike scorpion - connector audit

43 joints. **15 have a physical peg + socket and pass the exported-file audit** (male on child wall, real recessed hole, hole hidden, clearance 0.12 r, axes match, same material). **28 are snap fits: these are NOT counted as passed physical connectors.** In the game a snap-fit joint has no pin, no yellow/cyan marker and the manual says `Seat X flush on Y (surface fit, no pin)`.

## Why the 28 were skipped

| Module | Child part | Parent part | Wanted | Dominant reason | Candidate-axis rejection counts | Axis vs limb link (cos) | Insertion path blocked |
|---|---|---|---|---|---|---|---|
| Chassis | Chassis_Block_01 | Chassis_Group_01 | peg | axis hits no wall (fused/open geometry) | no_wall_hit 529, child_host 346, parent_host 116, gap 299, gap_visible 40 | 1.0 | 0.0 |
| Chassis | Chassis_Disc_02 | Chassis_Block_01 | peg | clearance/boolean guard refused the hole | hole_cut_guard 1 | 0.98 | 0.24 |
| Chassis | Chassis_Disc_01 | Chassis_Group_01 | peg | invalid placement (walls too far apart) | no_wall_hit 259, gap 470, gap_visible 29 | 0.99 | 0.0 |
| Pincer R | Pincer_R_Group_01 | Chassis_Group_01 | peg | invalid placement (walls too far apart) | gap 646, no_wall_hit 165, gap_visible 77 | 0.92 | 0.0 |
| Pincer R | Pincer_R_Block_01 | Pincer_R_Group_01 | axle | invalid placement (walls too far apart) | gap 716, no_wall_hit 25 | 0.53 | 0.17 |
| Pincer R | Pincer_R_Block_02 | Pincer_R_Group_01 | axle | clearance/boolean guard refused the hole | hole_cut_guard 1 | 0.5 | 0.38 |
| Pincer L | Pincer_L_Block_01 | Chassis_Group_01 | peg | invalid placement (walls too far apart) | no_wall_hit 195, gap 549, gap_visible 66 | 0.99 | 0.0 |
| Leg 1 L | Leg_1_L_Block_01 | Leg_1_L_Block_02 | peg | clearance/boolean guard refused the hole | hole_cut_guard 1 | 0.65 | 0.06 |
| Leg 1 L | Leg_1_L_Plate_01 | Leg_1_L_Block_03 | peg | axis hits no wall (fused/open geometry) | no_wall_hit 305, gap 96 | 1.0 | 0.0 |
| Leg 1 R | Leg_1_R_Plate_01 | Leg_1_R_Group_02 | peg | axis hits no wall (fused/open geometry) | no_wall_hit 305, gap 155, gap_visible 9, child_host 6 | 1.0 | 0.0 |
| Leg 2 R | Leg_2_R_Block_01 | Leg_2_R_Group_01 | peg | clearance/boolean guard refused the hole | hole_cut_guard 1 | 0.97 | 0.0 |
| Leg 2 L | Leg_2_L_Block_02 | Leg_2_L_Group_01 | peg | clearance/boolean guard refused the hole | hole_cut_guard 1 | 0.96 | 0.01 |
| Leg 2 L | Leg_2_L_Group_01 | Chassis_Group_01 | axle | invalid placement (walls too far apart) | gap 150, no_wall_hit 25 | 0.62 | 0.09 |
| Leg 2 R | Leg_2_R_Group_01 | Chassis_Group_01 | peg | intentional fallback (audit: hole visible from outside) |  | 0.76 | 0.05 |
| Leg 2 R | Leg_2_R_Block_02 | Leg_2_R_Block_01 | peg | clearance/boolean guard refused the hole | hole_cut_guard 1 | 0.28 | 0.17 |
| Leg 2 L | Leg_2_L_Group_02 | Leg_2_L_Block_02 | peg | clearance/boolean guard refused the hole | hole_cut_guard 1 | 0.59 | 0.07 |
| Leg 2 L | Leg_2_L_Block_01 | Leg_2_L_Group_01 | peg | axis hits no wall (fused/open geometry) | no_wall_hit 304, gap 39, gap_visible 38, child_host 11 | 1.0 | 0.0 |
| Leg 2 R | Leg_2_R_Block_03 | Leg_2_R_Group_01 | peg | invalid placement (walls too far apart) | no_wall_hit 248, child_host 42, gap 350, gap_visible 210 | 1.0 | 0.0 |
| Leg 2 L | Leg_2_L_Block_03 | Leg_2_L_Group_01 | peg | invalid placement (walls too far apart) | no_wall_hit 257, gap_visible 106, gap 316, child_host 65 | 1.0 | 0.0 |
| Leg 2 L | Leg_2_L_Plate_01 | Leg_2_L_Block_03 | peg | invalid placement (walls too far apart) | gap 405, no_wall_hit 81 | 1.0 | 0.0 |
| Leg 3 R | Leg_3_R_Block_03 | Leg_3_R_Block_02 | peg | axis hits no wall (fused/open geometry) | no_wall_hit 300, gap 268, gap_visible 194, child_host 25, uncovered 1, parent_host 1 | 1.0 | 0.0 |
| Leg 3 R | Leg_3_R_Block_04 | Leg_3_R_Block_03 | peg | clearance/boolean guard refused the hole | hole_cut_guard 1 | 0.39 | 0.11 |
| Leg 3 L | Leg_3_L_Block_01 | Leg_3_L_Group_01 | peg | axis hits no wall (fused/open geometry) | no_wall_hit 265, gap_visible 175, gap 156, child_host 58 | 1.0 | 0.0 |
| Leg 3 R | Leg_3_R_Block_01 | Leg_3_R_Block_02 | peg | invalid placement (walls too far apart) | no_wall_hit 154, child_host 545, gap 637, depth 52, gap_visible 12 | 1.0 | 0.0 |
| Tail | Tail_Group_03 | Chassis_Block_01 | peg | clearance/boolean guard refused the hole | hole_cut_guard 1 | 0.99 | 0.03 |
| Tail | Tail_Disc_01 | Tail_Block_02 | peg | clearance/boolean guard refused the hole | hole_cut_guard 1 | 0.42 | 0.16 |
| Tail | Tail_Disc_02 | Tail_Group_03 | peg | insufficient internal volume | no_wall_hit 424, depth 227, child_host 518, parent_host 133, gap 438, uncovered 64, gap_visible 278 | 0.25 | 0.02 |
| Tail | Tail_Group_01 | Tail_Block_01 | peg | invalid placement (walls too far apart) | no_wall_hit 198, gap 853, gap_visible 127 | 1.0 | 0.0 |

## Tally

| Reason | Joints |
|---|---|
| clearance/boolean guard refused the hole | 10 |
| invalid placement (walls too far apart) | 10 |
| axis hits no wall (fused/open geometry) | 6 |
| intentional fallback (audit: hole visible from outside) | 1 |
| insufficient internal volume | 1 |

## Reading the reasons

- **clearance/boolean guard refused the hole (10)**: a valid axis and anchoring were found, but cutting the socket hole would have changed more than 10 original polygons or more than 3x the cutter's cross-section, or failed the open-hole/clearance post-check. This protects the visible surface (assembled-vs-original diff is 0.06 percent). Best candidate for a shared fix: cut the hole only in polygons that are hidden when assembled.
- **invalid placement, walls too far apart (10)**: the pin would have to bridge a gap longer than 14 r between child and parent wall inside a hollow shell, or its hole would show from outside.
- **axis hits no wall / fused or open geometry (6)**: most candidate axes leave the part without hitting a wall on one side (thin, open or fused shells; cap faces rejected because they would be visible).
- **insufficient internal volume (1)**: Tail_Disc_02 -> Tail_Group_03.
- **intentional fallback (1)**: Leg_2_R_Group_01 -> Chassis_Group_01 passed the build gate but the audit found its hole visible from outside, so it is set snap-only in kit.config.json.
- Collision: 13 of 43 joints have a partly blocked straight insertion path (> 5 percent); 6 of them still have pin geometry (not counted as valid). The game snaps them anyway (no collision in the drag).
- Brief's defining features: pincer R has NO physical connector (shoulder, arm and claw joints are snap fits); pincer L has one peg (Pincer_L_Group_01). No claw hinge axles, no keyed stinger mount. Tail: pegs on 4 of 8 joints (Tail_Group_02, Tail_Disc_03, Tail_Block_02, Tail_Block_01), plain pegs. Hinge axles failed because the claw pivot axis crosses only one limb section (same unsolved case as the lion elbow). Manual joint overrides for the hinge and the stinger were tried and changed nothing.

## Does a snap fit still feel like building?

Real-input play-through (docs/scorpion/playtest.md): all 44 parts are clipped, carried and snapped, all 10 modules attach, final pose error 7e-7. Snap joints give the same drag/snap feedback as pegged joints; they lack the visible peg/hole and the 'Plug X into Y' step text. 28 of 43 joints (65 percent) are 'seat flush': weaker than a real kit, especially pincers and the tail.
