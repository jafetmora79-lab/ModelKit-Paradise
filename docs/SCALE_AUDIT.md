# Workbench and kit scale audit (2026-12-17)

Nothing here is applied yet; the owner approves scale changes first. Room and furniture: 1 unit = 1 cm.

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
