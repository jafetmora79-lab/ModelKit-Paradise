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

7. `tools/mecha/nf_connect.py <pieces.blend> <glb> work/mecha/<kit> work/mecha/<kit>/conn` (~1 min) - part tree + connectors.
   Names `Torso_Armour_2`, `Arm_R_Upper_Frame_1`, `Arm_R_Hand` (cream/tan panels = Armour, the rest = Frame). Tree: each module
   joins its parent module (pelvis <- chest <- head/upper arm <- forearm <- hand; pelvis <- thigh <- shin <- foot) through the
   biggest FRAME-to-frame contact (armour-armour contact counts x0.25): that joint gets an AXLE (round pin, the articulation
   joint). Inside a module a max-contact spanning tree from that entry piece; those joints get T-PINS (T cross-section: stem +
   bar, so a plate fits one way and cannot turn), two where the contact patch is wide (>= 10 mm clearance from its rim), else one,
   else a round peg, else a small key. Contact patch = cap faces of the child lying on the parent (normals opposed, < 2.2 mm).
   Axis = local patch normal; room check (tools/dino/cut.py rules): wall >= max(3.2 mm, 0.22 r) round the socket and below its
   floor inside the parent, pin root inside the child; CLEAR 0.8 mm; chamfered pin tip and socket mouth. Right side first, the left
   tries the mirrored connector first. Every Boolean is CHECKED (stays manifold, volume changes by about the tool volume) with
   EXACT -> EXACT self -> MANIFOLD fallbacks; a connector is all-or-nothing on both parts. Out: `parts.blend`, `parts.glb`,
   `report.json` (dino format: modules, joints[peg: point, axis, radius, depth, shape, spin, count, second], parts, checks).
   `nf_closeup.py <conn_dir> <glb> <out.png> <child>...` renders a child's pins and its parent's sockets.
   A T-pin joint that finds no room is retried on the child's other contacts (>= 5 cm2, same module, outside its own subtree),
   biggest first. If that fails too, fix it at segmentation (merge the piece, see the kit .json corrections).
8. `tools/mecha/nf_order.py work/mecha/<kit>/conn` - assembly order (runs tools/dino/order.py: take apart one connector at a time).
9. `python -I tools/mecha/nf_export.py work/mecha/<kit>/conn <glb> <id>` (system python with PIL) - game files: `assets/kits/<id>/`
   (blockout + flat GLBs with 8x8 stub image, albedo PNG), `scripts/<id>_kitdata.gd` (runners A-F by module, numbers in build
   order, steps naming T-pin / two T-pins / axle joint / round peg, markers with type tpin/axle/peg), humanoid articulation
   (14 joints pivoted on skeleton.json: waist, neck, shoulder/elbow/wrist, hip/knee/ankle; side axes mirrored so positive = same
   movement both sides) into `tools/mecha/kits/<id>_articulation.json` and `scripts/articulation_data.gd`
   (`gen_articulation.py` re-merges those files when it regenerates). Game space: faces -z, feet on y = 0, scale 2.6.
   Then add the id to `KitDefs.IDS`, `KitDefs.MECHAS` and `pipeline_data`, plus `<id>_module()`.
10. Checks: smoke_test <id>, articulation_test <id>, `tests/bench_shot.gd` (windowed, isolated copy: bench, presets, and
   kit-vs-original with the same camera). Windows: `tools/export_presets.windows.cfg` + the 4.5 windows_release template.
