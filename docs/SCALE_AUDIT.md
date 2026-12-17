# Workbench and kit scale

## Current: KIT_SCALE = 2.25 (2026-12-17, owner approved)

Total factor against the original kits (not on top of the earlier 1.5). Kit numbers, physics, connectors and mat size in cm
are unchanged; the room is drawn at 1 / 2.25. Rollback: tags `pre-scale-2.25` (1.5) and `pre-scale-1.5` (original).

| Thing | cm |
|---|---|
| Completed models | wolf 26 x 11 x 6, rex 27 x 14 x 13; large ones 27, others about 23 |
| Runners | up to about 27 wide |
| Boxes | 40 (wolf) to 76 (scorpion); rex and ironcrest 68. Sizes come from the bags inside |
| Nippers | 13 |
| Mat / bench | 120 x 70 / 240 x 110 |

- A box too deep for the space behind the mat stands beside it (screen left), turned lengthwise; the opening view widens.
- Saves from 1.0 or 1.5: loose things keep their place on the desk, box / tray / nippers move off the mat if unmoved.
- **Open:** finished models (23 - 27 cm) are longer than the display cabinet's 20 cm compartments and pass through the
  dividers. They are not shrunk. Fix needs wider compartments (cabinet rebuild), owner's decision.
- Photo tent (65 x 55 x 52) has room for every model. Painting station holds no models in the game today.
- Over the 36 - 60 cm box target: scorpion 76, rex and ironcrest 68, rhino and ironjaw 65, lion and hellhorn 61.

## Earlier step: 1.5 (2026-12-17, owner approved)

`Workbench.KIT_SCALE = 1.5` is centimetres per bench unit. Kit geometry, pegs, connectors, runners, bags, boxes, physics
values, snap and camera distances are **unchanged numbers**. The room (authored in cm) is drawn at 1 / 1.5 instead, so
every bench object is 1.5x larger against the furniture. Rollback: git tag `pre-scale-1.5`.

| Thing | Before (cm) | After (cm) |
|---|---|---|
| Workbench | 240 x 110 | 240 x 110 (160 x 73 units) |
| Cutting mat | 40 x 28 | 120 x 70, 1 cm grid redrawn, towards the player |
| Kit boxes (wide) | 18 - 33 | 26 - 50 (from bag contents) |
| Runners, models | x1 | x1.5; finished models up to 18 x 11 x 15 |
| Nippers | 6.5 | 13 (1.5 plus their own 4/3) |
| Parts tray | 14 x 10 | 21 x 15 |
| Booklet | 7 x 10 | 11 x 15 |
| Tool organizer, room, furniture | | unchanged |

Also changed: desk lamp and room drawn at 1 / 1.5 (light ranges with them), cabinet models at true size and turned 8
degrees, new spots for tray, nippers, bin, organizer and lamp. Camera home distance stays 49: it already frames the mat.
Saves without `kit_scale`: tray and nippers on their old spots move off the mat, objects beyond the smaller bench are
brought inside. Scorpion's box (50 cm) and rex / ironcrest (46) exceed the 27 - 45 target; their bags need that room.

## Audit before the correction (2026-12-17)

Room and furniture: 1 unit = 1 cm.

| Thing | In game (units) | Typical real size | Game / real |
|---|---|---|---|
| Room | 680 x 425 x 250 high | a large hobby room | 1.0 |
| Workbench | 240 x 110, top 76 high | oversized on purpose | - |
| Gaming chair | 88 x 88 x 118 high | 70 x 70 x 125 | about 1.0 |
| Cutting mat | 40 x 28 | A2 is 60 x 45 | 0.65 |
| Kit box | wolf 18 x 12 x 6, rex 30 x 21 x 5 | 31 x 20 x 8 | 0.6 - 1.0 |
| Runner (sprue) | up to 12 x 11 | 25 x 18 | about 0.45 |
| Nippers | 6.5 long | 12.5 | 0.5 |
| Completed mech | up to 12 x 10 x 7 | 13 - 20 long | 0.6 - 0.9 |
| Camera | opens at distance 49, fov 75 | - | - |

**Cause.** The gameplay objects use their own units (mostly 0.45 - 0.9 of real size), the room is true cm, and the desk
was made 240 x 110 units for working space. There is no single wrong import factor.

**Mat coverage.** Usable desktop is 238 x 108 = 25,700. Mat now 4%. A 120 x 80 mat is 37%, not 60 - 70%; that share needs
about 170 x 95, leaving no room beside it for box, tray and tools.

**Recommended.**
1. Open the building camera closer (HOME distance 49 -> about 34). Affects the starting view only.
2. Enlarge the mat to 120 x 70, shifted towards the player so the largest box (21 deep) fits behind it.
   Kit geometry, connectors and physics values are unchanged. Affected: `Workbench.MAT` users (mat drawing, box home,
   assembly placement clamps, loose-part goals, FocusBuild centre, lamp position) and the fixed spots of bin, tray,
   nippers and organizer. Old saves keep their object positions, which may now lie on the mat.
A bigger mat makes kits look smaller against the mat. Making the kits themselves bigger against the furniture means one
scale on all gameplay objects (packing, colliders, masses, snap and camera distances, saves) and fewer kits' worth of
room on the desk. Not recommended without a separate plan.
