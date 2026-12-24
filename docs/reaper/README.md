# Reaper (NF-08, catalogue 026) - for tools that need the robot and its cut parts

| what | file |
|---|---|
| assembled robot, one mesh node per part | `assets/kits/reaper/reaper_blockout.glb` |
| the same parts laid out flat | `assets/kits/reaper/reaper_parts_flat.glb` |
| texture (2048 PNG; the GLBs carry 8x8 stubs) | `assets/kits/reaper/reaper_albedo.png` |
| part numbers, runners, joints, build order | `scripts/reaper_kitdata.gd` (JSON inside `JSON_TEXT`) |
| untouched original model | `source/reaper/master.glb.part00..02` (join with `cat`) |
| pictures | `docs/reaper/in_game.jpg`, `docs/reaper/cuts_and_joints.jpg` |

Box art: `assets/kits/reaper/retail/{cover,end,side}.jpg`. Booklet: `booklet/reaper/` (made with `tools/booklets/make_booklet.py`).

## Parts (64)

- **Chassis** (6): `Chest_Back` A01, `Chest_Front` A02, `Backpack` A03, `Abdomen` A04, `Waist` A05, `Hips` A06
- **Head** (6): `Neck` B01, `Helmet` B02, `Head_Crest` B03, `Head_Blade_R` B04, `Head_Blade_L` B05, `Face` B06
- **Skirt** (4): `Skirt_Rear_C` C01, `Skirt_Front_C` C02, `Skirt_Front_L` C03, `Skirt_Front_R` C04
- **Arm L** (4): `Arm_L_Upper` D01, `Arm_L_Forearm` D02, `Arm_L_Hand` D03, `Shoulder_L_Pad` D04
- **Arm R** (5): `Shoulder_R_Pad` E01, `Arm_R_Spike` E02, `Arm_R_Upper` E03, `Arm_R_Forearm` E04, `Arm_R_Hand` E05
- **Leg L** (9): `Leg_L_ThighSide` F01, `Leg_L_Thigh` F02, `Leg_L_Knee` F03, `Leg_L_Shin` F04, `Leg_L_ShinFront` F05, `Leg_L_Ankle` F06, `Leg_L_Heel` F07, `Leg_L_Foot` F08, `Leg_L_Toe` F09
- **Leg R** (9): `Leg_R_Thigh` G01, `Leg_R_ThighSide` G02, `Leg_R_Knee` G03, `Leg_R_ShinFront` G04, `Leg_R_Shin` G05, `Leg_R_Ankle` G06, `Leg_R_Foot` G07, `Leg_R_Heel` G08, `Leg_R_Toe` G09
- **Weapons** (9): `Scythe_Haft_Lower` H01, `Scythe_Butt` H02, `Scythe_Haft_Upper` H03, `Scythe_Hub` H04, `Scythe_Blade` H05, `Scythe_Tip` H06, `Scythe_Back` H07, `Scythe_Guard` H08, `Scythe_Top` H09
- **Wing L** (6): `Wing_L_Hinge` I01, `Wing_L_F4` I02, `Wing_L_Top` I03, `Wing_L_F3` I04, `Wing_L_F2` I05, `Wing_L_F1` I06
- **Wing R** (6): `Wing_R_Hinge` J01, `Wing_R_F3` J02, `Wing_R_F2` J03, `Wing_R_F4` J04, `Wing_R_F1` J05, `Wing_R_Top` J06
