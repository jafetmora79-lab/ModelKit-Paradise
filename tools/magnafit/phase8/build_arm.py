"""blender -b -P build_arm.py -- <out.blend>
Phase 8 pilot: manufacture the Eclipse left arm from the untouched master as functional pieces.
Plates keep the original exterior faces (UV + normals) and gain an inward shell; cores keep original surface with recessed pockets under the plates."""
import sys, os
HERE = os.path.dirname(os.path.abspath(__file__)); sys.path.insert(0, os.path.join(HERE, "..")); sys.path.insert(0, HERE)
import bpy, bmesh, numpy as np, json, math
import mlib as M, p8lib as L
import slabs as SL
CUTS = [0.205, 0.285, 0.36, 0.555, 0.645]
from mathutils import Vector
T = 0.0075; GAP = 0.0012
out = sys.argv[sys.argv.index("--") + 1]
mo, bm = None, None
mo = M.load_master("nf05_eclipse"); me = mo.data
_z = np.load('build/p8/plate_labels.npz', allow_pickle=True); arm_ids, lab = _z['arm'], _z['lab']; lab_by_fid = {int(f): lab[i] for i, f in enumerate(arm_ids)}
bm = bmesh.new(); bm.from_mesh(me); bm.faces.ensure_lookup_table(); fl = bm.faces.layers.int.new("fid")
for f in bm.faces: f[fl] = f.index
keep = set(int(i) for i in arm_ids); bmesh.ops.delete(bm, geom=[f for f in bm.faces if f.index not in keep], context='FACES')
bmesh.ops.remove_doubles(bm, verts=list(bm.verts), dist=1e-6)
EDGES = [None] + CUTS + [None]; OFF = SL.smin(); AXV = Vector(L.AX)
SL_NAMES = ["SHOULDER", "UPPER", "ELBOW", "FOREARM", "CUFF", "HAND"]
def cut(s0, s1):
    b = bm.copy()
    for s, hi in ((s0, True), (s1, False)):
        if s is None: continue
        geom = list(b.verts) + list(b.edges) + list(b.faces)
        bmesh.ops.bisect_plane(b, geom=geom, plane_co=Vector(L.AX * (s + OFF)), plane_no=AXV, clear_inner=hi, clear_outer=not hi)
    bmesh.ops.triangulate(b, faces=list(b.faces)); return b
def islands(b, min_frac=0.04):
    seen = set(); comps = []
    for f in b.faces:
        if f.index in seen: continue
        st = [f]; seen.add(f.index); c = []
        while st:
            x = st.pop(); c.append(x)
            for e in x.edges:
                for y in e.link_faces:
                    if y.index not in seen: seen.add(y.index); st.append(y)
        comps.append(c)
    big = max(sum(f.calc_area() for f in c) for c in comps); drop = [f for c in comps if sum(f.calc_area() for f in c) < min_frac * big for f in c]
    if drop: bmesh.ops.delete(b, geom=drop, context='FACES')
ALLOWED = {"SHOULDER": set(), "UPPER": {"UPPER_PURPLE", "UPPER_GOLD"}, "ELBOW": set(), "FOREARM": {"FOREARM_WHITE", "FOREARM_PURPLE"}, "CUFF": {"CUFF"}, "HAND": set()}
CUR = [""]
def refine(faces, k=3):
    S = set(faces); orig = set(S)
    def nb(f): return [g for e in f.edges for g in e.link_faces if g is not f]
    for _ in range(k): S = {f for f in S if all(g in S for g in nb(f))}
    for _ in range(k): S = S | {g for f in S for g in nb(f) if g in orig}
    for _ in range(2):
        S |= {f for f in orig if f not in S and sum(g in S for g in nb(f)) >= 2}
    # drop small leftover islands
    seen = set(); keep = set(); comps = []
    for f in S:
        if f in seen: continue
        st = [f]; seen.add(f); c = []
        while st:
            x = st.pop(); c.append(x)
            for g in nb(x):
                if g in S and g not in seen: seen.add(g); st.append(g)
        comps.append(c)
    if comps:
        big = max(sum(f.calc_area() for f in c) for c in comps)
        for c in comps:
            if sum(f.calc_area() for f in c) > 0.15 * big: keep.update(c)
    return keep
