"""blender -b -P probe_all.py : loop counts of planar cuts per module of the untouched Eclipse master (label-restricted), plus whole-master boundary check. Read only."""
import sys, os
HERE = os.path.dirname(os.path.abspath(__file__)); sys.path.insert(0, os.path.join(HERE, "..")); sys.path.insert(0, os.path.join(HERE, "..", "phase8"))
import bpy, bmesh, numpy as np
import mlib as M
from mathutils import Vector
mo = M.load_master("nf05_eclipse"); me = mo.data; lab = np.load("build/fused/eclipse/labels.npy")
full = bmesh.new(); full.from_mesh(me); full.faces.ensure_lookup_table()
print("PROBE whole master faces", len(full.faces), "boundary edges", sum(e.is_boundary for e in full.edges), "nonmanifold", sum(len(e.link_faces) > 2 for e in full.edges))
def loops(edges):
    vm = {}
    for e in edges:
        for v in e.verts: vm.setdefault(v, []).append(e)
    seen = set(); out = []
    for e in edges:
        if e in seen: continue
        st = [e]; seen.add(e); n = 0
        while st:
            x = st.pop(); n += 1
            for v in x.verts:
                for y in vm[v]:
                    if y not in seen: seen.add(y); st.append(y)
        out.append(n)
    return sorted(out, reverse=True)
def sub(label):
    b = full.copy(); b.faces.ensure_lookup_table(); bmesh.ops.delete(b, geom=[f for f in b.faces if lab[f.index] != label], context='FACES'); return b
mods = {"ArmL": (0, Vector((0.30, -0.10, -0.67)).normalized(), np.arange(0.0, 0.88, 0.02)), "Torso": (2, Vector((0, 0, -1)), np.arange(0.0, 0.70, 0.02)), "Head": (3, Vector((0, 0, -1)), np.arange(0.0, 0.30, 0.02))}
for nm, (l, ax, grid) in mods.items():
    b = sub(l); smin = min(v.co.dot(ax) for v in b.verts); row = []
    for s in grid:
        c = b.copy(); r = bmesh.ops.bisect_plane(c, geom=list(c.verts) + list(c.edges) + list(c.faces), plane_co=ax * (s + smin), plane_no=ax)
        L = loops([e for e in r["geom_cut"] if isinstance(e, bmesh.types.BMEdge)]); row.append((round(float(s), 2), len(L), L[0] if L else 0)); c.free()
    print("PROBE", nm, "smin", round(smin, 3), " ".join(f"{s}:{n}/{p}" for s, n, p in row))
