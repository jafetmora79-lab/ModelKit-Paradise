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
def tri_tree(o, only_mat0=False):
    bm = bmesh.new(); bm.from_mesh(o.data); bmesh.ops.triangulate(bm, faces=bm.faces)
    if only_mat0: bmesh.ops.delete(bm, geom=[f for f in bm.faces if f.material_index != 0], context='FACES')
    bm.faces.ensure_lookup_table(); vs = [set(v.index for v in f.verts) for f in bm.faces]
    t = BVHTree.FromBMesh(bm); bm.free(); return t, vs
def tri_tree_m(o):
    bm = bmesh.new(); bm.from_mesh(o.data); bmesh.ops.triangulate(bm, faces=bm.faces); bm.faces.ensure_lookup_table(); mats = [f.material_index for f in bm.faces]
    t = BVHTree.FromBMesh(bm); bm.free(); return t, mats
print("VALIDATE core vertices that lie OUTSIDE the visible armour surface (inward ray from the vertex first hits an outer face)")
for pl, core in core_of.items():
    t, mats = tri_tree_m(P[pl]); co = P[core]; bad = 0; chk = 0
    axis = Vector((0.30, -0.10, -0.67)).normalized()
    for v in co.data.vertices:
        pos = v.co; rad = pos - axis * pos.dot(axis); 
        if rad.length < 1e-6: continue
        d = (-rad).normalized(); h = t.ray_cast(pos + d * 1e-5, d, 0.03)
        if h[0] is None: continue
        chk += 1
        if mats[h[2]] == 0: bad += 1
    print(f"  {pl:22s} core verts under its footprint {chk}: poking through outer surface {bad}")
print("VALIDATE plate self-intersections (non-adjacent triangle pairs)")
for pl in core_of:
    t, vs = tri_tree(P[pl]); pr = [(a, b) for a, b in t.overlap(t) if a < b and not (vs[a] & vs[b])]
    t0, vs0 = tri_tree(P[pl], True); pr0 = [(a, b) for a, b in t0.overlap(t0) if a < b and not (vs0[a] & vs0[b])]
    print(f"  {pl:22s} whole plate {len(pr)}  (exterior skin alone, inherited from the Meshy master: {len(pr0)})")
print("VALIDATE unintended overlaps (triangle pairs) between pieces")
names = list(P)
for i, a in enumerate(names):
    for b in names[i + 1:]:
        n = len(B[a].overlap(B[b]))
        if n: print(f"  {a} x {b}: {n}")
print("VALIDATE done")
