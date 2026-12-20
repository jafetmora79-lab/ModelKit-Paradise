"""Pairwise minimum distance between every two parts of a kit (symmetric), written as JSON {"a|b": distance} for pairs closer than 0.5.
blender -b -P contact_matrix.py -- <kit blockout.glb> <out.json>"""
import bpy, bmesh, sys, json
from mathutils.bvhtree import BVHTree
glb, out = sys.argv[-2], sys.argv[-1]
bpy.ops.wm.read_factory_settings(use_empty=True); bpy.ops.import_scene.gltf(filepath=glb); P = {}
for o in bpy.data.objects:
    if o.type == "MESH":
        bm = bmesh.new(); bm.from_mesh(o.data); bm.transform(o.matrix_world); P[o.name] = (BVHTree.FromBMesh(bm), [v.co.copy() for v in bm.verts]); bm.free()
names = sorted(P); res = {}
for i, a in enumerate(names):
    for b in names[i + 1:]:
        d = min([r[3] for v in P[a][1][::2] for r in (P[b][0].find_nearest(v),) if r[3] is not None] + [r[3] for v in P[b][1][::2] for r in (P[a][0].find_nearest(v),) if r[3] is not None] or [9])
        if d < 0.5: res[a + "|" + b] = round(d, 4)
json.dump(res, open(out, "w")); print("MATRIX", len(names), "parts", len(res), "close pairs")
