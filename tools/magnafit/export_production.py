"""MagnaFit -> production game files for one kit (no physical pegs: markers are invisible logical attachment points).
blender -b <built.blend> -P export_production.py -- <kit_id> <recipe.json> <rules.json> <out_dir> [forward=-x] [scale=<old scale>]
Reads the built components (origin = rest centre), writes into <out_dir>:
  <id>_blockout.glb  (assembled, game space, one mesh per part, node name = part name)
  <id>_parts_flat.glb (same parts shelf-laid on runner sheets)
  <id>.kitdata.json  (modules, numbers, runners, assembly_order, steps, markers) - same schema as tools/kitpipe/kit_build.py
Game space = nose +X, bbox centred in X/Y, feet on Z=0, uniform scale (existing kit scale reused so the kit keeps its size).
Exterior geometry/UVs/normals are only transformed, never edited. Interior caps keep material INT_*."""
import sys, os, json, math
import bpy, bmesh, numpy as np
from mathutils import Vector, Matrix
from mathutils.bvhtree import BVHTree
HERE = os.path.dirname(os.path.abspath(__file__))
a = sys.argv[sys.argv.index("--")+1:]; kit_id, recipe_path, rules_path, out = a[:4]; opt = dict(x.split("=") for x in a[4:])
R = json.load(open(recipe_path)); RULES = json.load(open(rules_path)); fwd = opt.get("forward", R.get("forward", "-x"))
os.makedirs(out, exist_ok=True)
names = list(R["components"]); comps = {n: bpy.data.objects[n] for n in names}
for o in bpy.data.objects:
    if o.type == 'MESH': o.hide_render = o.name not in comps; o.hide_viewport = o.name not in comps
# ---- loose shells: a handled part must be ONE physical piece.  A shell of a component that is >= 2% of its area and floats > 1% of the model diagonal away from the rest of
# that component is split off into its own component (pure face partition, nothing is moved or rebuilt) and then owned by whatever it really touches.
# ---- mirror replication (pilot): mirror=<region>:<R|L> replaces the whole opposite limb by a reflected duplicate of this side's construction (same components, UVs and
# materials; reflection across the model's symmetry plane, winding reversed so normals stay outward). Used only where tools/magnafit/rollout/mirror_check.py reports a near-perfect mirror.
if opt.get("mirror"):
    import bmesh as _bm
    _reg, _src = opt["mirror"].split(":"); _dst = "L" if _src == "R" else "R"
    _FV = {"-x": (-1, 0, 0), "+x": (1, 0, 0), "-y": (0, -1, 0), "+y": (0, 1, 0)}[fwd]; _LF = Vector((0, 0, 1)).cross(Vector(_FV)) * (-1 if opt.get('flip') else 1)
    _av = np.vstack([np.array([(c_.matrix_world @ v_.co)[:] for v_ in c_.data.vertices]) for c_ in comps.values()]); _l = _av.dot(np.array(_LF[:])); _mid = float((_l.max() + _l.min()) / 2)
    _n = _LF.normalized(); _Mr = Matrix.Identity(4)
    for i_ in range(3):
        for j_ in range(3): _Mr[i_][j_] = (1.0 if i_ == j_ else 0.0) - 2 * _n[i_] * _n[j_]
    for i_ in range(3): _Mr[i_][3] = 2 * _mid * _n[i_]
    for n_ in [n for n in comps if n.rsplit("_", 2)[0] == _reg and n.rsplit("_", 2)[1] == _dst]:
        bpy.data.objects.remove(comps[n_], do_unlink=True); del comps[n_]; R["components"].pop(n_, None)
    for n_ in [n for n in comps if n.rsplit("_", 2)[0] == _reg and n.rsplit("_", 2)[1] == _src]:
        c_ = comps[n_]; nn_ = "%s_%s_%s" % (_reg, _dst, n_.rsplit("_", 1)[1]); new = c_.copy(); new.data = c_.data.copy(); new.name = nn_; new.data.name = nn_
        for col in c_.users_collection: col.objects.link(new)
        new.data.transform(new.matrix_world); new.matrix_world = Matrix.Identity(4); new.data.transform(_Mr)
        bm = _bm.new(); bm.from_mesh(new.data); _bm.ops.reverse_faces(bm, faces=bm.faces[:]); bm.to_mesh(new.data); bm.free(); new.data.update()
        comps[nn_] = new; R["components"][nn_] = R["components"][n_]; print("MIRRORED", n_, "->", nn_)
