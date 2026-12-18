"""NEURAL FRAME stage 5: part tree + connectors on the curved cut walls (T-pins for armour and fixed joins, axles at the
articulation joints), cut with exact Booleans. Rules and sizes follow tools/dino/cut.py (Connector system V2).

  blender -b -P tools/mecha/nf_connect.py -- <pieces.blend> <in.glb> <analysis_dir> <outdir>
Writes outdir/parts.blend, outdir/parts.glb (no images), outdir/report.json (dino format: modules, joints, parts) so that
tools/dino/order.py and tools/mecha/nf_export.py run on it.

Tree: module chain pelvis <- chest <- head / upper arm <- forearm <- hand ; pelvis <- thigh <- shin <- foot. Each module
joins its parent module through its biggest contact (that joint is an AXLE: the articulation joints), every other piece
joins the module piece it touches most (max-contact spanning tree from that entry piece) with a T-PIN.
T-pin = a T-section pin (stem + cross bar) so the part can only go on one way and cannot turn; two of them where the
contact is wide enough, like a model-kit armour plate. Fallback: round peg, then a small round key.
"""
import sys, os, json, math, time
import numpy as np
import bpy, bmesh
from mathutils import Vector
from mathutils.bvhtree import BVHTree

argv = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else sys.argv[1:]
BLEND, GLB, ADIR, OUT = (os.path.abspath(a) for a in argv[:4])
os.makedirs(OUT, exist_ok=True); open(os.path.join(OUT, ".gdignore"), "w").close()
T0 = time.time()
def log(*a): print("[%6.1fs]" % (time.time() - T0), *a, flush=True)
CLEAR = 0.0008                                           # socket clearance (model is 1.9 tall), as tools/dino/cut.py

cutrep = json.load(open(os.path.join(os.path.dirname(BLEND), "cut_report.json")))
GREY_UV = tuple(cutrep["grey_uv"])
segrep = json.load(open(os.path.join(ADIR, "parts.json")))
INFO = {p["n"]: p for p in segrep["parts"]}

bpy.ops.wm.open_mainfile(filepath=BLEND)
SC = bpy.context.scene
P = {int(o.name.split("_")[0]): o for o in SC.objects if o.type == "MESH"}
MAT = next(iter(P.values())).data.materials[0]

# ------------------------------------------------------------------ names: Torso_Armour_2, Arm_R_Upper_Frame_1, Leg_L_Foot_Armour_3, Arm_R_Hand
BASE = {"head": "Head", "chest": "Torso", "pelvis": "Pelvis", "upperarm": "Arm_{s}_Upper", "forearm": "Arm_{s}_Fore", "hand": "Arm_{s}_Hand",
        "thigh": "Leg_{s}_Thigh", "shin": "Leg_{s}_Shin", "foot": "Leg_{s}_Foot"}
GROUP = {"head": "Head", "chest": "Chassis", "pelvis": "Chassis", "upperarm": "Arm {s}", "forearm": "Arm {s}", "hand": "Arm {s}",
         "thigh": "Leg {s}", "shin": "Leg {s}", "foot": "Leg {s}"}
PARENT_MOD = {"chest": "pelvis", "head": "chest", "upperarm": "chest", "forearm": "upperarm", "hand": "forearm",
              "thigh": "pelvis", "shin": "thigh", "foot": "shin"}
JOINT = {"chest": "waist", "head": "neck", "upperarm": "shoulder", "forearm": "elbow", "hand": "wrist", "thigh": "hip", "shin": "knee", "foot": "ankle"}
def split_mod(m): return (m[:-2], m[-1]) if m[-2:] in ("_R", "_L") else (m, "")
ARMOUR = {n for n, p in INFO.items() if p.get("armour", p["colour"] in ("cream", "tan"))}   # nf_segment.py decides; old files: by name
names = {}
groups = {}
for n, p in INFO.items():
    m, s = split_mod(p["module"]); kind = "" if m == "hand" else ("Armour" if n in ARMOUR else "Frame")
    groups.setdefault((m, s, kind), []).append(n)
