# Asset pipeline: Meshy -> Blender -> Godot

Originals live in `source/meshy/` (`rhino.glb`, `wolf.glb`; single mesh, 2048x2048 texture). Blender 5.x via `pip install bpy`.

## Cutting a kit (do it this way - it is the result of a quality audit)
- Rhino: `blender -b -P tools/blender/cut_rhino.py -- source/meshy/rhino.glb outdir tex.png tools/regions/rhino_head.json`
- Wolf:  `blender -b -P tools/blender/cut_wolf.py -- source/meshy/wolf.glb outdir tex.png`
(`tex.png` = the model's 2048 texture; the scripts produce `*_blockout.glb`, `*_parts_flat.glb`, `markers.json`, and a texture copy. Copy results to `assets/kits/<kit>/`, convert `markers.json` into `scripts/<kit>_markers.gd`, run `godot --headless --import`, then the smoke test.)
Wolf stickers: `tools/blender/stickers.py`.

Method (keep it): weld; assign whole welded components to parts by centroid regions; cut the fused watertight body with **exact Boolean INTERSECT** (never remesh); new cut faces take a neutral grey texel via a UV layer on the cutter; custom normals copied back with a DATA_TRANSFER modifier; pegs = UNION, holes = DIFFERENCE (`use_self=True`); pegs placed from real contact vertices between neighbouring parts; before export scale embedded images to 8x8 stubs (game uses the PNG); `export_vertex_color="NONE"`.
Head of the rhino is cut from **user-painted face labels** (Region Painter) using per-label Voronoi-cell cutters so parts overlap rather than leave gaps.

## Region Painter (`tools/region_painter/`)
three.js page to paint face groups on a model (brush / fill piece / fill patch / erase, undo, autosave) and export JSON `{groups, rle, check}`; face order = glTF primitive order. Run `make_models.sh`, serve the folder statically, open `index.html`. Feed the JSON to the cut script.

## Audit finding (why the rules exist)
Original GLB in Godot and Blender round-trip are pixel-identical. The earlier cutter (voxel remesh + decimate + vertex-colour baking) caused the blur. Current separation diff vs original: ~1.5/255. Evidence: `docs/audit/`, scripts in `tools/blender/archive/`.

## Adding a new kit - checklist
1. Meshy GLB into `source/meshy/`; check Meshy terms; update `CREDITS.md`.
2. Write a cut script from `cut_rhino.py` (part regions as boxes; paint regions for tricky fused areas).
3. Assets -> `assets/kits/<id>/` (`<id>_blockout.glb`, `<id>_parts_flat.glb`, `<id>_albedo.png` + import settings lossless/mipmaps like the others).
4. `scripts/<id>_markers.gd`, entry in `KitDefs` (price, followers, module fn, orders, paint steps, `stage_center`, `finish_dist`), add id to `IDS`.
5. Smoke test must PASS for the new kit; lab render vs original.
6. Mind the web size limit (HANDOFF.md).