import bmesh
SPLIT = {}
def _loose_split():
    allco = np.vstack([np.array([(c_.matrix_world @ v_.co)[:] for v_ in c_.data.vertices]) for c_ in comps.values()]); Dm = float(np.linalg.norm(allco.max(0) - allco.min(0)))
    queue = list(comps)
    while queue:
        n_ = queue.pop(0); c_ = comps[n_]; me_ = c_.data; me_.calc_loop_triangles()
        mw_ = c_.matrix_world; vv = np.array([(mw_ @ v_.co)[:] for v_ in me_.vertices]); key = {}; vid = np.zeros(len(vv), int)
        for i_, row in enumerate(map(tuple, np.round(vv / (Dm * 1e-6)).astype(np.int64))): vid[i_] = key.setdefault(row, len(key))
        par = list(range(len(key)))
        def f_(x):
            while par[x] != x: par[x] = par[par[x]]; x = par[x]
            return x
        for pl in me_.polygons:
            vs = [vid[i_] for i_ in pl.vertices]
            for x in vs[1:]: par[f_(x)] = f_(vs[0])
        isl = {}
        for pl in me_.polygons: isl.setdefault(f_(vid[pl.vertices[0]]), []).append(pl.index)
        if len(isl) < 2: continue
        ar = {r_: sum(me_.polygons[i_].area for i_ in fs) for r_, fs in isl.items()}; big = max(ar, key=ar.get); tot = sum(ar.values())
        mainv = [mw_ @ me_.vertices[i_].co for fi in isl[big] for i_ in me_.polygons[fi].vertices]
        mt = BVHTree.FromPolygons([mw_ @ v_.co for v_ in me_.vertices], [tuple(me_.polygons[fi].vertices) for fi in isl[big] if len(me_.polygons[fi].vertices) == 3] or [(0, 0, 0)])
        for r_, fs in isl.items():
            if r_ == big or ar[r_] < 0.02 * tot: continue
            pts = [mw_ @ me_.vertices[i_].co for fi in fs for i_ in me_.polygons[fi].vertices]
            sub = BVHTree.FromPolygons([mw_ @ v_.co for v_ in me_.vertices], [tuple(t.vertices) for t in me_.loop_triangles if t.polygon_index in set(isl[big])])
            gap_ = min(sub.find_nearest(p_)[3] for p_ in pts[::3] if sub.find_nearest(p_)[3] is not None)
            if gap_ <= 0.01 * Dm: continue
            reg, sd, ix = n_.rsplit("_", 2); k_ = 100 + len(SPLIT); nn = f"{reg}_{sd}_{k_}"
            new = c_.copy(); new.data = c_.data.copy(); new.name = nn; new.data.name = nn
            for col in c_.users_collection: col.objects.link(new)
            keep = set(fs)
            bm = bmesh.new(); bm.from_mesh(new.data); bm.faces.ensure_lookup_table()
            bmesh.ops.delete(bm, geom=[f for f in bm.faces if f.index not in keep], context='FACES'); bmesh.ops.delete(bm, geom=[v for v in bm.verts if not v.link_faces], context='VERTS'); bm.to_mesh(new.data); bm.free()
            bm = bmesh.new(); bm.from_mesh(c_.data); bm.faces.ensure_lookup_table()
            bmesh.ops.delete(bm, geom=[f for f in bm.faces if f.index in keep], context='FACES'); bmesh.ops.delete(bm, geom=[v for v in bm.verts if not v.link_faces], context='VERTS'); bm.to_mesh(c_.data); bm.free()
            comps[nn] = new; SPLIT[nn] = n_; R["components"][nn] = R["components"][n_]
            print("SPLIT_ISLAND", n_, "->", nn, "share %.3f gap %.3f" % (ar[r_] / tot, gap_ / Dm))
            queue.insert(0, n_); break      # face indices changed: look at this component again from scratch
if opt.get('split', '1') == '1': _loose_split()
# ---- merge list (tools/magnafit/rollout/merges.json): parts that cannot stand alone (flat artificial cap, 2-face slab) join the neighbour they touch most (shell union, no geometry change)
# ---- debris rule (conservative): a component that is a single triangle AND touches nothing (gap > 0.4% of the model diagonal to every other part) is Meshy debris and is
# excluded from the generated assets (the master is never modified). Never decided by size alone; a touching single triangle, or any other fragment under 10 faces, is only flagged for review.
EXCLUDED = {}; REVIEW_FRAGMENTS = {}
_aw = np.vstack([np.array([(c_.matrix_world @ v_.co)[:] for v_ in c_.data.vertices]) for c_ in comps.values()]); _Dd = float(np.linalg.norm(_aw.max(0) - _aw.min(0)))
def _min_gap(c_):
    pts = [c_.matrix_world @ v_.co for v_ in c_.data.vertices]; best = 9e9
    for n2, o2 in comps.items():
        if o2 is c_: continue
        o2.data.calc_loop_triangles(); t_ = BVHTree.FromPolygons([o2.matrix_world @ v_.co for v_ in o2.data.vertices], [tuple(t.vertices) for t in o2.data.loop_triangles])
        for q_ in pts:
            r_ = t_.find_nearest(q_)
            if r_[3] is not None and r_[3] < best: best = r_[3]
    return best
