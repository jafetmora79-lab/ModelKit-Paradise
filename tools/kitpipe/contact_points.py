"""Closest points between listed part pairs. blender -b -P contact_points.py -- <kit blockout.glb> <pairs.json [[a,b],...]> <out.json {"a|b": {"p": [...], "d": [...], "gap": g}}>"""
import bpy, bmesh, sys, json
from mathutils.bvhtree import BVHTree
glb, pj, out = sys.argv[-3:]
bpy.ops.wm.read_factory_settings(use_empty=True); bpy.ops.import_scene.gltf(filepath=glb); P = {}
for o in bpy.data.objects:
    if o.type == "MESH":
        bm = bmesh.new(); bm.from_mesh(o.data); bm.transform(o.matrix_world); P[o.name] = (BVHTree.FromBMesh(bm), [v.co.copy() for v in bm.verts]); bm.free()
res = {}
for a, b in json.load(open(pj)):
    best = None
    for v in P[a][1]:
        r = P[b][0].find_nearest(v)
        if r[0] is not None and (best is None or r[3] < best[0]): best = (r[3], v, r[0], r[1])
    g, va, pb, nb = best; mid = (va + pb) / 2; d = (pb - va) if g > 1e-5 else -nb
    d = d.normalized() if d.length > 1e-9 else -nb; res[a + "|" + b] = {"p": [round(x, 4) for x in mid], "d": [round(x, 4) for x in d], "gap": round(g, 4)}
json.dump(res, open(out, "w")); print("POINTS", len(res))