for (m, s, kind), ns in groups.items():
    ns.sort(key=lambda n: (-round(INFO[n]["centroid"][2] / 0.02), INFO[n]["centroid"][1]))
    for k, n in enumerate(ns, 1):
        names[n] = BASE[m].format(s=s) + ("" if not kind else "_%s_%d" % (kind, k))
for n, o in P.items(): o.name = o.data.name = names[n]
NAME2N = {v: k for k, v in names.items()}
def mod_of(n): return split_mod(INFO[n]["module"])

# ------------------------------------------------------------------ geometry helpers
def arrays(o):
    me = o.data
    v = np.empty(len(me.vertices) * 3); me.vertices.foreach_get("co", v); v = v.reshape(-1, 3)
    ls = np.empty(len(me.polygons), np.int64); me.polygons.foreach_get("loop_start", ls)
    lt = np.empty(len(me.polygons), np.int64); me.polygons.foreach_get("loop_total", lt)
    lv = np.empty(len(me.loops), np.int64); me.loops.foreach_get("vertex_index", lv)
    c = np.empty(len(me.polygons) * 3); me.polygons.foreach_get("center", c); c = c.reshape(-1, 3)
    nn = np.empty(len(me.polygons) * 3); me.polygons.foreach_get("normal", nn); nn = nn.reshape(-1, 3)
    a = np.empty(len(me.polygons)); me.polygons.foreach_get("area", a)
    orig = np.empty(len(me.polygons), np.int32); me.attributes["nf_orig"].data.foreach_get("value", orig)
    return dict(v=v, ls=ls, lt=lt, lv=lv, c=c, n=nn, a=a, orig=orig)
def bvh(o): return BVHTree.FromObject(o, bpy.context.evaluated_depsgraph_get())
def inside(t, q):
    hits = 0; o = Vector(q); d = Vector((0.5773, 0.5772, 0.5775)).normalized()
    for _ in range(200):
        h = t.ray_cast(o, d)
        if h[0] is None: break
        hits += 1; o = h[0] + d * 1e-6
    return hits % 2 == 1

A = {n: arrays(o) for n, o in P.items()}
TR = {n: bvh(o) for n, o in P.items()}

# ------------------------------------------------------------------ contacts: cap faces of a lying on / just inside b
def contact(a, b):
    d = A[a]; cap = np.nonzero(d["orig"] == 0)[0]; out = []
    t = TR[b]
    for f in cap:
        h = t.find_nearest(Vector(d["c"][f]), 0.0022)
        if h[0] is not None and Vector(d["n"][f]).dot(h[1]) < -0.3: out.append(f)
    return np.array(out, np.int64)
pairs = {}
for n, p in INFO.items():
    for m in p["neighbours"]:
        if m > n:
            fa = contact(n, m); fb = contact(m, n)
            ar = (A[n]["a"][fa].sum() + A[m]["a"][fb].sum()) / 2
            if ar > 0: pairs[(n, m)] = (ar, fa, fb)
log("contact pairs", len(pairs))
def carea(a, b): return pairs.get((min(a, b), max(a, b)), (0,))[0]
def cfaces(child, parent):
    k = (min(child, parent), max(child, parent))
    return pairs[k][1] if child == k[0] else pairs[k][2]

# ------------------------------------------------------------------ tree
mods = {}
for n in INFO: mods.setdefault(mod_of(n), []).append(n)
root = max(mods[("pelvis", "")], key=lambda n: INFO[n]["volume_cm3"])
parent = {}; ptype = {}
def grow(start, members):
    inn = {start}
    while len(inn) < len(members):
        best = max(((carea(a, b), b, a) for a in inn for b in members if b not in inn), default=(0, None, None))
        if best[0] <= 0: break
        parent[best[1]] = best[2]; ptype[best[1]] = "tpin"; inn.add(best[1])
    return inn
