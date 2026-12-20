"""blender -b -P leg_cuts.py -- <outdir>
Cut-only manufacture of the untouched Eclipse LEFT LEG: planar cuts perpendicular to the leg axis through the original fused shell (shared boundaries),
every new cut surface closed with a flat neutral-plastic cap (the only new geometry), original exterior faces/UVs/texture untouched, shading normals transferred from the master."""
import sys, os
HERE = os.path.dirname(os.path.abspath(__file__)); sys.path.insert(0, os.path.join(HERE, "..")); sys.path.insert(0, os.path.join(HERE, "..", "phase8"))
import bpy, bmesh, numpy as np, json
import mlib as M, p8lib as L
from mathutils import Vector
from mathutils.bvhtree import BVHTree
out = sys.argv[sys.argv.index("--") + 1]; os.makedirs(out, exist_ok=True)
AX = Vector((0.131, 0.065, -0.989)).normalized()
CUTS = [0.40, 0.68, 0.86, 1.03]; NAMES = ["Leg_L_1_Thigh", "Leg_L_2_Knee", "Leg_L_3_Shin", "Leg_L_4_Ankle", "Leg_L_5_Foot"]
mo = M.load_master("nf05_eclipse"); me = mo.data; lab = np.load("build/fused/eclipse/labels.npy")
bm = bmesh.new(); bm.from_mesh(me); bm.faces.ensure_lookup_table()
bmesh.ops.delete(bm, geom=[f for f in bm.faces if lab[f.index] != 4], context='FACES'); bmesh.ops.remove_doubles(bm, verts=list(bm.verts), dist=1e-7)
smin = min(v.co.dot(AXV) for v in bm.verts) if (AXV := AX) else 0
orig_area = sum(f.calc_area() for f in bm.faces); orig_faces = len(bm.faces)
ref = bm.copy(); bmesh.ops.triangulate(ref, faces=ref.faces); ref_tree = BVHTree.FromBMesh(ref)
# original leg object (reference, untouched copy of the faces)
o_orig = L.make_obj(bm.copy(), "ORIG_LEG")
# 1. planar cuts (all planes through the whole shell, so neighbours share exactly the same cut vertices)
for s in CUTS:
    bmesh.ops.bisect_plane(bm, geom=list(bm.verts) + list(bm.edges) + list(bm.faces), plane_co=AX * (s + smin), plane_no=AX)
bm.faces.ensure_lookup_table()
def piece_of(f):
    s = f.calc_center_median().dot(AX) - smin
    return sum(s > c for c in CUTS)
planes = [AX * (s + smin) for s in CUTS]
report = {}; objs = []
for k, nm in enumerate(NAMES):
    b = bm.copy(); b.faces.ensure_lookup_table()
    bmesh.ops.delete(b, geom=[f for f in b.faces if piece_of(f) != k], context='FACES')
    loose = [v for v in b.verts if not v.link_faces]
    if loose: bmesh.ops.delete(b, geom=loose, context='VERTS')
    for f in b.faces: f.material_index = 0
    ext_faces = len(b.faces); ext_area = sum(f.calc_area() for f in b.faces)
    be = [e for e in b.edges if e.is_boundary]
    # group boundary edges: on a cut plane (new cut) or the original hip boundary
    caps = 0; cap_area = 0.0
    def on_plane(e, c): return all(abs((v.co - c).dot(AX)) < 1e-6 for v in e.verts)
    groups = {}
    for e in be:
        key = next((i for i, c in enumerate(planes) if on_plane(e, c)), "hip")
        groups.setdefault(key, []).append(e)
    for key, edges in groups.items():
        if key == "hip":   # the original, non-planar leg/torso boundary: close with a fan from its centroid (a cone cap), the loop is star-shaped
            nxt = {}
            for e in edges:
                f0 = e.link_faces[0]; l = [l for l in f0.loops if l.edge is e][0]; nxt.setdefault(l.link_loop_next.vert, []).append(l.vert)   # directed against the face winding
            used = set(); fs = []
            for v0 in list(nxt):
                while any((v0, w) not in used for w in nxt[v0]):
                    w = next(w for w in nxt[v0] if (v0, w) not in used); cyc = [v0]; cur, nx = v0, w
                    while True:
                        used.add((cur, nx)); cyc.append(nx); cur = nx
                        if cur is v0: break
                        cand = [x for x in nxt.get(cur, []) if (cur, x) not in used]
                        if not cand: break
                        nx = cand[0]
                    cyc = cyc[:-1] if cyc[-1] is v0 else cyc
                    if len(cyc) < 3: continue
                    cv = b.verts.new(sum((v.co for v in cyc), Vector()) / len(cyc))
                    for i in range(len(cyc)): fs.append(b.faces.new((cyc[i], cyc[(i + 1) % len(cyc)], cv)))
        else:
            r = bmesh.ops.triangle_fill(b, use_beauty=True, use_dissolve=False, edges=edges)
            fs = [g for g in r["geom"] if isinstance(g, bmesh.types.BMFace)]
        for f in fs: f.material_index = 1
        caps += len(fs); cap_area += sum(f.calc_area() for f in fs)
    bmesh.ops.recalc_face_normals(b, faces=list(b.faces))
    closed = all(not e.is_boundary for e in b.edges); manif = all(len(e.link_faces) == 2 for e in b.edges)
    report[nm] = dict(exterior_faces=ext_faces, exterior_area=round(ext_area, 5), cap_faces=caps, cap_area=round(cap_area, 5), closed=closed, manifold=manif, cap_groups={str(k): len(v) for k, v in groups.items()})
    o = L.make_obj(b, nm); objs.append(o); b.free()
    for p in o.data.polygons: p.use_smooth = p.material_index == 0
# 2. exterior numeric check against the original
tot_area = sum(v["exterior_area"] for v in report.values()); print("CUTS exterior area original", round(orig_area, 5), "pieces", round(tot_area, 5), "ratio", round(tot_area / orig_area, 8))
mx = 0.0
for o in objs:
    for p in o.data.polygons:
        if p.material_index != 0: continue
        c = Vector(p.center); loc, nrm, idx, d = ref_tree.find_nearest(c); mx = max(mx, d)
print("CUTS max distance of any piece exterior face centre to the original surface", mx)
json.dump(dict(cuts=CUTS, pieces=report, area_ratio=tot_area / orig_area, max_dev=mx), open(os.path.join(out, "report.json"), "w"), indent=1)
for k, v in report.items(): print("CUTS", k, v)
bpy.ops.wm.save_as_mainfile(filepath=os.path.abspath(os.path.join(out, "leg_cuts_raw.blend")))