for n_ in list(comps):
    c_ = comps[n_]; nf_ = len(c_.data.polygons)
    if nf_ >= 10: continue
    g_ = _min_gap(c_)
    if nf_ <= 1 and g_ > 0.004 * _Dd and opt.get("debris", "1") == "1":
        EXCLUDED[n_] = dict(faces=nf_, gap_fraction_of_diagonal=round(g_ / _Dd, 4), reason="isolated single-triangle shell, no structural contact"); bpy.data.objects.remove(c_, do_unlink=True); del comps[n_]; R["components"].pop(n_, None)
        print("DEBRIS_EXCLUDED", n_, EXCLUDED[n_])
    else: REVIEW_FRAGMENTS[n_] = dict(faces=nf_, gap_fraction_of_diagonal=round(g_ / _Dd, 4)); print("FRAGMENT_REVIEW", n_, REVIEW_FRAGMENTS[n_])
names = list(comps)
MERGED = {}
_mp = os.path.join(os.path.dirname(os.path.abspath(__file__)), "rollout", "merges.json")
# minimum part size (owner rule: no diminutive pieces): a component whose longest side is under 3.5% of the model diagonal, or that has under 10 faces, joins the neighbour it is
# nearest to, unless it is the only component of its anatomical region/side
_allw = np.vstack([np.array([(c_.matrix_world @ v_.co)[:] for v_ in c_.data.vertices]) for c_ in comps.values()]); _Dm = float(np.linalg.norm(_allw.max(0) - _allw.min(0)))
_cnt = {}
for n_ in comps: _cnt[n_.rsplit("_", 1)[0]] = _cnt.get(n_.rsplit("_", 1)[0], 0) + 1
_tiny = []
for n_, c_ in comps.items():
    vv_ = np.array([(c_.matrix_world @ v_.co)[:] for v_ in c_.data.vertices]); lg_ = float((vv_.max(0) - vv_.min(0)).max())
    if (lg_ < 0.035 * _Dm or len(c_.data.polygons) < 10) and _cnt[n_.rsplit("_", 1)[0]] > 1 and n_ not in SPLIT and opt.get("mintiny", "1") == "1": _tiny.append(n_)      # split-off shells are deliberate parts
if _tiny: print("TINY_PARTS", _tiny)
def _base(n_):
    b_ = RULES["module_of_region"].get(n_.rsplit("_", 2)[0], RULES["module_of_region"].get("misc", "Chassis")); return b_.rsplit(" ", 1)[0] if b_.endswith((" L", " R")) else b_
def _enclosed(c_):
    cen_ = sum((c_.matrix_world @ v_.co for v_ in c_.data.vertices), Vector()) / max(1, len(c_.data.vertices)); hit = 0; dirs_ = [Vector(d_).normalized() for d_ in [(x, y, z) for x in (-1, 0, 1) for y in (-1, 0, 1) for z in (-1, 0, 1)] if d_ != (0, 0, 0)]
    for o2 in comps.values():
        if o2 is not c_: o2.data.calc_loop_triangles()
    bv_ = [BVHTree.FromPolygons([o2.matrix_world @ v_.co for v_ in o2.data.vertices], [tuple(t.vertices) for t in o2.data.loop_triangles]) for o2 in comps.values() if o2 is not c_]
    for d_ in dirs_:
        if any(t_.ray_cast(cen_, d_)[0] is not None for t_ in bv_): hit += 1
    return hit / len(dirs_)
_tiny_ok = []; DEBRIS = {}
for ch_ in list(_tiny):
    c_ = comps[ch_]; pts = [c_.matrix_world @ v_.co for v_ in c_.data.vertices][::2]; cands_ = []
    for n2, o2 in comps.items():
        if n2 == ch_ or n2 == SPLIT.get(ch_) or SPLIT.get(n2) == ch_ or n2 in _tiny: continue
        if _base(n2) not in (_base(ch_), "Chassis"): continue          # anatomical ownership: never into another limb or the head
        o2.data.calc_loop_triangles(); t_ = BVHTree.FromPolygons([o2.matrix_world @ v_.co for v_ in o2.data.vertices], [tuple(t.vertices) for t in o2.data.loop_triangles])
        ds_ = [t_.find_nearest(q_)[3] for q_ in pts]; g_ = min([d_ for d_ in ds_ if d_ is not None] or [9e9]); cands_.append((g_, n2))
    cands_.sort(); g_, tg_ = cands_[0] if cands_ else (9e9, None)
    if tg_ and g_ <= 0.004 * _Dm: _tiny_ok.append(ch_)
    else:
        enc_ = _enclosed(c_); DEBRIS[ch_] = dict(gap=round(g_ / _Dm, 4) if tg_ else None, enclosed=round(enc_, 2), nearest=tg_)
        if tg_ and enc_ >= 0.9 and g_ <= 0.02 * _Dm: _tiny_ok.append(ch_); DEBRIS[ch_]["action"] = "hidden inside the hull: kept inside its owner (not visible)"
        else: DEBRIS[ch_]["action"] = "kept as its own part (no legitimate attachment), flagged"
