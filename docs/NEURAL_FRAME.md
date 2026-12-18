# NEURAL FRAME pipeline (humanoid Meshy mechas -> 55-70 piece kits)

Sources: `source/meshy/nf01_phantom.glb` (Black/Tan), `nf02_ravager` (Red/White), `nf03_bastion` (Yellow/Grey),
`nf04_velocity` (Blue/White), `nf05_eclipse` (Purple/White). One welded watertight mesh each, A-pose, 1.9 units, one material.
Per-kit settings: `tools/mecha/kits/<kit>.json` (joint heights, target piece count, params, corrections).

Stages (one script each; Blender 5.2 `blender -b -P <script> -- args`, or `python -I <script> args` with pip `bpy`):
1. `tools/mecha/nf_analyze.py <glb> work/mecha/<kit>` - per source triangle: albedo colour (5 texel samples), normal-map
   relief, welded topology; a ~20k COLLAPSE-decimated proxy used ONLY for analysis; full-face -> proxy-face map. ~6 s.
2. `tools/mecha/nf_segment.py work/mecha/<kit> tools/mecha/kits/<kit>.json` (plain numpy, no scipy) - ~80 s:
   colour classes (k-means = plastic colours) -> skeleton (auto, overridden by `joints` *_z heights read off a side render:
   knee/ankle = the joint balls) -> modules by joint planes (armor colour panels crossing a joint go whole to the majority
   side) -> colour panels per module, specks/slivers merged by longest border, oversized panels split by the cheapest plane
   (cost low on creases, concave grooves, normal-map lines, colour changes) -> right half mirrored onto the left ->
   piece count into `target` -> corrections -> transfer to full density (module + colour scoring, plane-fitted borders for
   same-colour splits, crease-aware label diffusion, one connected region per label, specks merged).
   `--modules-only` writes just the 15 modules (check joints with `nf_review.py ... --joints`).
   Out: `labels_full.npy` (one int per source triangle, glTF order), `parts.json`, `parts.md`, `skeleton.json`.
3. `tools/mecha/nf_review.py <glb> work/mecha/<kit> <out.png> [px]` - numbered colour sheet front/back/right/left (Workbench).

Corrections (`corrections` list in the kit json, piece numbers as on the LAST sheet, applied in order):
`{"merge": [a, b, c]}` (b, c join a), `{"move": b, "to": a}`, `{"split": n}` (cheapest plane) or
`{"split": n, "axis": "x|y|z", "at": 0.5}`, `{"rename": n, "name": "..."}`. Numbers are recomputed after corrections.
Params: `min_frac` (min piece area / average, 0.30), `max_frac` (2.1), `sliver` (compactness, 0.10), `diffuse` (24),
`crease_rad` (0.25), `module_min` ({"head": 0.25}), `module_min_pieces` ({"head": 3}).

4. `tools/mecha/nf_cut.py <glb> work/mecha/<kit> work/mecha/<kit>/cut` - ~3 min (first run +2 min for the voxel field, cached
   in `field_cache.npz`). Welds the source into one watertight solid (original polygons/UVs untouched), builds one cutter per
   piece = Voronoi cell of its labelled faces from the field f_k = d(nearest face not k) - d(nearest face k) on an 8 mm grid
   (top-3 labels per voxel, so neighbours share the same zero wall, which meets the surface on the label border), meshed by a
   numpy surface-nets mesher (2x2x2 diagonal-contact blocks filled first so cutters are manifold), Taubin-smoothed, grown by
   0.6 mm so neighbours overlap instead of leaving gaps. piece = solid INTERSECT cell (EXACT; retry with a cleaned cutter if the
   result is too small). Cut faces = one neutral grey texel; original faces get the source corner normals back (barycentric),
   cut faces get smooth cap-only normals. Out: `pieces.blend` (packed texture), `cut_report.json`.
5. `tools/mecha/nf_explode.py <pieces.blend> <glb> <out.png> [px] [explode]` - textured exploded view front/back/right.

6. `tools/mecha/nf_compare.py <pieces.blend> <glb> <out.png> [px] [--sanity]` - check (c): original vs reassembled pieces, same
   cameras/light/texture, rows original / assembled / difference x4; per-view stats in <out>.json. `--sanity` moves the largest
   piece 1 cm and must show a clear difference (self-test of the check). Workbench ignores normal maps.

Not done yet: pegs/holes, sprue layout, KitDefs, humanoid joints for Articulation, Windows zip.
