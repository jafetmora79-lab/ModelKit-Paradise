"""blender -b -P build_arm.py -- <out.blend>
Phase 8 pilot: manufacture the Eclipse left arm from the untouched master as functional pieces.
Plates keep the original exterior faces (UV + normals) and gain an inward shell; cores keep original surface with recessed pockets under the plates."""
import sys, os
HERE = os.path.dirname(os.path.abspath(__file__)); sys.path.insert(0, os.path.join(HERE, "..")); sys.path.insert(0, HERE)
import bpy, bmesh, numpy as np, json, math
import mlib as M, p8lib as L
import slabs as SL, limb as LB
CUTS = LB.CUTS
from mathutils import Vector
T = 0.0075; GAP = 0.0012
out = sys.argv[sys.argv.index("--") + 1]
mo, bm = None, None
mo = M.load_master("nf05_eclipse"); me = mo.data
_z = np.load(LB.DIR + "/plate_labels.npz", allow_pickle=True); arm_ids, lab = _z['arm'], _z['lab']; lab_by_fid = {int(f): lab[i] for i, f in enumerate(arm_ids)}
bm = bmesh.new(); bm.from_mesh(me); bm.faces.ensure_lookup_table(); fl = bm.faces.layers.int.new("fid")
for f in bm.faces: f[fl] = f.index
keep = set(int(i) for i in arm_ids); bmesh.ops.delete(bm, geom=[f for f in bm.faces if f.index not in keep], context='FACES')
LB.mirror_bm(bm)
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
import mech as MC
from mathutils import Matrix
_nm = [str(x) for x in np.load(LB.DIR + "/classes.npz")["names"]]; _cls = np.load(LB.DIR + "/classes.npz")["cls"]
DARK = {int(f) for f, c in zip(arm_ids, _cls) if _nm[int(c)] in ("black", "grey")}
CLS_BY_FID = {int(f): int(c) for f, c in zip(arm_ids, _cls)}
PLATE_CLS = LB.plate_ids(_nm, np.load(LB.DIR + "/classes.npz")["centers"])
def grow(S, faces_all, f_l, n=2):
    S = set(S)
    for _ in range(n):
        add = set()
        for f in S:
            for e in f.edges:
                for g in e.link_faces:
                    if g not in S and CLS_BY_FID.get(g[f_l], 0) in PLATE_CLS: add.add(g)
        S |= add
    return S