if DEBRIS: print("DEBRIS", DEBRIS)
_tiny = _tiny_ok
if os.path.exists(_mp) or _tiny:
    for ch_ in (json.load(open(_mp)).get(kit_id, []) if os.path.exists(_mp) else []) + _tiny:
        if ch_ not in comps: continue
        c_ = comps[ch_]; pts = [c_.matrix_world @ v_.co for v_ in c_.data.vertices][::2]; best_ = None
        for n2, o2 in comps.items():
            if n2 == ch_ or n2 == SPLIT.get(ch_) or SPLIT.get(n2) == ch_: continue      # never glue a split-off shell back onto the part it was separated from
            if ch_ in _tiny and _base(n2) not in (_base(ch_), "Chassis"): continue
            o2.data.calc_loop_triangles(); t_ = BVHTree.FromPolygons([o2.matrix_world @ v_.co for v_ in o2.data.vertices], [tuple(t.vertices) for t in o2.data.loop_triangles])
            g_ = min(t_.find_nearest(q_)[3] for q_ in pts if t_.find_nearest(q_)[3] is not None)
            if best_ is None or g_ < best_[0]: best_ = (g_, n2)
        tgt_ = comps[best_[1]]
        for o_ in bpy.data.objects: o_.select_set(False)
        c_.select_set(True); tgt_.select_set(True); bpy.context.view_layer.objects.active = tgt_; bpy.ops.object.join()
        del comps[ch_]; R["components"].pop(ch_, None); MERGED[ch_] = best_[1]; print("MERGED", ch_, "->", best_[1], "gap %.4f" % best_[0])
# ---- mirrored construction: a region that has a different number of components on its left and right side merges the extra components of the bigger side
# (those whose reflected position maps onto the same counterpart and that really touch each other). Shell unions only, nothing moved or rebuilt.
def _join(ch_, tgt_):
    for o_ in bpy.data.objects: o_.select_set(False)
    comps[ch_].select_set(True); comps[tgt_].select_set(True); bpy.context.view_layer.objects.active = comps[tgt_]; bpy.ops.object.join()
    del comps[ch_]; R["components"].pop(ch_, None); MERGED[ch_] = tgt_
def _sym_merge():
    FV_ = {"-x": (-1, 0, 0), "+x": (1, 0, 0), "-y": (0, -1, 0), "+y": (0, 1, 0)}[fwd]; LF = Vector((0, 0, 1)).cross(Vector(FV_)) * (-1 if opt.get('flip') else 1)
    cen = {}; allv_ = []
    for n_, c_ in comps.items():
        vv = np.array([(c_.matrix_world @ v_.co)[:] for v_ in c_.data.vertices]); cen[n_] = vv.mean(0); allv_.append(vv)
    allv_ = np.vstack(allv_); lat = lambda p_: float(Vector(p_).dot(LF)); mid = (lat(allv_[allv_.dot(np.array(LF[:])).argmax()]) + lat(allv_[allv_.dot(np.array(LF[:])).argmin()])) / 2
    Dm = float(np.linalg.norm(allv_.max(0) - allv_.min(0)))
    def gap_(a_, b_):
        o2 = comps[b_]; o2.data.calc_loop_triangles(); t_ = BVHTree.FromPolygons([o2.matrix_world @ v_.co for v_ in o2.data.vertices], [tuple(t.vertices) for t in o2.data.loop_triangles])
        ds_ = [t_.find_nearest(comps[a_].matrix_world @ v_.co)[3] for v_ in list(comps[a_].data.vertices)[::2]]
        return min([d_ for d_ in ds_ if d_ is not None] or [9e9])
    reg = {}
    for n_ in comps:
        r_, sd_, ix_ = n_.rsplit("_", 2); reg.setdefault(r_, {}).setdefault(sd_, []).append(n_)
    for r_, sides in reg.items():
        if not any(w_ in r_ for w_ in ("leg", "pincer", "claw")) or "L" not in sides or "R" not in sides or len(sides["L"]) == len(sides["R"]): continue      # limbs only; body and head parts keep the approved split
        sides = {k_: [n_ for n_ in v_ if n_ not in SPLIT] for k_, v_ in sides.items()}
        if len(sides["L"]) == len(sides["R"]): continue
        big, small = (sides["L"], sides["R"]) if len(sides["L"]) > len(sides["R"]) else (sides["R"], sides["L"])
        grp = {}
        for p_ in big:
            c_ = cen[p_]; refl = c_ - 2 * (lat(c_) - mid) * np.array(LF[:]); q_ = min(small, key=lambda q: float(np.linalg.norm(cen[q] - refl))); grp.setdefault(q_, []).append(p_)
        for q_, ps_ in grp.items():
            while len(ps_) > 1 and len(big) - sum(len(v) - 1 for v in ()) > len(small):
                pr = min(((gap_(a_, b_), a_, b_) for i_, a_ in enumerate(ps_) for b_ in ps_[i_ + 1:]), key=lambda t: t[0])
                if pr[0] > 0.0015 * Dm: print("SYM_EXCEPTION", r_, ps_, "do not touch"); break
                keep_ = max((pr[1], pr[2]), key=lambda n: len(comps[n].data.polygons)); drop_ = pr[2] if keep_ == pr[1] else pr[1]
                _join(drop_, keep_); ps_.remove(drop_); big.remove(drop_); print("SYM_MERGE", r_, drop_, "->", keep_)
        if len(big) != len(small): print("SYM_EXCEPTION", r_, "L/R counts", len(sides["L"]), len(sides["R"]), "left unequal")