reached = grow(root, mods[("pelvis", "")])
todo = [("chest", ""), ("head", "")] + [(m, s) for s in ("R", "L") for m in ("upperarm", "forearm", "hand", "thigh", "shin", "foot")]
for key in todo:
    m, s = key; pk = (PARENT_MOD[m], s if PARENT_MOD[m] not in ("chest", "pelvis") else "")
    w = lambda a, b: carea(a, b) * (1.0 if a not in ARMOUR and b not in ARMOUR else 0.25)   # articulation axles go frame to frame
    best = max(((w(a, b), a, b) for a in mods[key] for b in mods[pk]), default=(0, None, None))
    assert best[0] > 0, ("module not touching its parent module", key, pk)
    parent[best[1]] = best[2]; ptype[best[1]] = "axle"
    reached |= grow(best[1], mods[key])
for n in INFO:                                           # pieces that only touch another module join their biggest neighbour
    if n != root and n not in parent:
        b = max(INFO[n]["neighbours"], key=lambda m: carea(n, m)); parent[n] = b; ptype[n] = "tpin"
        log("note: %s joins %s (no contact inside its module)" % (names[n], names[b]))
def depth(n): return 0 if n == root else 1 + depth(parent[n])
log("tree: %d joints, max depth %d, axles %d" % (len(parent), max(depth(n) for n in INFO), sum(t == "axle" for t in ptype.values())))

# ------------------------------------------------------------------ connector geometry
def t_section(r, g=0.0):
    """T cross-section of half-size r grown by g (bar on top, stem below), absolute 2D points CCW"""
    s, b0 = 0.32 * r + g, 0.38 * r - g
    return [(-s, -r - g), (s, -r - g), (s, b0), (r + g, b0), (r + g, r + g), (-r - g, r + g), (-r - g, b0), (-s, b0)]
def round_section(r, g=0.0): return [((r + g) * math.cos(i * math.tau / 24), (r + g) * math.sin(i * math.tau / 24)) for i in range(24)]
SECTION = {"tpin": t_section, "axle": round_section, "peg": round_section}
DIAG = {"tpin": math.sqrt(2.0), "axle": 1.0, "peg": 1.0}
def frame2(n, spin):
    u = n.orthogonal().normalized(); v = n.cross(u); c, s = math.cos(spin), math.sin(spin)
    return u * c + v * s, -u * s + v * c
def solid(q, n, spin, rings):
    """extrusion along n of 2D sections: rings = [(t, [(x, y), ...]), ...]"""
    u, v = frame2(n, spin); nb = bmesh.new()
    R_ = [[nb.verts.new(q + n * t + u * x + v * y) for x, y in pts] for t, pts in rings]
    k = len(rings[0][1])
    f0 = nb.faces.new(list(reversed(R_[0]))); f1 = nb.faces.new(R_[-1])
    for i in range(len(R_) - 1):
        for j in range(k): nb.faces.new([R_[i][j], R_[i][(j + 1) % k], R_[i + 1][(j + 1) % k], R_[i + 1][j]])
    bmesh.ops.triangulate(nb, faces=[f0, f1])
    bmesh.ops.recalc_face_normals(nb, faces=nb.faces)
    me = bpy.data.meshes.new("conn"); nb.to_mesh(me); nb.free()
    me.uv_layers.new(name=P[root].data.uv_layers.active.name)
    me.uv_layers.active.data.foreach_set("uv", np.tile(np.array(GREY_UV), len(me.loops)))
    me.materials.append(MAT)
    o = bpy.data.objects.new("conn", me); SC.collection.objects.link(o); return o
def stats(o):
    b = bmesh.new(); b.from_mesh(o.data); r = (sum(1 for e in b.edges if not e.is_manifold), b.calc_volume(signed=True)); b.free(); return r