def fid_label(f, fl_):
    l = str(lab_by_fid.get(f[fl_], "")); return l if l in ALLOWED[CUR[0]] else ""
def bound_loops(b):
    be = [e for e in b.edges if e.is_boundary]; vm = {}
    for e in be:
        for v in e.verts: vm.setdefault(v, []).append(e)
    seen = set(); loops = []
    for e in be:
        if e in seen: continue
        lp = []; st = [e]; seen.add(e)
        while st:
            x = st.pop(); lp.append(x)
            for v in x.verts:
                for y in vm[v]:
                    if y not in seen: seen.add(y); st.append(y)
        loops.append(lp)
    return loops
def peel(b, passes=10, ang=16.0):
    """remove sliver and ear faces on the open rim (cut artefacts), repeatedly"""
    lim = math.radians(ang)
    for _ in range(passes):
        bad = []
        for f in b.faces:
            nbe = sum(e.is_boundary for e in f.edges)
            if nbe == 0: continue
            mn = min(l.calc_angle() for l in f.loops)
            if nbe >= 2 or mn < lim: bad.append(f)
        if not bad: break
        bmesh.ops.delete(b, geom=bad, context='FACES')
        loose = [v for v in b.verts if not v.link_faces]
        if loose: bmesh.ops.delete(b, geom=loose, context='VERTS')
def erode_rim(b, n):
    for _ in range(n):
        bv = {v for v in b.verts if v.is_boundary}
        bad = [f for f in b.faces if any(v in bv for v in f.verts)]
        bmesh.ops.delete(b, geom=bad, context='FACES')
        loose = [v for v in b.verts if not v.link_faces]
        if loose: bmesh.ops.delete(b, geom=loose, context='VERTS')
def snap_planes(b, k, thr=0.012):
    for kk in (k - 1, k):
        if kk < 0 or kk >= len(CUTS): continue
        co = Vector(L.AX * (CUTS[kk] + OFF))
        for v in b.verts:
            if v.is_boundary:
                d = (v.co - co).dot(AXV)
                if abs(d) < thr: v.co -= AXV * d
def smooth_boundary(b, iters=6):
    for _ in range(iters):
        nv = {}
        for v in b.verts:
            bn = [e.other_vert(v) for e in v.link_edges if e.is_boundary]
            if len(bn) == 2: nv[v] = (bn[0].co + bn[1].co) * 0.5
        for v, p in nv.items(): v.co = v.co.lerp(p, 0.5)
def cap_holes(b, mat=2):
    be = [e for e in b.edges if e.is_boundary]
    if not be: return []
    r = bmesh.ops.holes_fill(b, edges=be, sides=4000); fs = r["faces"]
    for f in fs: f.material_index = mat
    t = bmesh.ops.triangulate(b, faces=fs, quad_method='BEAUTY', ngon_method='BEAUTY'); 
    for f in t["faces"]: f.material_index = mat
    return fs