if opt.get('sym', '0') == '1': _sym_merge()      # off by default: every merge that succeeded fused shells into a part with a loose sub-shell (audit), see CONTACT_AUDIT_6B + PHASE_6C notes
names = list(comps)
FV = Vector({"-x": (-1, 0, 0), "+x": (1, 0, 0), "-y": (0, -1, 0), "+y": (0, 1, 0)}[fwd]); LEFT = Vector((0, 0, 1)).cross(FV) * (-1 if opt.get('flip') else 1)    # creature's left in master space
W = {n: np.array([(c.matrix_world @ v.co)[:] for v in c.data.vertices]) for n, c in comps.items()}
CEN = {n: (w.max(0) + w.min(0)) / 2 for n, w in W.items()}
allv = np.vstack(list(W.values())); lo, hi = allv.min(0), allv.max(0); ctr = (lo + hi) / 2; ctr[2] = lo[2]
axis = 0 if fwd[1] == "x" else 1
s = float(opt["scale"]) if "scale" in opt else 10.0 / (hi[axis] - lo[axis]) * 1.0
rot180 = fwd.startswith("-")
rotz = Matrix.Rotation(math.pi, 4, "Z") if (rot180 and axis == 0) else Matrix.Identity(4)
rotz = Matrix.Rotation(math.radians(float(opt.get("rot", 0))), 4, "Z") @ rotz      # extra turn about the vertical axis (fused kits keep the facing of their previous production model)
M = Matrix.Scale(s, 4) @ rotz @ Matrix.Translation(-Vector(ctr))
def to_game(p): return np.array((M @ Vector(p))[:])
def dir_game(d): return np.array((M.to_3x3() @ Vector(d)).normalized()[:])
# ---- modules and names
side_of = lambda n: ("L" if Vector(CEN[n]).dot(LEFT) > 0.012 else ("R" if Vector(CEN[n]).dot(LEFT) < -0.012 else "C"))
def region_of(n): return n.rsplit("_", 2)[0]
mod_of = {}
for n in names:
    base = RULES["module_of_region"].get(region_of(n), RULES["module_of_region"].get("misc", "Chassis")); sd = side_of(n)
    if RULES.get("force_module", {}).get(n): base = RULES["force_module"][n]
    mod_of[n] = f"{base} {sd}" if base in RULES.get("sided", []) and sd in "LR" and sd != "C" else base
    if base in RULES.get("sided", []) and sd == "C": mod_of[n] = base + " L"       # centred part of a sided module: pick L
# ---- ownership correction (MagnaFit contact rule): every module must be one physically connected unit, every module must touch the modules installed before it.
# A part that only touches another module (the piece assigned by region proximity) moves to that module; see tools/magnafit/rollout/contactlib.py
sys.path.insert(0, os.path.join(os.path.dirname(os.path.abspath(__file__)), "rollout"))
import contactlib
CW = {}
for n_, c_ in comps.items():
    c_.data.calc_loop_triangles(); CW[n_] = (W[n_], np.array([t.vertices[:] for t in c_.data.loop_triangles]))
CT = contactlib.Contact(CW); reassigned = {}; mods_root = RULES["assembly_order"][0]
if opt.get("ownership", "1") == "1":
    for it_ in range(8):
        moved = False
        for m_ in sorted(set(mod_of.values())):
            grp = CT.groups([n for n in names if mod_of[n] == m_])
            if len(grp) < 2: continue
            for g_ in grp[1:]:
                sc = {}
                for p_ in g_:
                    for q_ in names:
                        if mod_of[q_] != m_ and q_ not in g_ and CT.linked(p_, q_): sc[mod_of[q_]] = sc.get(mod_of[q_], 0.0) + CT.near_area(p_, q_)
                if not sc:
                    # no real contact anywhere: take the nearest module if it is within a small seam (0.03 D), else leave it for the audit to flag
                    cand = sorted((CT.gap(p_, q_), mod_of[q_]) for p_ in g_ for q_ in names if mod_of[q_] != m_ and q_ not in g_)
                    if cand and cand[0][0] < 0.03 * CT.D: sc[cand[0][1]] = 1.0
                if not sc: continue
                tgt = max(sc, key=sc.get)
                if sc.get(mods_root, 0.0) >= 0.5 * sc[tgt]: tgt = mods_root      # the body is the preferred owner of loose pieces
                for p_ in g_: mod_of[p_] = tgt; reassigned[p_] = (m_, tgt)
                moved = True
        if not moved: break
