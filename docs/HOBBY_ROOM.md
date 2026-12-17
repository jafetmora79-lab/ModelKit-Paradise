# Hobby room, cutting mat and atmosphere (update 1 of the "Hobby Room, Presentation and Career" brief)

## What is implemented (phases 1-3)
- `scripts/hobby_room.gd` (`HobbyRoom`): walls (sage), skirting, crown moulding, floor, ceiling, window with a glowing pane, rug, office chair, workbench body with drawer pedestals and knee shelf, rear hutch, two wall shelves, paint rack (one MultiMesh, 24 bottles), tool pegboard, display cabinet, storage drawers, photography corner. ~120 meshes.
- Every furniture piece is a **slot** described in `assets/room/manifest.json` (size, orientation, function, collision, movable parts, location). `docs/ROOM_ASSET_MANIFEST.md` is generated from it (`python3 -I tools/room_manifest_doc.py`). Put a GLB at `assets/room/<id>.glb` and it replaces the placeholder automatically (uniform fit to the slot, bottom centre on the origin). Set `"enabled": false` to remove a slot (e.g. the hutch when the supplied desk already has one).
- The room lives inside the `Workshop` node, so the photo studio still hides it (and gets the big floor plane back). The playable desk plane and all collision are unchanged (`Workbench.HALF_X/HALF_Z`); the room never takes part in gameplay physics.
- Professional cutting mat (`Workshop.mat_texture_pro`): one unique 32 px/cm texture, muted green, 1 cm grid, half-cm ticks, 5 and 10 cm emphasis, white border with corner marks, 15-degree angle rays (45 highlighted) and protractor arcs, rubber speckle. Existing ruler numbers kept.
- Lighting: warm ambient, window fill (no shadows, cheap), the lamp spot with soft shadows; atmosphere presets `day` (default), `evening`, `rain` in `HobbyRoom.PRESETS` / `apply_preset()`. Nothing exposes the presets in a menu yet.
- Anisotropic filtering on the desktop wood; studio backdrop "Workshop" now matches the room's day lighting.

## Not done yet (remaining phases of the brief)
Audio manager (phase 4), UI/HUD redesign (5), tutorial (6), persistent collection (7), photography and community expansion (8), commissions (9), career ranks and workshop upgrades (10), economy and save integration (11). The `desk_lamp` slot is listed in the manifest but the game still uses `assets/props/lamp.glb` (marked `"wired": false`).

## Verified vs implemented
- Verified headless: `tests/room_test.gd` (slots placed, cabinet model slots, mesh count, presets, desk plane swap), smoke tests wolf and rhino.
- Looked at in software-rendered screenshots (`docs/media/room/`, `tests/room_shot.gd`): desk, wide room, mat. Not seen on real hardware, in the web build, or in the studio.
- Not verified: web performance (shadows are only the lamp spot, as before), lamp coverage of the mat, look of Meshy replacements (none exist yet; no credits were used).