FR = MC.Frame(L.AX, OFF, (1, 0, 0))
pieces = {}; stats = {}; plate_inner = {}; report = {}
def shell_plate(bp, name, T=0.0062):
    """independent interior lining: a Taubin-smoothed low-frequency copy of the exterior, offset by T along heavily smoothed normals,
    pinned to a constant-thickness rim (with a small tangential chamfer) and bridged to the preserved exterior by a clean rim wall"""
    bp.normal_update(); verts = list(bp.verts); nrm = {v: v.normal.copy() for v in verts}
    ring = {v: 99 for v in verts}; fr = [v for v in verts if v.is_boundary]
    for v in fr: ring[v] = 0
    d = 0
    while fr and d < 10:
        nx = []
        for v in fr:
            for e in v.link_edges:
                w = e.other_vert(v)
                if ring[w] > d + 1: ring[w] = d + 1; nx.append(w)
        fr = nx; d += 1
    nb = {v: [e.other_vert(v) for e in v.link_edges] for v in verts}
    for _ in range(12):
        n2 = {}
        for v in verts:
            sm = nrm[v] * 2 + sum((nrm[w] for w in nb[v]), Vector()); n2[v] = sm.normalized() if sm.length > 1e-9 else nrm[v]
        nrm = n2
    P = {v: v.co.copy() for v in verts}
    for _ in range(30):
        for lam in (0.5, -0.53):
            Q = {}
            for v in verts:
                if not nb[v]: Q[v] = P[v]; continue
                avg = sum((P[w] for w in nb[v]), Vector()) / len(nb[v]); Q[v] = P[v] + lam * (avg - P[v])
            P = Q
    pos = {}
    for v in verts:
        base = P[v]; dd = (base - v.co).dot(nrm[v])
        if dd > -0.6 * T: base = base - nrm[v] * (dd + 0.6 * T)          # never closer than 0.6 T (no thin spots) and never outside the exterior
        base = base - nrm[v] * T * 0.4 if (v.co - base).dot(nrm[v]) < T else base
        rim = v.co - nrm[v] * T
        w = min(ring[v] / 6.0, 1.0); w = w * w * (3 - 2 * w); pos[v] = rim.lerp(base, w)
    for v in verts:
        if ring[v] == 0:
            inn = [x for x in nb[v] if ring[x] == 1]
            if inn:
                a_ = sum((x.co for x in inn), Vector()) / len(inn) - v.co; a_ -= nrm[v] * a_.dot(nrm[v])
                if a_.length > 1e-9: pos[v] = pos[v] + a_.normalized() * 0.0028
    bnd = []
    for e in bp.edges:
        if e.is_boundary:
            f = e.link_faces[0]; l = [l for l in f.loops if l.edge is e][0]; bnd.append((l.vert, l.link_loop_next.vert))
    orig = list(bp.faces); inner = {v: bp.verts.new(pos[v]) for v in verts}
    for f in orig:
        nf = bp.faces.new([inner[v] for v in reversed(list(f.verts))]); nf.material_index = 1
    for a_, b_ in bnd:
        nf = bp.faces.new((b_, a_, inner[a_], inner[b_])); nf.material_index = 1
    bmesh.ops.recalc_face_normals(bp, faces=list(bp.faces))
    pts = [(inner[v].co.copy(), nrm[v].copy()) for v in inner]
    o = new_obj(bp, name); plate_inner[name] = pts; return o