def boolean(target, tool, op):
    """Boolean, checked: stays manifold and the volume moves by about the tool's volume, else the next solver;
    False (mesh untouched) if none passes. The tool is always removed."""
    nm0, v0 = stats(target); _, vt = stats(tool); ok = False
    for solver, self_ in (("EXACT", False), ("EXACT", True), ("MANIFOLD", False)):
        keep = target.data.copy()
        md = target.modifiers.new("b", "BOOLEAN"); md.operation = op; md.solver = solver; md.object = tool
        if solver == "EXACT": md.material_mode = "TRANSFER"; md.use_self = self_
        bpy.context.view_layer.objects.active = target; bpy.ops.object.modifier_apply(modifier="b")
        nm1, v1 = stats(target); dv = (v1 - v0) * (1 if op == "UNION" else -1)
        ok = nm1 <= nm0 and -0.05 * abs(vt) - 1e-9 <= dv <= 1.05 * abs(vt) + 1e-9 and v1 > 0
        if ok and solver == "MANIFOLD" and len(target.data.polygons) and "nf_orig" not in target.data.attributes: ok = False
        if ok: bpy.data.meshes.remove(keep); break
        old = target.data; target.data = keep; bpy.data.meshes.remove(old)
        log("  boolean rejected", target.name, op, solver, self_, "nm %d->%d vol %.2f->%.2f cm3 tool %.2f" % (nm0, nm1, v0 * 1e6, v1 * 1e6, vt * 1e6))
    bpy.data.objects.remove(tool); return ok
def connect(child, par, qs, nn, spin, sh, r, dep, anc):
    """sockets in the parent, pins on the child, all or nothing"""
    kc, kp = P[child].data.copy(), P[par].data.copy(); ch = 0.18 * r; sec = SECTION[sh]
    for qq in qs:
        hole = solid(qq, nn, spin, [(-0.0012, sec(r, CLEAR + ch)), (ch, sec(r, CLEAR)), (dep + 0.0016, sec(r, CLEAR))])
        pin = solid(qq, nn, spin, [(-anc, sec(r)), (dep - ch, sec(r)), (dep, sec(r, -ch))])
        if not boolean(P[par], hole, "DIFFERENCE") or not boolean(P[child], pin, "UNION"):
            try: bpy.data.objects.remove(pin)
            except ReferenceError: pass
            for o, k in ((P[child], kc), (P[par], kp)):
                old = o.data; o.data = k; bpy.data.meshes.remove(old)
            return False
    bpy.data.meshes.remove(kc); bpy.data.meshes.remove(kp); return True

def room(ct, pt, q, n, spin, shape, r, depth_, anchor):
    """socket fits inside the parent with a wall all round and below its floor; the pin root sits inside the child"""
    u, v = frame2(n, spin); wall = max(0.0032, 0.22 * r)
    pts = SECTION[shape](r)
    ring = pts if len(pts) <= 8 else pts[::3]
    for x, y in ring:
        off = u * x + v * y; reach = off.length; off = off.normalized()
        for s in (0.0015, depth_ * 0.55, depth_ + wall):
            if not inside(pt, q + off * (reach + wall) + n * s): WHY["wall%.0f" % (s / max(depth_, 1e-9) * 2)] += 1; return False
        if not inside(ct, q + off * (reach + 0.0007) - n * anchor): WHY["root"] += 1; return False
    if not inside(pt, q + n * (depth_ + wall)): WHY["floor"] += 1; return False
    return True
import collections; WHY = collections.Counter()
def fit(ct, pt, q, n, spin, shape, want, small=False):
    diag = DIAG[shape]
    for k in (1.0, 0.85, 0.72, 0.6, 0.5, 0.42):
        r = max(want * k, 0.0036 if small else 0.0045)
        for f in (2.2, 1.7, 1.35, 1.12):
            dep = min(max(r * diag * f, 0.007 if small else 0.012), 0.045); anc = 0.003 if small else max(0.004, 0.3 * dep)
            if dep < r * diag * 1.08: continue
            if room(ct, pt, q, n, spin, shape, r, dep, anc): return (r, dep, anc)
    return None

def patch_frame(child, faces):
    """contact patch of child as plain arrays (taken before any Boolean changes the face indices)"""
    d = A[child]; c = np.average(d["c"][faces], 0, d["a"][faces])
    # rim = edges used once among the contact faces; clearance of each candidate point from that rim
    me = P[child].data; cnt = {}
    for f in faces:
        for k in me.polygons[int(f)].edge_keys: cnt[k] = cnt.get(k, 0) + 1
    rim = np.array([[d["v"][a], d["v"][b]] for (a, b), c_ in cnt.items() if c_ == 1]) if cnt else np.zeros((0, 2, 3))
    cand = d["c"][faces]
    if len(cand) > 600: cand = cand[np.linspace(0, len(cand) - 1, 600).astype(int)]
    if len(rim):
        a_, b_ = rim[:, 0], rim[:, 1]; ab = b_ - a_
        t = np.clip(((cand[:, None] - a_[None]) * ab[None]).sum(2) / np.maximum((ab * ab).sum(1), 1e-12)[None], 0, 1)
        clr = np.linalg.norm(cand[:, None] - (a_[None] + t[..., None] * ab[None]), axis=2).min(1)
    else: clr = np.full(len(cand), 0.02)
    return dict(c=c, cand=cand, clr=clr, fc=d["c"][faces], fn=d["n"][faces], fa=d["a"][faces])

