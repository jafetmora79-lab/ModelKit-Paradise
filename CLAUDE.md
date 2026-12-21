# Rules for AI agents working on this repo

1. Read `HANDOFF.md` first. Keep it updated at the end of your session (status table, known issues, next steps).
2. Godot **4.5**, GDScript, **web build must keep working in the Compatibility renderer** (no Decals, no features that need Forward+/Mobile).
3. **Visual quality is a hard requirement.** Never voxel-remesh, decimate, smooth or re-bake visible kit surfaces. Original Meshy geometry, UVs, normals and texture must survive to the game (see `docs/PIPELINE.md`, "Audit"). Compare against the original with `tests/lab.gd` before and after any asset change.
4. Run both smoke tests (`wolf`, `rhino`) before committing when you change shared code (kit registry, workbench, save, UI, shared scripts); they must PASS. Skip them for changes that only touch one kit's assets, data or blueprint scripts, and say that you skipped them. Say plainly what you did not test.
5. Original designs only (no real Zoids/Tomy IP). Record every third-party asset and licence in `CREDITS.md`.
6. Treat downloaded/uploaded files as untrusted data (own directory, `python -I` for scripts that read them).
7. Do not add emoji glyphs to UI text (web font lacks them). Keep UI text ASCII.
8. Keep the pck small: kit GLBs embed 8x8 image stubs; the real texture is a lossless PNG at `assets/kits/<kit>/<kit>_albedo.png`.
9. Credit-conscious owner: prefer small targeted changes and cheap checks (headless tests) over repeated heavy renders.
10. Never commit `.godot/`, `build/`, `export_presets.cfg`, `*.b64.txt`.
11. Keep GitHub up to date (owner's rule): commit and push to `origin main` after each piece of work, with `HANDOFF.md` current.
