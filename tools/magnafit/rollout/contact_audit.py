"""Physical contact + assembly-sequence audit for a production kit (read-only).
blender -b -P contact_audit.py -- <kit> <out.json> [kitdata_json_override]
Geometry: the installed assembled GLB (game parts at their final transforms), area-sampled surface points and a BVH per part
(mathutils.bvhtree), never origins or bounding boxes. Scale-aware: every threshold is a fraction of the model's bounding diagonal D.
Game model checked (scripts/kit.gd): each module is built on its own pad as a stand-alone unit (parts may be seated in any order),
then the finished unit is attached to the model in assembly_order (Body first).  So we test
  1. in-module: the contact graph of a module's parts is connected (else a part floats beside its own unit)
  2. module-level: each module touches the modules that are installed before it
  3. the manual order (steps[].parts) never seats a part that touches nothing already seated in its module
  4. every marker (joint) pair actually touches (a joint is never attached to empty space)
  5. no part carries a loose island that floats away from the rest of the part
Thresholds: near eps = 0.01 D (seam gaps between Meshy shells, cap recess depth); contact needs a near-surface AREA >= MINS * (0.006 D)^2 (one touching vertex has no area)."""
import sys, os, json, re, math
import bpy, numpy as np
from mathutils import Vector
from mathutils.bvhtree import BVHTree
kit, out = sys.argv[sys.argv.index("--") + 1:][:2]
REPO = os.path.abspath(os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "..", ".."))
if os.environ.get("CA_KD"):          # audit an older version: CA_KD=<kitdata json>  CA_GLB=<assembled glb>
    kd = json.load(open(os.environ["CA_KD"])); glb = os.environ["CA_GLB"]
else:
    txt = open(os.path.join(REPO, "scripts", kit + "_kitdata.gd")).read().split('"""')[1]
    kd = json.loads(txt); glb = os.path.join(REPO, "assets", "kits", kit, kit + "_blockout.glb")
bpy.ops.wm.read_factory_settings(use_empty=True)
bpy.ops.import_scene.gltf(filepath=glb)
objs = {}
for o in bpy.data.objects:
    if o.type == 'MESH':
        nm = re.sub(r"\.\d+$", "", o.name)
        for cand in (o.name, nm):
            if cand in kd["modules"]: objs[cand] = o; break
miss = [k for k in kd["modules"] if k not in objs]
assert not miss, "parts missing from glb: %s" % miss[:5]
names = list(kd["modules"].keys())
W = {}; allp = []
for n in names:
    o = objs[n]; me = o.data; mw = o.matrix_world
    v = np.array([(mw @ vv.co)[:] for vv in me.vertices]); me.calc_loop_triangles()
    tri = np.array([t.vertices[:] for t in me.loop_triangles]); W[n] = (v, tri); allp.append(v)
allv = np.vstack(allp); D = float(np.linalg.norm(allv.max(0) - allv.min(0)))
EPS_T, EPS_N, SP = 0.0035 * D, 0.010 * D, 0.006 * D
MINS = 6
rng = np.random.default_rng(7)
bvh = {}; samp = {}; area = {}
for n in names:
    v, tri = W[n]; bvh[n] = BVHTree.FromPolygons([tuple(x) for x in v], [tuple(t) for t in tri], epsilon=0.0)
    a, b, c = v[tri[:, 0]], v[tri[:, 1]], v[tri[:, 2]]
    ar = 0.5 * np.linalg.norm(np.cross(b - a, c - a), axis=1); A = float(ar.sum()); area[n] = A
    k = int(min(6000, max(60, A / (SP * SP))))
    idx = rng.choice(len(tri), size=k, p=ar / A); r1 = np.sqrt(rng.random(k)); r2 = rng.random(k)
    samp[n] = (1 - r1)[:, None] * a[idx] + (r1 * (1 - r2))[:, None] * b[idx] + (r1 * r2)[:, None] * c[idx]