order = RULES["assembly_order"]; mods = [m for m in order if m in set(mod_of.values())] + sorted(set(mod_of.values()) - set(order))
# a module may only be attached once a module it touches is installed: defer it behind the others while it is unsupported (rule order otherwise)
if opt.get("ownership", "1") == "1" and mods:
    inst_ = set(n for n in names if mod_of[n] == mods[0]); pend_ = list(mods[1:]); seq_ = [mods[0]]
    while pend_:
        pick_ = next((m for m in pend_ if any(CT.linked(p, q) for p in names if mod_of[p] == m for q in inst_)), pend_[0])
        pend_.remove(pick_); seq_.append(pick_); inst_ |= set(n for n in names if mod_of[n] == pick_)
    if seq_ != mods: print("ORDER_CHANGED", mods, "->", seq_)
    mods = seq_
game = {}; cnt = {}
for n in sorted(names, key=lambda n: (mods.index(mod_of[n]), -len(comps[n].data.polygons))):
    m = mod_of[n]; k = cnt.get(m, 0) + 1; cnt[m] = k; game[n] = "%s_Block_%02d" % (m.replace(" ", "_"), k)
# ---- contact graph (min surface gap) -> module-aware tree
bv = {}
for n, c in comps.items():
    c.data.calc_loop_triangles(); V = [c.matrix_world @ v.co for v in c.data.vertices]
    bv[n] = (BVHTree.FromPolygons(V, [tuple(t.vertices) for t in c.data.loop_triangles]), V)
def contact(a_, b_):
    best = (9e9, None, None)
    (ta, Va), (tb, Vb) = bv[a_], bv[b_]
    if len(Va) > len(Vb): swap = True; Va, Vb, ta, tb = Vb, Va, tb, ta
    else: swap = False
    for v in Va:
        r = tb.find_nearest(v)
        if r[0] is not None and r[3] < best[0]: best = (r[3], v.copy(), r[0].copy())
    g, pa, pb = best
    return (g, pb, pa) if swap else (g, pa, pb)           # (gap, point on a, point on b)
box = {n: (W[n].min(0), W[n].max(0)) for n in names}
def bgap(a_, b_): return float(np.linalg.norm(np.maximum(0, np.maximum(box[a_][0] - box[b_][1], box[b_][0] - box[a_][1]))))
G = {}
def gap(a_, b_):
    k = (a_, b_) if a_ < b_ else (b_, a_)
    if k not in G: G[k] = contact(*k) if bgap(*k) < 0.06 else (9.9, None, None)
    return G[k]
root = max(names, key=lambda n: len(comps[n].data.polygons) if mod_of[n] == "Chassis" else 0)
root = R["roots"][0] if R.get("roots") and R["roots"][0] in comps else root
parent = {root: None}
# module-aware tree: (1) connect modules to the body by their closest part pair (Prim over modules), (2) inside each module grow from its entry part
mod_parts = {m: [n for n in names if mod_of[n] == m] for m in mods}
seated_mods = [mod_of[root]]; seated_parts = [n for n in mod_parts[mod_of[root]]]
entry_of = {mod_of[root]: root}; mod_parent = {}
while len(seated_mods) < len(mods):
    best = None
    for m in mods:
        if m in seated_mods: continue
        for c_ in mod_parts[m]:
            for p_ in seated_parts:
                g = gap(p_, c_)[0] + (0.0 if mod_of[p_] == mod_of[root] else 0.003)       # prefer hanging modules off the body
                if best is None or g < best[0]: best = (g, m, c_, p_)
    _, m, c_, p_ = best; entry_of[m] = c_; mod_parent[m] = p_; seated_mods.append(m); seated_parts += mod_parts[m]
    parent[c_] = p_
for m in mods:
    seen = {entry_of[m]}
    while len(seen) < len(mod_parts[m]):
        best = None
        for c_ in mod_parts[m]:
            if c_ in seen: continue
            for p_ in seen:
                g = gap(p_, c_)[0] - (0.0005 if len(comps[p_].data.polygons) > 400 else 0) + (0.0 if CT.linked(p_, c_) else 1.0)      # parent = a part it really touches
                if best is None or g < best[0]: best = (g, p_, c_)
        _, p_, c_ = best; parent[c_] = p_; seen.add(c_)
# module consistency: each non-body module must be connected internally (its parts chain to ONE entry part)
entry = {}
for n in names:
    p_ = parent[n]
    if p_ is not None and mod_of[p_] != mod_of[n]: entry.setdefault(mod_of[n], []).append(n)
