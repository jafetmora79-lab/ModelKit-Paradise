"""blender -b -P probe.py : feasibility of planar cuts through the untouched Eclipse LEFT LEG (label 4). Read only.
For each candidate plane (perpendicular to the leg axis) report the cut loops: count, length, and whether they nest (hollow/annular sections)."""
import sys, os
HERE = os.path.dirname(os.path.abspath(__file__)); sys.path.insert(0, os.path.join(HERE, "..")); sys.path.insert(0, os.path.join(HERE, "..", "phase8"))
import bpy, bmesh, numpy as np
import mlib as M
from mathutils import Vector
AX = Vector((0.131, 0.065, -0.989)).normalized()
mo = M.load_master("nf05_eclipse"); me = mo.data; lab = np.load("build/fused/eclipse/labels.npy")
bm = bmesh.new(); bm.from_mesh(me); bm.faces.ensure_lookup_table()
bmesh.ops.delete(bm, geom=[f for f in bm.faces if lab[f.index] != 4], context='FACES'); bmesh.ops.remove_doubles(bm, verts=list(bm.verts), dist=1e-7)
def loops(b, edges):
    vm = {}
    for e in edges:
        for v in e.verts: vm.setdefault(v, []).append(e)
    seen = set(); out = []
    for e in edges:
        if e in seen: continue
        st = [e]; seen.add(e); lp = []
        while st:
            x = st.pop(); lp.append(x)
            for v in x.verts:
                for y in vm[v]:
                    if y not in seen: seen.add(y); st.append(y)
        out.append(lp)
    return out
print("PROBE leg faces", len(bm.faces), "verts", len(bm.verts))
bl = loops(bm, [e for e in bm.edges if e.is_boundary]); print("PROBE original boundary loops", len(bl), sorted([len(l) for l in bl], reverse=True)[:8])
nm = sum(1 for e in bm.edges if len(e.link_faces) > 2); print("PROBE non-manifold edges (>2 faces)", nm)
smin = min(v.co.dot(AX) for v in bm.verts)
for s in [0.56, 0.58, 0.60, 0.62, 0.64, 0.66, 0.68, 0.70, 0.74, 0.76, 0.96, 0.98, 1.00, 1.01, 1.03, 1.04, 1.05, 1.06]:
    b = bm.copy(); r = bmesh.ops.bisect_plane(b, geom=list(b.verts) + list(b.edges) + list(b.faces), plane_co=AX * (s + smin), plane_no=AX)
    cut_e = [e for e in r["geom_cut"] if isinstance(e, bmesh.types.BMEdge)]
    L = loops(b, cut_e); lens = sorted([len(l) for l in L], reverse=True)
    # nesting: signed area of each loop projected on the plane; count loops fully inside another loop's bbox
    print(f"PROBE s={s:.2f} loops={len(L)} lengths={lens[:6]}")
    b.free()