def local_axis(pa, q, rad):
    dist = np.linalg.norm(pa["fc"] - q, axis=1); w = dist < max(rad, 0.006)
    if w.sum() < 3: w = np.argsort(dist)[:6]
    nn = (pa["fn"][w] * pa["fa"][w][:, None]).sum(0)
    return Vector(nn / max(np.linalg.norm(nn), 1e-12))
def long_dir(pa, n):
    pts = pa["fc"] - pa["fc"].mean(0)
    u, v = frame2(n, 0.0); xy = np.stack([pts @ np.array(u), pts @ np.array(v)], 1)
    if len(xy) < 3: return 0.0
    w, e = np.linalg.eigh(xy.T @ xy); ev = e[:, 1]
    return math.atan2(ev[1], ev[0]) + math.pi / 2          # T bar across the long direction would stick out: bar along it

def twin_of(n):
    m, s = mod_of(n)
    if not s: return None
    want = {"R": "L", "L": "R"}[s]; c = np.array(INFO[n]["centroid"]) * np.array([-1, 1, 1])
    cands = [k for k in mods[(m, want)]]
    k = min(cands, key=lambda k: np.linalg.norm(np.array(INFO[k]["centroid"]) - c))
    return k if np.linalg.norm(np.array(INFO[k]["centroid"]) - c) < 0.03 else None

PATCH = {n: patch_frame(n, cfaces(n, parent[n])) for n in parent if len(cfaces(n, parent[n]))}
# fallback parents for T-pin joints: every other contact of >= 5 cm2 inside the same module, patched before any Boolean (face indices go stale)
ALT = {}
for n in parent:
    if ptype[n] != "tpin": continue
    for m in INFO[n]["neighbours"]:
        if m != parent[n] and mod_of(m) == mod_of(n) and carea(n, m) >= 5e-4 and len(cfaces(n, m)): ALT[(n, m)] = patch_frame(n, cfaces(n, m))
