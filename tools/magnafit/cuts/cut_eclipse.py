"""blender -b -P cut_eclipse.py -- <outdir>
Planar-cut manufacture of the complete untouched Eclipse master. Output: <outdir>/eclipse_cuts.blend (one object per piece), report.json, connectors.json."""
import sys, os, json, time
HERE = os.path.dirname(os.path.abspath(__file__)); sys.path.insert(0, HERE); sys.path.insert(0, os.path.join(HERE, "..")); sys.path.insert(0, os.path.join(HERE, "..", "phase8"))
import bpy, bmesh, numpy as np
import mlib as M, p8lib as L, cutlib as C
from mathutils import Vector
out = sys.argv[sys.argv.index("--") + 1]; os.makedirs(out, exist_ok=True)
mo = M.load_master("nf05_eclipse"); me = mo.data; lab = np.load("build/fused/eclipse/labels.npy")
master = bmesh.new(); master.from_mesh(me); master.faces.ensure_lookup_table()
def module(label):
    b = master.copy(); b.faces.ensure_lookup_table(); bmesh.ops.delete(b, geom=[f for f in b.faces if lab[f.index] != label], context='FACES'); C.weld(b)
    for f in b.faces: f.material_index = 0
    return b
N = lambda *a: Vector(a).normalized()
def mir(v): return Vector((-v.x, v.y, v.z))
ARM_AX, LEG_AX, Z_AX = N(0.30, -0.10, -0.67), N(0.131, 0.065, -0.989), N(0, 0, -1)
# module: label, axis, [(piece name above the plane, s)], last piece name, parent, longitudinal-split candidates (piece -> normal kinds)
MODS = [
 dict(key="Torso", label=2, ax=Z_AX, cuts=[("Chest", 0.28), ("Abdomen", 0.48)], last="Pelvis", parent="root"),
 dict(key="Head", label=3, ax=Z_AX, cuts=[], last="Head", parent="Torso_Chest"),
 dict(key="Arm_L", label=0, ax=ARM_AX, cuts=[("Shoulder", 0.21), ("UpperArm", 0.33), ("Forearm", 0.59)], last="Hand", parent="Torso_Chest"),
 dict(key="Arm_R", label=1, ax=mir(ARM_AX), cuts=[("Shoulder", 0.21), ("UpperArm", 0.33), ("Forearm", 0.59)], last="Hand", parent="Torso_Chest"),
 dict(key="Leg_L", label=4, ax=LEG_AX, cuts=[("Thigh", 0.40), ("Knee", 0.68), ("Shin", 0.86), ("Ankle", 1.03)], last="Foot", parent="Torso_Pelvis"),
 dict(key="Leg_R", label=5, ax=mir(LEG_AX), cuts=[("Thigh", 0.40), ("Knee", 0.68), ("Shin", 0.86), ("Ankle", 1.03)], last="Foot", parent="Torso_Pelvis"),
]
LONG = {"Thigh": 1, "Shin": 1, "UpperArm": 1, "Forearm": 1, "Chest": 1, "Head": 1, "Pelvis": 1}   # try a longitudinal split of these
pieces = {}; report = dict(modules={}, cuts=[], longitudinal=[], failed=[]); conn = []; order = []; parents = {}
def connector(name_a, name_b, co, no, bm_piece):
    caps = [f for f in bm_piece.faces if f.material_index == 1 and all(abs((v.co - co).dot(no)) < 1e-5 for v in f.verts)]
    if not caps: return
    pts = np.array([f.calc_center_median()[:] for f in caps]); ar = np.array([f.calc_area() for f in caps])
    bnd = np.array([v.co[:] for e in bm_piece.edges if e.is_boundary or any(g.material_index == 0 for g in e.link_faces) for v in e.verts if all(abs((v.co - co).dot(no)) < 1e-5 for _ in (0,)) and any(g in caps for g in e.link_faces)])
    if len(bnd) == 0: return
    clr = np.array([np.min(np.linalg.norm(bnd - p, axis=1)) for p in pts]); i = int(np.argmax(clr))
    conn.append(dict(pieces=[name_a, name_b], plane_normal=[round(x, 5) for x in no], plane_point=[round(x, 5) for x in co], usable_area=round(float(ar.sum()), 6), mount_point=[round(float(x), 5) for x in pts[i]], mount_clearance_radius=round(float(clr[i]), 5)))
def do_module(m):
    t0 = time.time(); b = module(m["label"]); area0 = C.area(b); b, nb = C.close_open(b)
    if b is None: report["failed"].append((m["key"], nb)); return
    report.setdefault("trimmed_spike_area", {})[m["key"]] = C.LAST_TRIM[0]; area0 -= C.LAST_TRIM[0]
    ax = m["ax"]; smin = min(v.co.dot(ax) for v in b.verts); cur = b; names = []
    for nm, s in m["cuts"]:
        r = C.best_split(cur, ax * (s + smin), ax, [x * 0.01 for x in range(-4, 5)])
        if r is None: report["failed"].append((m["key"], f"cut {nm} {s}: no clean plane in window")); return
        _, res, off = r; up = [p for sd, p in res["pieces"] if not sd][0]; low = [p for sd, p in res["pieces"] if sd][0]
        name = f"{m['key']}_{nm}"; pieces[name] = up; names.append(name); report["cuts"].append(dict(between=[name, None], s=round(s + off, 3), shift=off, loops=res["loops"], cap_area=round(res["cap_area"], 5)))
        connector(name, None, ax * (s + off + smin), ax, up); conn[-1]["pieces"] = [name, None] if conn else None
        cur = low; report["cuts"][-1]["_idx"] = len(conn) - 1
    last = f"{m['key']}_{m['last']}"; pieces[last] = cur; names.append(last)
    for k, nm in enumerate(names[:-1]): report["cuts"][[i for i, c in enumerate(report["cuts"]) if c["between"][0] == nm][0]]["between"][1] = names[k + 1]
    for c in conn:
        if c["pieces"][1] is None and c["pieces"][0] in names: c["pieces"][1] = names[names.index(c["pieces"][0]) + 1]
    prev = m["parent"]
    for nm in names: parents[nm] = prev; prev = nm
    order.extend(names); report["modules"][m["key"]] = dict(pieces=names, exterior_area_original=area0, loops_capped=nb, seconds=round(time.time() - t0, 1))
    print("CUTLIB", m["key"], names, round(time.time() - t0, 1), "s", flush=True)