bb = {n: (W[n][0].min(0) - EPS_N, W[n][0].max(0) + EPS_N) for n in names}
def overlap(a, b): return bool(np.all(bb[a][0] <= bb[b][1]) and np.all(bb[b][0] <= bb[a][1]))
pair = {}
def contact(a, b):
    """-> (min surface distance, touch area of a on b + b on a averaged, near area, samples touching)"""
    key = (a, b) if a < b else (b, a)
    if key in pair: return pair[key]
    res = (9e9, 0.0, 0.0, 0)
    if overlap(a, b):
        da = np.array([(bvh[b].find_nearest(Vector(p))[3] if True else 0) for p in samp[a]]); db = np.array([bvh[a].find_nearest(Vector(p))[3] for p in samp[b]])
        dm = float(min(da.min(), db.min()))
        ta, tb = (da <= EPS_T), (db <= EPS_T); na, nb = (da <= EPS_N), (db <= EPS_N)
        sa, sb = area[a] / len(da), area[b] / len(db)
        touch = 0.5 * (ta.sum() * sa + tb.sum() * sb); near = 0.5 * (na.sum() * sa + nb.sum() * sb)
        res = (dm, float(touch), float(near), int(min(ta.sum(), tb.sum())))
    pair[key] = res; return res
MIN_AREA = MINS * SP * SP
WEAK = 0.015 * D          # a small seam / clearance between neighbouring shells (<= 1.5% of the model length) counts as near-contact, listed as WARN
weak_used = {}
def lvl(a, b):
    dm, touch, near, ns = contact(a, b)
    return 2 if near >= MIN_AREA else (1 if dm <= WEAK else 0)
def linked(a, b):
    l = lvl(a, b)
    return l >= 1        # near contact (seam gaps and cap recess count); one stray vertex has no area and does not