def loft_core(b, s0, s1, name, shrink_fn, n=14, seg=36, expo=3.2):
    """NEW procedural housing: rounded-square loft whose section follows the extents of the original slab (so it sits under the plates)"""
    u = Vector((1, 0, 0)); u = (u - AXV * u.dot(AXV)).normalized(); v = AXV.cross(u).normalized()
    pts = np.array([[(x.co).dot(AXV) - OFF, x.co.dot(u), x.co.dot(v)] for x in b.verts]); rows = []
    sl = np.linspace(s0, s1, n + 1); h = (s1 - s0) / n * 1.2
    ang = np.arctan2(pts[:, 2], pts[:, 1])
    RAD = np.zeros((n + 1, seg)); CS = np.zeros((n + 1, 2))
    for i, si in enumerate(sl):
        m = np.abs(pts[:, 0] - si) < h
        if m.sum() < 8: m = np.abs(pts[:, 0] - si) < h * 3
        q = pts[m]; c = (np.percentile(q[:, 1:], 5, axis=0) + np.percentile(q[:, 1:], 95, axis=0)) / 2; CS[i] = c
        rel = q[:, 1:] - c; r = np.hypot(rel[:, 0], rel[:, 1]); th = np.arctan2(rel[:, 1], rel[:, 0])
        for j in range(seg):
            t = 2 * math.pi * j / seg; dth = np.abs((th - t + math.pi) % (2 * math.pi) - math.pi); w = dth < math.radians(9)
            RAD[i, j] = np.percentile(r[w], 85) if w.sum() > 2 else (RAD[i, j - 1] if j else r.mean())
    for _ in range(3):
        RAD = 0.25 * np.roll(RAD, 1, 1) + 0.5 * RAD + 0.25 * np.roll(RAD, -1, 1)
        RAD[1:-1] = 0.25 * RAD[:-2] + 0.5 * RAD[1:-1] + 0.25 * RAD[2:]; CS[1:-1] = 0.25 * CS[:-2] + 0.5 * CS[1:-1] + 0.25 * CS[2:]
    nb = bmesh.new(); ring = []
    for i, si in enumerate(sl):
        sf = shrink_fn(si); r = []
        for j in range(seg):
            t = 2 * math.pi * j / seg
            x = CS[i][0] + RAD[i, j] * sf * math.cos(t); y = CS[i][1] + RAD[i, j] * sf * math.sin(t)
            r.append(nb.verts.new(AXV * (si + OFF) + u * x + v * y))
        ring.append(r)
    for i in range(n):
        for j in range(seg): nb.faces.new((ring[i][j], ring[i][(j + 1) % seg], ring[i + 1][(j + 1) % seg], ring[i + 1][j]))
    for r, rev in ((ring[0], True), (ring[-1], False)):
        f = nb.faces.new(r[::-1] if rev else r)
    nb.normal_update(); bmesh.ops.recalc_face_normals(nb, faces=list(nb.faces))
    for f in nb.faces: f.material_index = 2
    return nb
def new_obj(b, name): 
    b.normal_update(); o = L.make_obj(b, name); return o
pieces = {}
def solidify_plate(b, name):
    o = new_obj(b, name); m = o.modifiers.new("s", 'SOLIDIFY'); m.thickness = T; m.offset = -1; m.use_even_offset = False; m.thickness_clamp = 1.0; m.use_rim = True
    m.material_offset = 1; m.material_offset_rim = 1
    bpy.context.view_layer.objects.active = o; bpy.ops.object.modifier_apply(modifier="s"); return o
