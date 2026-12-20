"""blender -b -P slabs.py -- : cut the untouched master's left arm at planar necks; report loops per slab (inspection stage)."""
import sys, os
HERE = os.path.dirname(os.path.abspath(__file__)); sys.path.insert(0, os.path.join(HERE, "..")); sys.path.insert(0, HERE)
import bpy, bmesh, numpy as np
import mlib as M
from mathutils import Vector
AX = np.array([0.30, -0.10, -0.67]); AX /= np.linalg.norm(AX)
CUTS = [0.19, 0.275, 0.36, 0.555, 0.625]          # shoulder | upper-arm armour | elbow | forearm | wrist cuff | hand (s along the arm axis)
def arm_bm():
    mo = M.load_master("nf05_eclipse"); me = mo.data
    z = np.load("build/p8/classes.npz"); arm = set(int(i) for i in z["arm"])
    bm = bmesh.new(); bm.from_mesh(me); bm.faces.ensure_lookup_table()
    bmesh.ops.delete(bm, geom=[f for f in bm.faces if f.index not in arm], context='FACES')
    bm.verts.ensure_lookup_table(); return mo, bm
def smin():
    d = np.load("build/fused/eclipse/mesh.npz"); arm = np.load("build/p8/classes.npz")["arm"]; return float((d["cen"][arm] @ AX).min())
def slab(bm, s0, s1):
    """copy of bm restricted to s0<=s<=s1 (planar cuts, boundary left open)"""
    b = bm.copy(); o = smin()
    for s, keep_hi in ((s0, True), (s1, False)):
        if s is None: continue
        geom = list(b.verts) + list(b.edges) + list(b.faces)
        bmesh.ops.bisect_plane(b, geom=geom, plane_co=Vector(AX * (s + o)), plane_no=Vector(AX), clear_inner=keep_hi, clear_outer=not keep_hi)
    return b
def loops(b):
    be = [e for e in b.edges if e.is_boundary]; seen = set(); n = 0; sizes = []
    vmap = {}
    for e in be:
        for v in e.verts: vmap.setdefault(v.index, []).append(e)
    for e in be:
        if e.index in seen: continue
        st = [e]; seen.add(e.index); k = 0
        while st:
            x = st.pop(); k += 1
            for v in x.verts:
                for y in vmap[v.index]:
                    if y.index not in seen: seen.add(y.index); st.append(y)
        n += 1; sizes.append(k)
    return n, sorted(sizes, reverse=True)[:6]
if __name__ == "__main__":
    mo, bm = arm_bm(); bmesh.ops.remove_doubles(bm, verts=list(bm.verts), dist=1e-6)
    print("ARM faces", len(bm.faces), "boundary edges", sum(e.is_boundary for e in bm.edges), "loops", loops(bm))
    edges = [None] + CUTS + [None]
    for i in range(len(edges) - 1):
        b = slab(bm, edges[i], edges[i + 1]); print("SLAB", i, edges[i], edges[i + 1], "faces", len(b.faces), "loops", loops(b)); b.free()
    if "--render" in sys.argv:
        import p8lib as L
        S = sys.argv[sys.argv.index("--render") + 1]; sc = L.setup(560); objs = []
        for i in range(len(edges) - 1):
            b = slab(bm, edges[i], edges[i + 1]); objs.append(L.make_obj(b, f"slab{i}")); b.free()
        for o in objs:
            for v in ("front", "back"): L.shoot([o], f"{S}/{o.name}_{v}.png", L.VIEWS[v])