def farthest(pts, k, skip=lambda p: False):
    pts = [p for p in pts if not skip(p)]; 
    if not pts: return []
    sel = [pts[len(pts) // 2]]
    while len(sel) < k:
        sel.append(max(pts, key=lambda p: min((p - q).length for q in sel)))
    return sel
STUB = {}
for k in [5, 0, 1, 2, 3, 4]:
    nm = SL_NAMES[k]; CUR[0] = nm; b = cut(EDGES[k], EDGES[k + 1]); islands(b); b.normal_update()
    s0, s1 = EDGES[k], EDGES[k + 1]; f_l = b.faces.layers.int["fid"]
    labs = sorted(set(fid_label(f, f_l) for f in b.faces) - {""}); print("SLAB", nm, "faces", len(b.faces), "plates", labs)
    skin = [v.co.copy() for v in b.verts]
    # ---------------- plates
    plate_names = []
    for pl in labs:
        if nm == "CUFF": continue
        bp = (cut(s0, s1 + 0.013) if nm == 'UPPER' else b.copy()); fl2 = bp.faces.layers.int["fid"]
        S = grow(refine([f for f in bp.faces if fid_label(f, fl2) == pl], 2), None, fl2, 3)
        def _nb(f): return [g for e in f.edges for g in e.link_faces if g is not f]
        for _ in range(0):   # morphological closing: fill notches / frayed bays in the plate outline, then trim 1-neighbour spurs
            S = set(S); S |= {g for f in list(S) for g in _nb(f) if g not in S and sum(h in S for h in _nb(g)) >= 2}
        for _ in range(3): S = {f for f in S if sum(h in S for h in _nb(f)) >= 2}
        bmesh.ops.delete(bp, geom=[f for f in bp.faces if f not in S], context='FACES'); islands(bp, 0.05)
        peel(bp); islands(bp, 0.05); smooth_boundary(bp, 24)
        bp.faces.ensure_lookup_table(); seen_ = set(); comps_ = []
        for f0 in bp.faces:
            if f0.index in seen_: continue
            st_ = [f0]; seen_.add(f0.index); c_ = []
            while st_:
                x_ = st_.pop(); c_.append(x_.index)
                for e_ in x_.edges:
                    for y_ in e_.link_faces:
                        if y_.index not in seen_: seen_.add(y_.index); st_.append(y_)
            comps_.append(c_)
        ar_ = [sum(bp.faces[i].calc_area() for i in c_) for c_ in comps_]; order_ = sorted(range(len(comps_)), key=lambda i: -ar_[i])
        for ci_, ix_ in enumerate(order_):
            if ar_[ix_] < 0.05 * ar_[order_[0]]: continue          # rim debris is trimmed, every real fragment becomes its own removable plate
            bq = bp.copy(); bq.faces.ensure_lookup_table(); keep_ = set(comps_[ix_])
            bmesh.ops.delete(bq, geom=[f for f in bq.faces if f.index not in keep_], context='FACES')
            pn_ = "Arm_L_" + pl + ("" if ci_ == 0 else "_" + "BCDEFG"[ci_ - 1]); o = shell_plate(bq, pn_); pieces[o.name] = o; plate_names.append(pn_); bq.free()
        bp.free()
    # ---------------- bodies
    if nm in ("SHOULDER", "HAND"):
        c = b.copy(); peel(c, 8); islands(c, 0.04); c.normal_update(); cap_holes(c, 2)
        if nm == "HAND":
            ctr = Vector(L.AX * (CUTS[-1] + OFF)); bl = [v for v in c.verts if abs((v.co - ctr).dot(AXV)) < 1e-4]
            cen = sum((v.co for v in bl), Vector()) / max(len(bl), 1); rad = float(np.mean([((v.co - cen) - AXV * (v.co - cen).dot(AXV)).length for v in bl])) * 0.8
            STUB["cen"] = cen; STUB["r"] = rad
            r = bmesh.ops.create_cone(c, cap_ends=True, cap_tris=False, segments=48, radius1=rad, radius2=rad, depth=LB.C.get("stem", 0.09), matrix=Matrix.Translation(cen - AXV * LB.C.get("stem", 0.09) / 2) @ AXV.to_track_quat('Z', 'Y').to_matrix().to_4x4())
            for f in {f for v in r["verts"] for f in v.link_faces}: f.material_index = 3
            r2 = bmesh.ops.create_cone(c, cap_ends=True, cap_tris=False, segments=48, radius1=rad / 0.8 * 0.93, radius2=rad / 0.8 * 0.93, depth=0.022, matrix=Matrix.Translation(cen - AXV * 0.009) @ AXV.to_track_quat('Z', 'Y').to_matrix().to_4x4())
            for f in {f for v in r2["verts"] for f in v.link_faces}: f.material_index = 2   # wrist seal ring closes the cuff/hand gap
            sm = [e for e in {e for v in r["verts"] for e in v.link_edges} if abs((e.verts[0].co - cen).dot(AXV) + LB.C.get("stem", 0.09)) < 1e-4 and abs((e.verts[1].co - cen).dot(AXV) + LB.C.get("stem", 0.09)) < 1e-4]
            if sm: bmesh.ops.bevel(c, geom=sm, offset=0.003, segments=2, affect='EDGES')
        o = new_obj(c, "Arm_L_Shoulder_Assembly" if nm == "SHOULDER" else "Arm_L_Hand"); pieces[o.name] = o; c.free()
    elif nm == "CUFF" and LB.C.get("ring_shell"):
        # leg ankle: the whole original skin of the ring slab becomes a lined shell (no artificial bore tube); the foot's stem and seal ring are the mechanical collar
        cc = b.copy(); peel(cc, 6, 14.0); islands(cc, 0.05)
        o = shell_plate(cc, "Arm_L_CUFF"); pieces[o.name] = o; cc.free()
    elif nm == "CUFF":
        # outer skin only; clean circular bore sized to the hand's wrist stem; flat annulus ends
        cc = b.copy(); allv = np.array([[v.co.dot(FR.u), v.co.dot(FR.v)] for v in cc.verts]); mid = (allv.min(0) + allv.max(0)) / 2
        axp = lambda p: FR.u * mid[0] + FR.v * mid[1] + AXV * p.dot(AXV)
        bad = []
        for f in cc.faces:
            rv = f.calc_center_median() - axp(f.calc_center_median()); rv -= AXV * rv.dot(AXV)
            fc = f.calc_center_median(); rs = fc - (STUB['cen'] + AXV * (fc - STUB['cen']).dot(AXV)); rs = rs.length
            if rv.length < 1e-6 or f.normal.dot(rv.normalized()) < 0.15 or rs < 0.042: bad.append(f)
        bmesh.ops.delete(cc, geom=bad, context='FACES'); islands(cc, 0.05); peel(cc, 12, 28.0); islands(cc, 0.05); smooth_boundary(cc, 16)
        loops = bound_loops(cc); loops.sort(key=lambda lp: -len(lp)); print("CUFF loops", [len(x) for x in loops])
        ends = []; extra = []
        for lp in loops:
            vs = list({v for e in lp for v in e.verts}); ss = [(v.co.dot(AXV) - OFF) for v in vs]
            (ends if len(ends) < 2 and len(lp) > 20 else extra).append((np.mean(ss), lp, vs, max(ss)))
        for i, t in enumerate(sorted(ends, key=lambda t: t[0])): pass
        ends.sort(key=lambda t: t[0]); ends = [(CUTS[3], ends[0][1], ends[0][2]), (ends[1][3], ends[1][1], ends[1][2])]
        uvl = cc.loops.layers.uv.active
        def skirt(lp, vs, s_to):
            newv = {v: cc.verts.new(v.co - AXV * ((v.co.dot(AXV) - OFF) - s_to)) for v in vs}; made = []
            for e in lp:
                f = e.link_faces[0]; l = [l for l in f.loops if l.edge is e][0]; va = l.vert; vb = l.link_loop_next.vert
                ua = l[uvl].uv.copy(); ub = l.link_loop_next[uvl].uv.copy()
                nf = cc.faces.new((vb, va, newv[va], newv[vb])); nf.material_index = 2
                for ll in nf.loops: ll[uvl].uv = ua if ll.vert in (va, newv[va]) else ub
                made.append((newv[va], newv[vb]))
            ne = [cc.edges.get(pair) for pair in made]
            return [e for e in ne if e is not None], list(newv.values())
        if extra: bmesh.ops.holes_fill(cc, edges=[e for t in extra for e in t[1]], sides=2000)
        ends.sort(key=lambda t: t[0]); print("CUFF ends", [(round(t[0], 4), len(t[1])) for t in ends], "extra", len(extra))
        rb = STUB["r"] + 0.0008; cu, cv = STUB["cen"].dot(FR.u), STUB["cen"].dot(FR.v); circ = []; Nc = 72
        for sm, lp, vs in ends:
            ring = [cc.verts.new(FR.W(cu + rb * math.cos(2 * math.pi * i / Nc), cv + rb * math.sin(2 * math.pi * i / Nc), sm)) for i in range(Nc)]
            ce = [cc.edges.new((ring[i], ring[(i + 1) % Nc])) for i in range(Nc)]
            r = bmesh.ops.bridge_loops(cc, edges=lp + ce)
            for f in r["faces"]: f.material_index = LB.C.get("bore_mat", 1)
            circ.append((ring, ce))
        r = bmesh.ops.bridge_loops(cc, edges=circ[0][1] + circ[1][1])
        for f in r["faces"]: f.material_index = LB.C.get("bore_mat", 1)
        bmesh.ops.recalc_face_normals(cc, faces=list(cc.faces))
        _be = [e for e in cc.edges if e.is_boundary]
        if _be: bmesh.ops.holes_fill(cc, edges=_be, sides=400)
        _be = [e for e in cc.edges if e.is_boundary]
        if _be:
            bmesh.ops.remove_doubles(cc, verts=list(cc.verts), dist=2e-5); _be = [e for e in cc.edges if e.is_boundary]
            if _be:
                try: bmesh.ops.triangle_fill(cc, use_beauty=True, use_dissolve=False, edges=_be)
                except Exception as e_: print("TRIFILL FAIL", e_)
        print("CUFF leftover loops", [(len(lp), round(float(np.mean([(v.co.dot(AXV) - OFF) for e in lp for v in e.verts])), 3)) for lp in bound_loops(cc)]); print("CUFF boundary edges left", sum(e.is_boundary for e in cc.edges)); print("CUFF closed?", all(not e.is_boundary for e in cc.edges), "bore r", round(rb, 4))
        o = new_obj(cc, "Arm_L_CUFF"); pieces[o.name] = o; cc.free()
    else:
        # ---------------- designed mechanical cores
        sl, CS, RAD, ang = MC.measure(FR, skin, s0, s1, n=6)
        core = bmesh.new()
        if nm == "UPPER":
            sec = MC.housing(core, FR, sl, CS, RAD, ang, s0, s1, k=0.80, collars=((s0 + 0.006, 0.012), (s1 - 0.006, 0.012)), ribs=((s0 + s1) / 2,), step=1); name = "Arm_L_UpperArm_Core"
        elif nm == "FOREARM":
            sec = MC.housing(core, FR, sl, CS, RAD, ang, s0, s1, k=0.72, collars=((s0 + 0.006, 0.012), (s1 - 0.006, 0.012)), ribs=(s0 + (s1 - s0) * 0.5,), step=2); name = "Arm_L_Forearm_Core"
        else:
            MC.hinge(core, FR, s0, s1, CS, RAD, ang, sl, FR.u, k=LB.C.get("hinge_k", 0.82)); sec = None; name = "Arm_L_Elbow_Joint"
        # mounting pads under every plate of this slab
        if sec is not None:
            for pn_ in plate_names:
                pl = pn_[len("Arm_L_"):]
                pts = plate_inner[pn_]
                sel = farthest([p for p, n in pts], 5, lambda p: (p.dot(AXV) - OFF) < s0 + 0.014 or (p.dot(AXV) - OFF) > s1 - 0.014)
                for p in sel:
                    nn = min(plate_inner[pn_], key=lambda q: (q[0] - p).length)[1]
                    MC.mount_pad(core, FR, sec, min(max(p.dot(AXV) - OFF, s0), s1), p - nn * 0.0006, (0.024, 0.010))
        bmesh.ops.recalc_face_normals(core, faces=list(core.faces))
        o = new_obj(core, name); pieces[o.name] = o; core.free()
        for p_ in o.data.polygons: p_.use_smooth = False
        bpy.ops.object.select_all(action='DESELECT'); o.select_set(True); bpy.context.view_layer.objects.active = o
        try: bpy.ops.object.shade_auto_smooth(angle=math.radians(35))
        except Exception as e_: print('AUTOSMOOTH FAIL', e_)
    b.free()
bpy.context.view_layer.update()
for o in pieces.values(): o.name = LB.rename(o.name); o.data.name = o.name
for o in list(bpy.data.objects):
    if o.name.startswith("nf05") or o not in pieces.values() and o.type == 'MESH': bpy.data.objects.remove(o)
import pickle
pickle.dump({k: [(tuple(p), tuple(n)) for p, n in v] for k, v in plate_inner.items()}, open(LB.DIR + "/plate_inner.pkl", "wb"))
bpy.ops.wm.save_as_mainfile(filepath=os.path.abspath(out))
print("PIECES", json.dumps({k: len(v.data.polygons) for k, v in pieces.items()}))