stats = {}
for k, nm in enumerate(SL_NAMES):
    CUR[0] = nm; b = cut(EDGES[k], EDGES[k + 1]); islands(b); f_l = b.faces.layers.int["fid"]
    b.normal_update()
    labs = sorted(set(fid_label(f, f_l) for f in b.faces) - {""}); print("SLAB", nm, "faces", len(b.faces), "plates", labs)
    # --- plates
    for pl in labs:
        bp = b.copy(); fl2 = bp.faces.layers.int["fid"]
        S = refine([f for f in bp.faces if fid_label(f, fl2) == pl], 3)
        bmesh.ops.delete(bp, geom=[f for f in bp.faces if f not in S], context='FACES'); islands(bp, 0.05)
        peel(bp); islands(bp, 0.05); smooth_boundary(bp, 14)
        o = solidify_plate(bp, "Arm_L_" + pl); pieces[o.name] = o; stats[o.name] = {"exterior_faces": len(bp.faces)}; bp.free()
    # --- core / body
    c = b.copy(); fl3 = c.faces.layers.int["fid"]; peel(c, 8); islands(c, 0.04); c.normal_update()
    inP = {f: False for f in c.faces}
    for pl in labs:
        for f in refine([f for f in c.faces if fid_label(f, fl3) == pl], 3): inP[f] = True
    w = {v: (1.0 if v.link_faces and all(inP[f] for f in v.link_faces) else 0.0) for v in c.verts}
    touch = {v: any(inP[f] for f in v.link_faces) for v in c.verts}
    for _ in range(3):
        w2 = {}
        for v in c.verts:
            nbv = [e.other_vert(v) for e in v.link_edges]; w2[v] = (w[v] + sum(w[x] for x in nbv)) / (1 + len(nbv)) if touch[v] else 0.0
        w = w2
    mx = max(w.values()) if w else 1.0
    if mx > 0: w = {v: min(1.0, w[v] / 0.8) for v in w}
    D = T + GAP
    nrm = {v: v.normal.copy() for v in c.verts}
    for v in c.verts:
        if w[v] > 0: v.co -= nrm[v] * D * w[v]
    for f in c.faces:
        if inP[f] or all(w[v] > 0.3 for v in f.verts): f.material_index = 2
    if nm != "HAND" or True: cap_holes(c, 2)
    if nm in ("UPPER", "FOREARM", "ELBOW"):
        s0, s1 = EDGES[k], EDGES[k + 1]
        sh = {"UPPER": (lambda si: 0.80), "FOREARM": (lambda si: 0.78), "ELBOW": (lambda si: 0.97)}[nm]
        nb = loft_core(b, s0, s1, nm, sh); o = new_obj(nb, {"UPPER": "Arm_L_UpperArm_Core", "FOREARM": "Arm_L_Forearm_Core", "ELBOW": "Arm_L_Elbow_Joint"}[nm]); pieces[o.name] = o; stats[o.name] = {"faces": len(o.data.polygons)}; nb.free(); c.free(); b.free(); continue
    name = {"SHOULDER": "Arm_L_Shoulder_Assembly", "ELBOW": "Arm_L_Elbow_Joint", "FOREARM": "Arm_L_Forearm_Core", "CUFF": None, "HAND": "Arm_L_Hand"}[nm]
    if name and not (nm == "CUFF"):
        if nm == "HAND":
            ctr = Vector(L.AX * (CUTS[-1] + OFF)); bl = [v for v in c.verts if abs((v.co - ctr).dot(AXV)) < 1e-4]
            cen = sum((v.co for v in bl), Vector()) / max(len(bl), 1); rad = float(np.mean([((v.co - cen) - AXV * (v.co - cen).dot(AXV)).length for v in bl])) * 0.8
            r = bmesh.ops.create_cone(c, cap_ends=True, cap_tris=False, segments=32, radius1=rad, radius2=rad, depth=0.09, matrix=__import__("mathutils").Matrix.Translation(cen - AXV * 0.045) @ AXV.to_track_quat('Z', 'Y').to_matrix().to_4x4())
            for f in {f for v in r["verts"] for f in v.link_faces}: f.material_index = 2
            sm = [e for e in {e for v in r["verts"] for e in v.link_edges} if abs((e.verts[0].co - cen).dot(AXV) + 0.09) < 1e-4 and abs((e.verts[1].co - cen).dot(AXV) + 0.09) < 1e-4]
            if sm: bmesh.ops.bevel(c, geom=sm, offset=0.003, segments=2, affect='EDGES')
        o = new_obj(c, name); pieces[o.name] = o; stats[o.name] = {"faces": len(o.data.polygons)}
    c.free(); b.free()
bpy.context.view_layer.update()
for o in list(bpy.data.objects):
    if o.name.startswith("nf05") or o not in pieces.values() and o.type == 'MESH': bpy.data.objects.remove(o)
bpy.ops.wm.save_as_mainfile(filepath=os.path.abspath(out))
print("PIECES", json.dumps({k: len(v.data.polygons) for k, v in pieces.items()}))
