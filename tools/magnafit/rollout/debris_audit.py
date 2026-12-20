"""Read-only debris audit of installed kits: blender -b -P debris_audit.py -- <out.json> <kit>...
Per kit lists components under 10 faces with their nearest-part gap (fraction of the model diagonal). Single-triangle + no contact = would be excluded by the exporter's debris rule; the rest is review-only."""
import sys, os, re, json
import bpy, numpy as np
from mathutils import Vector
from mathutils.bvhtree import BVHTree
out = sys.argv[sys.argv.index("--") + 1]; kits = sys.argv[sys.argv.index("--") + 2:]
REPO = os.path.abspath(os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "..", ".."))
res = {}
for kit in kits:
    kd = json.loads(open(os.path.join(REPO, "scripts", kit + "_kitdata.gd")).read().split('"""')[1])
    bpy.ops.wm.read_factory_settings(use_empty=True); bpy.ops.import_scene.gltf(filepath=os.path.join(REPO, "assets", "kits", kit, kit + "_blockout.glb"))
    P = {re.sub(r"\.\d+$", "", o.name): o for o in bpy.data.objects if o.type == 'MESH'}
    W = {n: ([o.matrix_world @ v.co for v in o.data.vertices], [tuple(t.vertices) for t in (o.data.calc_loop_triangles() or o.data.loop_triangles)]) for n, o in P.items() if n in kd["modules"]}
    allv = np.array([v[:] for n in W for v in W[n][0]]); D = float(np.linalg.norm(allv.max(0) - allv.min(0))); B = {n: BVHTree.FromPolygons(*W[n]) for n in W}; rows = []
    for n, o in P.items():
        if n not in W or len(o.data.polygons) >= 10: continue
        g = min([r[3] for m in W if m != n for q in W[n][0] for r in [B[m].find_nearest(q)] if r[3] is not None] or [9e9])
        rows.append(dict(part=n, module=kd["modules"][n], faces=len(o.data.polygons), gap_fraction=round(g / D, 4), verdict="WOULD_EXCLUDE (single triangle, no contact)" if len(o.data.polygons) <= 1 and g > 0.004 * D else "review only"))
    res[kit] = rows; print("DEBRIS_AUDIT", kit, rows)
json.dump(res, open(out, "w"), indent=1)