bad = {m: v for m, v in entry.items() if len(v) > 1}
# ---- numbering / runners / geometry transform
for n, c in comps.items():
    me = c.data; me.transform(c.matrix_world); c.matrix_world = Matrix.Identity(4); c.location = (0, 0, 0); me.transform(M)
    c.name = game[n]; me.name = game[n]
GN = {game[n]: n for n in names}
def bb(ob): co = np.array([v.co[:] for v in ob.data.vertices]); return co.min(0), co.max(0)
BB = {game[n]: bb(bpy.data.objects[game[n]]) for n in names}
def export(path, objs):
    for o_ in bpy.data.objects: o_.select_set(False)
    for o_ in objs: o_.select_set(True)
    bpy.ops.export_scene.gltf(filepath=path, use_selection=True, export_format="GLB", export_image_format="NONE", export_apply=False, export_yup=True, export_vertex_color="NONE")
objs = [bpy.data.objects[game[n]] for n in names]
export(os.path.join(out, f"{kit_id}_blockout.glb"), objs)
TRAY_W = 17.0; GAP = 0.6; RUN_W = 8.2
def shelf(items, width, size_of):
    x = y = rowh = 0.0; pos = {}; maxw = 0
    for it in items:
        w, h = size_of(it)
        if x + w > width and x > 0: x = 0; y += rowh + GAP; rowh = 0
        pos[it] = (x, y); x += w + GAP; rowh = max(rowh, h); maxw = max(maxw, x)
    return pos, maxw, y + rowh
letters = "ABCDEFGHIJKLMNOPQRSTUVWXYZ"
P_ = list(GN); mod_g = {game[n]: mod_of[n] for n in names}
# ---- runner organisation (physical, separate from the logical modules): anatomical families by the part's SOURCE region, balanced at region boundaries
FAMILY = {"Chassis": (0, "Body and structure"), "Head": (1, "Head and armour"), "Pincer": (2, "Claws"), "Front Leg": (2, "Front limbs"), "Leg 1": (3, "Front and middle legs"), "Leg 2": (3, "Front and middle legs"),
          "Hind Leg": (4, "Rear limbs"), "Rear Leg": (4, "Rear limbs"), "Arm": (2, "Arms and shoulders"), "Leg": (3, "Legs and feet"), "Leg 3": (4, "Rear legs"), "Top Mount": (5, "Weapons and accessories"), "Tail": (6, "Tail and extra armour")}
def role_key(n):
    r_, sd_, ix_ = n.rsplit("_", 2); return (r_, int(ix_) if ix_.isdigit() else 0, sd_)
fam_of = {}
for n in names:
    base_ = RULES["module_of_region"].get(region_of(n), RULES["module_of_region"].get("misc", "Chassis")); base_ = base_.rsplit(" ", 1)[0] if base_.endswith((" L", " R")) else base_
    fam_of[n] = FAMILY.get(base_, (0, "Body and structure"))
fams = {}
for n in names: fams.setdefault(fam_of[n], []).append(n)
for f_ in [f for f in fams if len(fams[f]) < 3 and f[0] != 0 and any(g[0] == 0 for g in fams)]:      # sparse families ride with the body runner
    tgt_ = next(g for g in fams if g[0] == 0); fams[tgt_] += fams.pop(f_)
MAXR = 8; rk_parts = []      # [(runner name, [source names])]
for f_ in sorted(fams):
    ns_ = sorted(fams[f_], key=role_key); chunks = [[]]
    for rg_ in sorted(set(role_key(n)[0] for n in ns_)):
        grp_ = [n for n in ns_ if role_key(n)[0] == rg_]
        while len(grp_) > MAXR: chunks.append(grp_[:MAXR]); grp_ = grp_[MAXR:]; chunks.append([])
        if chunks[-1] and len(chunks[-1]) + len(grp_) > MAXR: chunks.append([])
        chunks[-1] += grp_
    chunks = [c for c in chunks if c]
    if len(chunks) > 1 and len(chunks[-1]) < 3 and len(chunks[-2]) + len(chunks[-1]) <= MAXR + 2: chunks[-2] += chunks[-1]; chunks.pop()      # no tiny last runner
    for i_, c in enumerate(chunks): rk_parts.append((f_[1] + (" %d" % (i_ + 1) if len(chunks) > 1 else ""), c))
rks = [r for r, _ in rk_parts]; runners = {r: letters[i] for i, r in enumerate(rks)}
rk_g = {game[n]: r for r, c in rk_parts for n in c}
runner_pos = {}
for m in rks:
    ps = sorted([p for p in P_ if rk_g[p] == m], key=lambda p: -(BB[p][1][2] - BB[p][0][2]))
    pos, w, h = shelf(ps, RUN_W, lambda p: (BB[p][1][0] - BB[p][0][0], BB[p][1][2] - BB[p][0][2])); runner_pos[m] = (pos, max(w - GAP, 1.0), h)
