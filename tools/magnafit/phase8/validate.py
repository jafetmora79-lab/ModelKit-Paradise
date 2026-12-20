"""blender -b arm_bf.blend -P validate.py : mounting contact and unintended clipping between pieces (BVH overlap), plus plate-to-core pad contact"""
import bpy, pickle, bmesh
from mathutils import Vector
from mathutils.bvhtree import BVHTree
from mathutils.kdtree import KDTree
P = {o.name: o for o in bpy.data.objects if o.type == 'MESH' and o.name.startswith("Arm_L_")}
def bvh(o):
    bm = bmesh.new(); bm.from_mesh(o.data); bmesh.ops.triangulate(bm, faces=bm.faces); t = BVHTree.FromBMesh(bm); bm.free(); return t
B = {k: bvh(o) for k, o in P.items()}
pin = pickle.load(open("build/p8/plate_inner.pkl", "rb"))
core_of = {"Arm_L_UPPER_PURPLE": "Arm_L_UpperArm_Core", "Arm_L_UPPER_GOLD": "Arm_L_UpperArm_Core", "Arm_L_FOREARM_WHITE": "Arm_L_Forearm_Core", "Arm_L_FOREARM_PURPLE": "Arm_L_Forearm_Core"}
print("VALIDATE plate -> core contact (distance from plate inner skin to nearest core vertex)")
for pl, core in core_of.items():
    d = sorted(B[core].find_nearest(Vector(p))[3] for p, n in pin[pl]); near = sum(1 for x in d if x < 0.0008)
    print(f"  {pl:22s} -> {core:20s} nearest core surface to plate inner skin: min {d[0]*1000:.2f} mm, points within 0.8 mm: {near}")
print("VALIDATE core vertices inside plate solids (penetration depth)")
for pl, core in core_of.items():
    ds = []
    for v in P[core].data.vertices:
        loc, nrm, idx, dist = B[pl].find_nearest(v.co)
        if loc is not None and (v.co - loc).dot(nrm) < 0 and dist < 0.02: ds.append(dist)
    print(f"  {pl:22s} {len(ds)} of {len(P[core].data.vertices)} core verts inside, max depth {max(ds, default=0)*1000:.2f} mm")
print("VALIDATE unintended overlaps (triangle pairs) between pieces")
names = list(P)
for i, a in enumerate(names):
    for b in names[i + 1:]:
        n = len(B[a].overlap(B[b]))
        if n: print(f"  {a} x {b}: {n}")
print("VALIDATE done")