for m in MODS: do_module(m)
# longitudinal splits
def lateral(ax, kind):
    return (ax.cross(Vector((0, 1, 0))) if kind == 0 else ax.cross(Vector((1, 0, 0)))).normalized()
tried = {}
MINVOL = float(os.environ.get("MINVOL", "0"))   # fraction of the total piece volume; a longitudinal split that would make a half smaller than this is refused (0 = off)
TOTVOL = sum(abs(b.calc_volume()) for b in pieces.values())
for nm in list(pieces):
    short = nm.split("_", 2)[-1] if nm.count("_") >= 2 else nm.split("_")[-1]
    base = [k for k in LONG if nm.endswith("_" + k)]
    if not base: continue
    ax = [m for m in MODS if nm.startswith(m["key"])][0]["ax"]; bm = pieces[nm]
    cen = sum((v.co for v in bm.verts), Vector()) / len(bm.verts); best = None
    for kind in (0, 1):
        n = lateral(ax, kind) if abs(ax.z) < 0.999 else (Vector((1, 0, 0)) if kind == 0 else Vector((0, 1, 0)))
        ps = [v.co.dot(n) for v in bm.verts]; w = max(ps) - min(ps); c0 = cen.dot(n)
        r = C.best_split(bm, n * c0, n, [w * x for x in (-0.12, -0.08, -0.04, 0.0, 0.04, 0.08, 0.12)], balance=0.3)
        if r is None: continue
        if best is None or r[0] < best[0][0]:
            if best: [p.free() for _, p in best[0][1]["pieces"]]
            best = (r, n, kind)
        else: [p.free() for _, p in r[1]["pieces"]]
    if best is None or best[0][1]["loops"] > 2:
        report["longitudinal"].append(dict(piece=nm, accepted=False, reason="no clean balanced plane" if best is None else f"section has {best[0][1]['loops']} loops"))
        if best: [p.free() for _, p in best[0][1]["pieces"]]
        continue
    (key, res, off), n, kind = best
    if MINVOL > 0:
        vs = [abs(p.calc_volume()) for _, p in res["pieces"]]
        if min(vs) < MINVOL * TOTVOL:
            report["longitudinal"].append(dict(piece=nm, accepted=False, reason=f"half too small ({min(vs)/TOTVOL:.4f} of model volume)")); [p.free() for _, p in res["pieces"]]; continue
    a = [p for s, p in res["pieces"] if s][0]; bpc = [p for s, p in res["pieces"] if not s][0]
    del pieces[nm]; na, nb_ = nm + "_A", nm + "_B"; pieces[na] = a; pieces[nb_] = bpc
    co = n * cen.dot(n) + n * off; connector(na, nb_, co, n, a)
    report["longitudinal"].append(dict(piece=nm, accepted=True, normal=[round(x, 4) for x in n], offset=round(off, 4), loops=res["loops"], cap_area=round(res["cap_area"], 5)))
    i = order.index(nm); order[i:i + 1] = [na, nb_]; parents[na] = parents.pop(nm); parents[nb_] = parents[na]
    for k, v in list(parents.items()):
        if v == nm: parents[k] = na
    print("CUTLIB longitudinal", nm, "->", na, nb_, "loops", res["loops"], flush=True)
# objects + validation
ext_total = 0.0; rows = {}
for nm in order:
    bm = pieces[nm]; ok = C.is_closed_manifold(bm) and len(C.components(bm)) == 1
    ea = C.area(bm, 0); ca = C.area(bm, 1); ext_total += ea
    rows[nm] = dict(faces=len(bm.faces), exterior_area=round(ea, 6), cap_area=round(ca, 6), closed_manifold_connected=ok, parent=parents[nm])
    o = L.make_obj(bm, nm)
orig = sum(v["exterior_area_original"] for v in report["modules"].values())
report["pieces"] = rows; report["count"] = len(order); report["exterior_area_ratio"] = ext_total / orig if orig else None
json.dump(dict(report=report, order=order), open(os.path.join(out, "report.json"), "w"), indent=1)
json.dump(conn, open(os.path.join(out, "connectors.json"), "w"), indent=1)
print("CUTLIB pieces", len(order), "exterior ratio", report["exterior_area_ratio"], "failed", report["failed"], "bad", [n for n, r in rows.items() if not r["closed_manifold_connected"]])
bpy.ops.wm.save_as_mainfile(filepath=os.path.abspath(os.path.join(out, "eclipse_cuts.blend")))