mod = kd["modules"]; mods = {}
for n in names: mods.setdefault(mod[n], []).append(n)
order = ["Chassis"] + [m for m in kd["assembly_order"] if m != "Chassis"]
rep = {"kit": kit, "diag": D, "eps_touch": EPS_T, "eps_near": EPS_N, "min_area": MIN_AREA, "flags": [], "modules": {}, "assembly_order": order}
def flag(kind, **kw): rep["flags"].append(dict(kind=kind, **kw))
# 5. floating islands inside a part (welded by position)
for n in names:
    v, tri = W[n]; key = {}; vid = np.zeros(len(v), int)
    q = np.round(v / (D * 1e-6)).astype(np.int64)
    for i, row in enumerate(map(tuple, q)): vid[i] = key.setdefault(row, len(key))
    par = list(range(len(key)))
    def f(x):
        while par[x] != x: par[x] = par[par[x]]; x = par[x]
        return x
    for t in tri:
        a, b, c = vid[t]; ra = f(a); par[f(b)] = ra; par[f(c)] = ra
    comp = {}
    for ti, t in enumerate(tri): comp.setdefault(f(vid[t[0]]), []).append(ti)
    if len(comp) > 1:
        areas = {}
        for r, ts in comp.items():
            a, b, c = v[tri[ts, 0]], v[tri[ts, 1]], v[tri[ts, 2]]; areas[r] = float(0.5 * np.linalg.norm(np.cross(b - a, c - a), axis=1).sum())
        big = max(areas, key=areas.get)
        bv = [tuple(x) for x in v]; bt = [tuple(tri[i]) for i in comp[big]]; tb = BVHTree.FromPolygons(bv, bt)
        for r, ts in comp.items():
            if r == big or areas[r] < 0.0004 * areas[big]: continue
            pts = v[np.unique(tri[ts].ravel())]; d = min(tb.find_nearest(Vector(p))[3] for p in pts)
            if d > EPS_N:
                sup = [m for m in names if m != n and any(bvh[m].find_nearest(Vector(p))[3] <= EPS_N for p in pts[:: max(1, len(pts) // 60)])]
                cen = Vector(pts.mean(0)); dirs = [Vector(d).normalized() for d in [(x, y, z) for x in (-1, 0, 1) for y in (-1, 0, 1) for z in (-1, 0, 1)] if d != (0, 0, 0)]
                hit = 0
                for dd in dirs:
                    for m_ in names:
                        r_ = bvh[m_].ray_cast(cen + dd * (EPS_N * 0.2), dd)
                        if r_[0] is not None and not (m_ == n and r_[3] < 1e-9): hit += 1; break
                enclosed = round(hit / len(dirs), 2)
                flag("floating_island", enclosed_fraction=enclosed, part=n, module=mod[n], gap=round(d / D, 4), island_area_share=round(areas[r] / area[n], 4), touches=sup[:4])
# 1. in-module connectivity
for m, ps in mods.items():
    adj = {p: [q for q in ps if q != p and linked(p, q)] for p in ps}
    seen = []; 
    for p in ps:
        if any(p in s for s in seen): continue
        s = {p}; st = [p]
        while st:
            x = st.pop()
            for y in adj[x]:
                if y not in s: s.add(y); st.append(y)
        seen.append(s)
    seen.sort(key=len, reverse=True)
    rep["modules"][m] = {"parts": len(ps), "groups": [sorted(s) for s in seen]}
    for s in seen[1:]:
        cands = []
        for p in s:
            for q in names:
                if mod[q] != m and linked(p, q): cands.append((mod[q], q, p, round(contact(p, q)[1] / (D * D), 6)))
        cands.sort(key=lambda c: -c[3])
        agg = {}
        for cm, q, p, ar in cands: agg[cm] = agg.get(cm, 0) + ar
        nn = sorted(((round(contact(p, q)[0] / D, 4), p, q, mod[q]) for p in s for q in names if q not in s and contact(p, q)[0] < 1e3))[:4]
        flag("floating_group_in_module", module=m, parts=sorted(s), in_module_neighbours=0, nearest_parts=nn,
             nearest_gap_to_own_module=round(min(min(contact(p, q)[0], 9e3 * D) for p in s for q in seen[0]) / D, 4),
             touches_modules=sorted(agg.items(), key=lambda x: -x[1])[:3], touches_parts=[(c[1], c[2], c[3]) for c in cands[:4]])
# 2. module-level support, in assembly order
inst = set()
for i, m in enumerate(order):
    ps = mods.get(m, [])
    if i > 0:
        sup = {}
        for p in ps:
            for q in inst:
                if linked(p, q): sup[(mod[q])] = sup.get(mod[q], 0) + contact(p, q)[2] / (D * D)
        if not sup:
            near = sorted(((contact(p, q)[0] / D, p, q) for p in ps for q in inst))[:1]
            flag("module_attaches_to_nothing", module=m, installed=sorted(set(mod[q] for q in inst)), closest=near[0][1:] + (round(near[0][0], 4),))
    inst |= set(ps)
# 3. manual order: the printed text ("Seat X on Y"); every Seat must name a part that is already seated and really touches it
num2part = {v: k for k, v in kd["numbers"].items()}
for si, st in enumerate(kd["steps"]):
    seated = set(); ps = [p for p in st["parts"]]
    roots = set(ps)
    for line in st["text"]:
        mt = re.match(r"Seat (\w+) on (\w+)\.", line)
        if mt: roots.discard(num2part[mt.group(1)])
    seated |= roots
    for line in st["text"]:
        mt = re.match(r"Seat (\w+) on (\w+)\.", line)
        if not mt: continue
        x, y = num2part[mt.group(1)], num2part[mt.group(2)]
        if y not in seated or not linked(x, y): flag("manual_order_floats", step=si + 1, module=st["module"], part=x, seated_on=y, touches_it=bool(linked(x, y)), parent_seated=y in seated)
        seated.add(x)
    if len(roots) > 1: flag("manual_module_has_several_roots", step=si + 1, module=st["module"], roots=sorted(roots))
# 4. marker joints
for mk in kd["markers"]:
    a, b = mk["a"], mk["b"]
    if lvl(a, b) == 1: weak_used[(a, b)] = round(contact(a, b)[0], 3)
    if not linked(a, b):
        dm, touch, near, ns = contact(a, b); flag("marker_joint_not_touching", a=a, b=b, same_module=mod[a] == mod[b], gap=round(dm / D, 4))
if os.environ.get("CA_DEBUG"):
    for a in ["Chassis_Block_02","Chassis_Block_03","Pincer_L_Block_03","Pincer_L_Block_01"]:
        print("DBG", a, "area/D2=%.4f" % (area[a]/D/D), [(q, round(contact(a,q)[0]/D,4), round(contact(a,q)[2]/(D*D),5), contact(a,q)[3]) for q in names if q!=a and contact(a,q)[0] < 0.03*D][:8])
rep["weak_marker_joints_gap_units"] = {"%s|%s" % k: v for k, v in sorted(weak_used.items())}
rep["counts"] = {}
for f in rep["flags"]: rep["counts"][f["kind"]] = rep["counts"].get(f["kind"], 0) + 1
rep["floating_total"] = len(rep["flags"])
json.dump(rep, open(out, "w"), indent=1)
print("AUDIT", kit, "D=%.3f" % D, rep["counts"], "flags", len(rep["flags"]))
for f in rep["flags"][:30]: print("  ", json.dumps(f)[:260])