joints = []; done = {}
def attempt(n, par, shape0, j, pa):
    ct, pt = TR[n], TR[par]
    c, cand, clr = pa["c"], pa["cand"], pa["clr"]
    want = min(0.016 if shape0 == "tpin" else 0.022, max(0.006, float(clr.max()) * 0.5))
    tw = twin_of(n)
    if shape0 == "axle" and tw in done: want = min(want, done[tw]["radius"])   # left axle no bigger than its right twin
    ranked = np.argsort(-(np.minimum(clr, want * 1.6) - 0.3 * np.linalg.norm(cand - c, axis=1)))[:(60 if shape0 == "axle" else 14)]   # axles carry the pose: search harder
    tries = []
    if tw is not None and tw in done:
        g = done[tw]; q0 = Vector(g["point"]) * 1; q0.x = -q0.x
        h = ct.find_nearest(q0, 0.02 if shape0 == "axle" else 0.008)
        if h[0] is not None: tries.append((Vector(h[0]), Vector((-g["axis"][0], g["axis"][1], g["axis"][2])), math.pi - g["spin"], g["shape"], g["radius"]))
    for i in ranked:
        q = Vector(cand[i]); nn = local_axis(pa, cand[i], want * 1.5)
        tries.append((q, nn, long_dir(pa, nn), shape0, want))
    found = []
    for shape in ([shape0, "peg"] if shape0 == "tpin" else [shape0]):
        for k, (q, nn, spin, sh, wnt) in enumerate(tries):
            twin = tw is not None and tw in done and k == 0
            if not twin: sh = shape
            got = fit(ct, pt, q, nn, spin, sh, wnt)
            if got: found.append((got[0] * DIAG[sh] - 0.012 * (q - Vector(c)).length / 0.05 + (1.0 if twin else 0.0), q, nn, spin, sh, got))
        if found: break
    if not found:                                        # thin joint: a short small key rather than nothing
        for i in np.argsort(-clr)[:40]:
            q = Vector(cand[i]); nn = local_axis(pa, cand[i], 0.006)
            got = fit(ct, pt, q, nn, 0.0, "peg", min(0.0065, max(0.0036, float(clr[i]) * 0.6)), small=True)
            if got: found.append((0, q, nn, 0.0, "peg", got))
            if len(found) >= 4: break
    if not found: log("  room failures", dict(WHY))
    WHY.clear(); best = None
    for cand_ in sorted(found, key=lambda f: -f[0])[:5]:
        _, q, nn, spin, sh, (r, dep, anc) = cand_
        pegs = [q]
        if sh == "tpin" and float(clr.max()) >= 0.010:   # wide contact: a second T-pin, like a model-kit armour plate
            for i in np.argsort(-np.linalg.norm(cand - np.array(q), axis=1)):
                q2 = Vector(cand[i])
                if (q2 - q).length < max(3.4 * r, 0.03) or abs((q2 - q).dot(nn)) > 0.004: continue
                if clr[i] >= r * 1.1 and room(ct, pt, q2, nn, spin, sh, r, dep, anc): pegs.append(q2); break
        if not connect(n, par, pegs, nn, spin, sh, r, dep, anc):
            if len(pegs) == 1 or not connect(n, par, pegs[:1], nn, spin, sh, r, dep, anc): continue
            pegs = pegs[:1]
        best = cand_; break
    if not best: log("NO PEG", names[n], "->", names[par], "contact %.1f cm2, %d candidates" % (carea(n, par) * 1e4, len(found))); return False
    _, q, nn, spin, sh, (r, dep, anc) = best
    TR[par] = bvh(P[par]); TR[n] = bvh(P[n])
    j["peg"] = dict(point=list(q), axis=list(nn), radius=r, depth=dep, anchor=anc, shape=sh, spin=spin,
                    marker_radius=r * DIAG[sh], count=len(pegs), second=[list(x) for x in pegs[1:]])
    done[n] = j["peg"]
    log("%-5s %-24s -> %-24s r %.4f depth %.4f x%d" % (sh, names[n], names[par], r, dep, len(pegs)))
    return True

order_ = sorted(parent, key=lambda n: (ptype[n] != "axle", mod_of(n)[1] == "L", n))   # axles first (their roots need room before any socket), right side first, the left mirrors it
for n in order_:
    par = parent[n]; shape0 = ptype[n]
    j = dict(child=names[n], parent=names[par], kind=shape0, joint=JOINT.get(mod_of(n)[0]) if shape0 == "axle" else None,
             contact_area=float(carea(n, par)), peg=None); joints.append(j)
    if n not in PATCH: log("no contact faces", names[n], "->", names[par]); continue
    attempt(n, par, shape0, j, PATCH[n])
ID = {v: k for k, v in names.items()}
def subtree(n):
    out = {n}; grow_ = True
    while grow_:
        grow_ = False
        for k, v in parent.items():
            if v in out and k not in out: out.add(k); grow_ = True
    return out
for j in [j for j in joints if not j["peg"] and j["kind"] == "tpin"]:   # thin or cramped contact: re-hang the piece on its next-best contact
    n = ID[j["child"]]; below = subtree(n)
    for m in sorted([m for (a, m) in ALT if a == n and m not in below], key=lambda m: -carea(n, m)):
        log("  retry", names[n], "->", names[m], "contact %.1f cm2" % (carea(n, m) * 1e4))
        if attempt(n, m, "tpin", j, ALT[(n, m)]):
            parent[n] = m; j.update(parent=names[m], contact_area=float(carea(n, m)), refit=True); break