order_r = sorted(rks, key=lambda m: -runner_pos[m][2])
rp, tw, th = shelf(order_r, TRAY_W, lambda m: (runner_pos[m][1] + 0.8, runner_pos[m][2] + 0.8))
numbers = {}; rects = {}; loc = {}
for m in rks:
    ox, oy = rp[m]; pos, w, h = runner_pos[m]; rects[m] = dict(letter=runners[m], x=ox, y=-(oy + h + 0.8), w=w + 0.8, h=h + 0.8)
    for i, p in enumerate(sorted(pos, key=lambda p: role_key(GN[p]))): numbers[p] = f"{runners[m]}{i + 1:02d}"      # numbered in anatomical order: mirrored parts sit side by side
    for p in pos:
        px, py = pos[p]; topz = -(oy + 0.4 + py)
        loc[p] = Vector((ox + 0.4 + px - BB[p][0][0], -(BB[p][1][1] + BB[p][0][1]) / 2, topz - BB[p][1][2]))
for p, ob in ((p, bpy.data.objects[p]) for p in P_): ob.location = loc[p]
export(os.path.join(out, f"{kit_id}_parts_flat.glb"), objs)
for p, ob in ((p, bpy.data.objects[p]) for p in P_): ob.location = (0, 0, 0)
# ---- markers (invisible logical attachment points, geometry=false) + steps
markers = []; conns = []
for n in names:
    p_ = parent[n]
    if p_ is None: continue
    g, pc, pp = gap(n, p_)
    if pc is None: pc = pp = (Vector(CEN[n]) + Vector(CEN[p_])) / 2
    pt = (Vector(pc) + Vector(pp)) / 2
    axv = Vector(pp) - Vector(CEN[n]); axv = axv.normalized() if axv.length > 1e-9 else Vector((0, 0, 1))
    markers.append(dict(a=game[n], b=game[p_], type="peg", valid=True, geometry=False, d=[round(float(x), 4) for x in dir_game(axv)],
                        r=round(float(0.012 * s * 0.5), 3), p=[round(float(x), 4) for x in to_game(pt)]))
    conns.append((n, p_))
build_idx = {}
q = [root]; i = 0
while q:
    x = q.pop(0); build_idx[x] = i; i += 1
    q += [c for c in names if parent[c] == x]
steps = []
for m in mods:
    ps = [n for n in names if mod_of[n] == m]; ps.sort(key=lambda n: numbers[game[n]])
    byl = {}
    for n in ps: byl.setdefault(numbers[game[n]][0], []).append(numbers[game[n]])
    lines = ["Clip " + " and ".join("%s from runner %s" % (", ".join(sorted(v)), l) for l, v in sorted(byl.items())) + "."]
    inner = sorted([(n, parent[n]) for n in ps if parent[n] and mod_of[parent[n]] == m], key=lambda c: build_idx[c[0]])
    for c_, p_ in inner: lines.append(f"Seat {numbers[game[c_]]} on {numbers[game[p_]]}.")
    ent = [(n, parent[n]) for n in ps if parent[n] and mod_of[parent[n]] != m]
    for c_, p_ in ent: lines.append(f"Fit the finished {m} onto {numbers[game[p_]]} using {numbers[game[c_]]}." if m != mod_of[root] else "")
    steps.append(dict(module=m, runner=" + ".join(sorted(byl)), parts=[game[n] for n in ps], text=[x for x in lines if x]))
kd = dict(kit=kit_id, scale=round(s, 4), forward_in_game=opt.get("gamefwd", "+x"), modules={game[n]: mod_of[n] for n in names}, numbers={game[n]: numbers[game[n]] for n in names},
          runners={m: dict(rects[m], parts=[p for p in P_ if rk_g[p] == m]) for m in rks}, assembly_order=mods, steps=steps, markers=markers)
json.dump(kd, open(os.path.join(out, f"{kit_id}.kitdata.json"), "w"), indent=1)
json.dump(dict(game_names=game, parent={game[n]: (game[p] if p else None) for n, p in parent.items()}, bad_modules={m: [game[x] for x in v] for m, v in bad.items()}, reassigned={game[k]: list(v) for k, v in reassigned.items()}, split_islands={game[k]: v for k, v in SPLIT.items() if k in game}, merged=MERGED, debris=DEBRIS, excluded=EXCLUDED, fragments_for_review=REVIEW_FRAGMENTS, scale=s, ctr=[float(x) for x in ctr]),
          open(os.path.join(out, f"{kit_id}.export_map.json"), "w"), indent=1)
print("REASSIGNED", {game[k]: v for k, v in reassigned.items()})
print("EXPORT_PROD", kit_id, "parts", len(names), "modules", len(mods), "markers", len(markers), "modules with >1 entry:", list(bad))