# ------------------------------------------------------------------ original normals back onto the original faces
bpy.ops.import_scene.gltf(filepath=GLB)
src = [o for o in bpy.context.selected_objects if o.type == "MESH"][0]; sme = src.data
CN = np.empty(len(sme.loops) * 3); sme.corner_normals.foreach_get("vector", CN); CN = CN.reshape(-1, 3)
SLV = np.empty(len(sme.loops), np.int64); sme.loops.foreach_get("vertex_index", SLV)
SV = np.empty(len(sme.vertices) * 3); sme.vertices.foreach_get("co", SV); SV = SV.reshape(-1, 3)
SFL = np.empty(len(sme.polygons), np.int64); sme.polygons.foreach_get("loop_start", SFL)
SB = BVHTree.FromPolygons([tuple(v) for v in SV], [tuple(SLV[s:s + 3]) for s in SFL])
bpy.data.objects.remove(src)
def restore(o):
    d = arrays(o); out = np.repeat(d["n"], d["lt"], axis=0)
    cap = np.nonzero(d["orig"] == 0)[0]
    if len(cap):
        vn = np.zeros((len(d["v"]), 3)); cl = np.concatenate([np.arange(d["ls"][f], d["ls"][f] + d["lt"][f]) for f in cap]); cf = np.repeat(cap, d["lt"][cap])
        np.add.at(vn, d["lv"][cl], d["n"][cf] * d["a"][cf][:, None]); vn /= np.maximum(np.linalg.norm(vn, axis=1, keepdims=True), 1e-12)
        ok = (vn[d["lv"][cl]] * d["n"][cf]).sum(1) > 0.5; out[cl[ok]] = vn[d["lv"][cl[ok]]]
    for f in np.nonzero(d["orig"])[0]:
        for li in range(d["ls"][f], d["ls"][f] + d["lt"][f]):
            p = d["v"][d["lv"][li]]; g = SB.find_nearest(Vector(p))[2]; s0 = SFL[g]; tri = SV[SLV[s0:s0 + 3]]
            w = np.linalg.lstsq(np.array([tri[0] - tri[2], tri[1] - tri[2]]).T, p - tri[2], rcond=None)[0]
            w = np.clip(np.array([w[0], w[1], 1 - w[0] - w[1]]), 0, 1); nr = (CN[s0:s0 + 3] * w[:, None]).sum(0)
            out[li] = nr / max(np.linalg.norm(nr), 1e-12)
    o.data.normals_split_custom_set(out.tolist())

# ------------------------------------------------------------------ validation, report, files
report = dict(modules={names[n]: GROUP[mod_of(n)[0]].format(s=mod_of(n)[1]) for n in INFO}, joints=joints, parts={}, root=names[root])
for n, o in P.items():
    b = bmesh.new(); b.from_mesh(o.data)
    nm = sum(1 for e in b.edges if not e.is_manifold); vol = b.calc_volume(signed=True); b.free()
    report["parts"][names[n]] = dict(triangles=len(o.data.polygons), open_edges=nm, volume=vol, number=n)
    restore(o)
G = [j for j in joints if j["peg"]]
report["connector_checks"] = dict(joints=len(joints), pegs=len(G), no_peg=[j["child"] for j in joints if not j["peg"]],
    shapes={s: sum(j["peg"]["shape"] == s for j in G) for s in ("tpin", "axle", "peg")}, double=sum(j["peg"]["count"] > 1 for j in G),
    planned_tpin_got_peg=[j["child"] for j in G if j["kind"] == "tpin" and j["peg"]["shape"] != "tpin"],
    non_manifold=[k for k, p in report["parts"].items() if p["open_edges"]])
log("CHECKS", json.dumps(report["connector_checks"]))
json.dump(report, open(os.path.join(OUT, "report.json"), "w"), indent=1)
for o in [o for o in SC.objects if o.type != "MESH" or o.name not in report["parts"]]: bpy.data.objects.remove(o)
bpy.ops.export_scene.gltf(filepath=os.path.join(OUT, "parts.glb"), export_image_format="NONE")
bpy.ops.file.pack_all()
bpy.ops.wm.save_as_mainfile(filepath=os.path.join(OUT, "parts.blend"))
log("done")
