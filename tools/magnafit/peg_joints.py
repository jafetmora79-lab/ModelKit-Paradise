"""Real pins and drilled holes for installed kits whose joints have none (marker "geometry": false).
  blender -b -P tools/magnafit/peg_joints.py -- <kit> <repo> <outdir> [Part:Parent ...]
Reads the installed GLBs and kit data, writes new ones to <outdir>; the repo is not touched.
For each joint a site is searched on the hidden mating surface: flat enough, covered by the child part when assembled, solid behind
the pin and around the hole. The child gets a chamfered round pin, the parent a hole that is really cut into its surface (only
faces inside the hole are removed; every other polygon keeps its shape, UVs and normals). Large joints get a second pin against
twisting. Sites are mirrored left to right where the parts allow it. Joints without a safe site stay as they are and are listed."""
import bpy, bmesh, sys, os, json, re, math, random
from mathutils import Vector, Matrix
from mathutils.bvhtree import BVHTree

KIT, REPO, OUT = sys.argv[sys.argv.index("--") + 1:][:3]
JOIN = dict(x.split(":") for x in sys.argv[sys.argv.index("--") + 4:])       # optional "Part:Parent": use this parent for the part
os.makedirs(OUT, exist_ok=True); random.seed(5)
A = os.path.join(REPO, "assets", "kits", KIT)
SRC = open(os.path.join(REPO, "scripts", KIT + "_kitdata.gd"), encoding="utf-8").read()
MT = re.search(r'"""(.*?)"""', SRC, re.S); kd = json.loads(MT.group(1))
RADII = (0.15, 0.125, 0.1, 0.08, 0.065, 0.05, 0.04, 0.032)
FINE = (0.026, 0.021, 0.017, 0.013)           # thin parts only (feathers, blades), after everything else failed
SIDES = 20; CLEAR = 1.1                       # hole radius / pin radius
GAP = 0.16                                    # widest space a pin may bridge

bpy.ops.wm.read_factory_settings(use_empty=True)
bpy.ops.import_scene.gltf(filepath=os.path.join(A, KIT + "_blockout.glb"))
part = {o.name: o for o in bpy.data.objects if o.type == "MESH"}
for n, o in part.items(): o.name = "B|" + n
bpy.ops.import_scene.gltf(filepath=os.path.join(A, KIT + "_parts_flat.glb"))
flat = {o.name: o for o in bpy.data.objects if o.type == "MESH" and not o.name.startswith("B|")}
assert set(part) == set(flat), set(part) ^ set(flat)


class Solid:
    def __init__(s, ob):
        me = ob.data; me.calc_loop_triangles()
        s.co = [v.co.copy() for v in me.vertices]; s.tri = [tuple(t.vertices) for t in me.loop_triangles]
        s.bvh = BVHTree.FromPolygons(s.co, s.tri)
        s.size = sorted(max(c[i] for c in s.co) - min(c[i] for c in s.co) for i in range(3))

    def wind(s, p, d):
        w = 0; o = p.copy()
        for _ in range(60):
            h, n, i, t = s.bvh.ray_cast(o, d)
            if h is None: break
            w += 1 if n.dot(d) > 0 else -1; o = h + d * 1e-5
        return w

    DIRS = [Vector(v).normalized() for v in ((.31, .87, .38), (-.72, .21, .66), (.11, -.52, -.85))]

    def inside(s, p):
        c = 0
        for i, d in enumerate(s.DIRS):
            c += s.wind(p, d) >= 1
            if c == 2: return True
            if i - c >= 1: return False
        return False


S = {n: Solid(o) for n, o in part.items()}
used = {n: [] for n in part}                  # (point, axis, radius, length) of pins and holes already in a part


def frame(d):
    u = d.cross(Vector((0, 0, 1)) if abs(d.z) < 0.9 else Vector((1, 0, 0))).normalized(); return u, d.cross(u)


def ring(c, d, r, k=8):
    u, v = frame(d); return [c + (u * math.cos(t) + v * math.sin(t)) * r for t in (2 * math.pi * i / k for i in range(k))]


def clash(n, p, d, r, L):
    for q, e, r2, L2 in used[n]:
        for i in range(5):
            x = p + d * L * i / 4
            k = max(0.0, min(L2, (x - q).dot(e)))
            if (x - q - e * k).length < 1.25 * (r + r2) + 0.01: return True
    return False


def site(ch, pa, p, d, r):
    """pin of radius r at parent surface point p along d (into the parent), or None"""
    C, P = S[ch], S[pa]; R = r * CLEAR
    if clash(ch, p, d, r, 2 * r) or clash(pa, p, d, r, 2 * r): return None
    lip = ring(p, d, 1.3 * R)
    hs = []
    for q in [p] + lip:                       # the mouth is flat and faces the child
        h, n, i, t = P.bvh.ray_cast(q - d * 0.8 * r, d, 1.6 * r)
        if h is None or n.dot(d) > -0.6: return None
        hs.append(t - 0.8 * r)
    if max(hs) - min(hs) > 0.75 * r: return None
    tc = None                                 # where the child's body ends on the axis (positive: inside the parent)
    for k in range(13):
        t = 1.0 * r - k * (GAP + r) / 12
        if C.inside(p + d * t): tc = t; break
    if tc is None: return None
    for q, h in zip(lip, hs[1:]):             # the child hides the mouth
        if not any(C.inside(q + d * (h - g)) for g in (0.01, 0.04, 0.08, GAP)): return None
    if not C.inside(p + d * (min(tc, 0) - 0.7 * r)): return None
    L = None
    for m in ((2.4, 1.9, 1.5) if r > 0.022 else (3.4, 2.8, 2.4)):      # the game wants at least 0.03 of pin
        e = max(tc, 0) + m * r
        if e > (3.4 if r > 0.022 else 4.6) * r or e - hs[0] < 0.031: continue
        far = p + d * (e + 0.35 * r)
        if P.inside(far) and all(P.inside(q) for q in ring(far, d, 1.25 * R, 6)) and all(P.inside(q) for q in ring(p + d * (max(hs) + 0.5 * r), d, 1.25 * R, 6)): L = e; break
    if L is None: return None
    return {"p": p + d * hs[0], "d": d, "r": r, "L": L - hs[0], "tc": tc - hs[0]}


def candidates(ch, pa, fine=False):
    C, P = S[ch], S[pa]; out = []; w = []
    for i, t in enumerate(P.tri):
        a, b, c = (P.co[j] for j in t); m = (a + b + c) / 3; rad = max((x - m).length for x in (a, b, c))
        if C.bvh.find_nearest(m, rad + 0.2)[0] is None and not C.inside(m): continue
        n = (b - a).cross(c - a)
        if n.length < 1e-7: continue
        out.append((a, b, c, n.normalized())); w.append(n.length)
    if not out: return []
    pts = []
    for a, b, c, n in random.choices(out, w, k=900 if not fine else 9000):
        x, y = random.random(), random.random()
        if x + y > 1: x, y = 1 - x, 1 - y
        q = a + (b - a) * x + (c - a) * y
        if C.inside(q - n * 0.0) or C.inside(q + n * 0.03) or C.inside(q + n * 0.09): pts.append((q, -n))
        if len(pts) >= 260: break
    return pts


def bridge(ch, pa):
    """second try for parts that stand a little apart or sit deep in each other: a slim pin across the space, along the line between the parts"""
    C, P = S[ch], S[pa]; near = []
    for q in P.co + [(P.co[a] + P.co[b] + P.co[c]) / 3 for a, b, c in P.tri]:
        h, n, i, t = C.bvh.find_nearest(q, 0.35)
        if h is not None: near.append((t, q, h))
    for q in C.co + [(C.co[a] + C.co[b] + C.co[c]) / 3 for a, b, c in C.tri]:
        h, n, i, t = P.bvh.find_nearest(q, 0.35)
        if h is not None: near.append((t, h, q))
    near.sort(key=lambda x: x[0]); near = near[:1] + random.sample(near[1:140], min(70, len(near[1:140]))) if near else []
    cc = sum(C.co, Vector()) / len(C.co); best = None; bs = -9
    for t, q, h in near:
        dirs = [-P.bvh.find_nearest(q)[1], (q - cc).normalized()] + ([(q - h).normalized()] if t > 0.01 else [])
        dirs += [(dirs[0] + dirs[1]).normalized()]
        for d in dirs:
            for r in (0.08, 0.065, 0.05, 0.04, 0.032, 0.025):
                hit, n, i, u = P.bvh.ray_cast(q - d * (0.3 + r), d, 0.4 + 2 * r)
                if hit is None or n.dot(d) > -0.35: continue
                L = 1.9 * r; p = hit
                if clash(ch, p, d, r, L) or clash(pa, p, d, r, L): continue
                hs = [P.bvh.ray_cast(x - d * 1.6 * r, d, 3.2 * r) for x in ring(p, d, r * CLEAR, 8)]
                if any(x[0] is None or x[1].dot(d) > -0.2 for x in hs): continue
                if not all(P.inside(x) for x in [p + d * (L + 0.3 * r)] + ring(p + d * L, d, r * CLEAR, 6)): continue
                tc = next((x for x in (0.0, -0.03, -0.06, -0.09, -0.12, -0.16, -0.2) if C.inside(p + d * x)), None)
                if tc is None or not all(C.inside(x) for x in [p + d * (tc - 1.1 * r)] + ring(p + d * (tc - 0.9 * r), d, 0.9 * r, 6)): continue
                k = r + 0.5 * tc
                if k > bs: best, bs = {"p": p, "d": d, "r": r, "L": L, "tc": tc - 0.4 * r}, k
                break
    return best


MIRROR = []                                   # accepted (p, d, r) sites
def find(ch, pa, fine=False):
    pts = candidates(ch, pa, fine)
    if not pts: return None, pts
    c = sum((p for p, d in pts), Vector()) / len(pts); cap = 0.24 * S[ch].size[1]
    for p, d, r in MIRROR:                    # the same joint on the other side
        q = Vector((p.x, -p.y, p.z)); e = Vector((d.x, -d.y, d.z))
        near = min((x - q).length for x, _ in pts)
        if near < 0.12:
            for dq in [Vector()] + ring(Vector(), e, 0.02, 6):
                s = site(ch, pa, q + dq, e, r)
                if s: s["m"] = 1; return s, pts
    pts.sort(key=lambda x: (x[0] - c).length)
    ext = max((p - c).length for p, d in pts) + 1e-6; best = None; bs = 0
    for r in (FINE if fine else RADII):       # big pins are good, central pins are better
        if r > max(cap, 0.034) and not fine: continue
        for p, d in pts:
            k = r * (1 - 0.65 * (p - c).length / ext)
            if k <= bs: break                 # points are sorted: nothing further out can win
            s = site(ch, pa, p, d, r)
            if s: best, bs = s, k; break
    return best, pts


def plastic(name, col, rough):
    m = bpy.data.materials.new(name); m.use_nodes = True; m.use_backface_culling = False
    b = next(n for n in m.node_tree.nodes if n.type == "BSDF_PRINCIPLED"); b.inputs["Base Color"].default_value = (*col, 1); b.inputs["Roughness"].default_value = rough; b.inputs["Metallic"].default_value = 0; return m
PIN = plastic("INT_pin", (0.17, 0.17, 0.18), 0.5); HOLE = plastic("INT_hole", (0.0, 0.0, 0.0), 1.0)

work = {}
def opened(n):
    if n not in work:
        me = part[n].data; bm = bmesh.new(); nl = [c.vector.copy() for c in me.corner_normals]; bm.from_mesh(me)
        lay = bm.loops.layers.float_vector.new("N0"); bm.faces.ensure_lookup_table(); k = 0
        for f in bm.faces:
            for l, li in zip(f.loops, me.polygons[f.index].loop_indices): l[lay] = nl[li]
        work[n] = bm
    return work[n]
def slot(n, mat):
    ms = part[n].data.materials
    if mat.name not in [m.name for m in ms if m]: ms.append(mat)
    return [m.name if m else "" for m in ms].index(mat.name)
def quad(bm, vs, mi, outward):
    f = bm.faces.new([bm.verts.new(v) for v in vs]); f.normal_update()
    if f.normal.dot(outward) < 0: f.normal_flip()
    f.material_index = mi; lay = bm.loops.layers.float_vector["N0"]
    for l in f.loops: l[lay] = f.normal
    return f


def drill(n, s):
    bm = opened(n); p, d, R = s["p"], s["d"], s["r"] * CLEAR; dep = s["L"] + 0.12 * s["r"]; u, v = frame(d); mi = slot(n, HOLE); top = -0.8 * s["r"]
    ap = R * math.cos(math.pi / SIDES)
    planes = [(p + (u * math.cos(t) + v * math.sin(t)) * ap, u * math.cos(t) + v * math.sin(t)) for t in (2 * math.pi * (i + .5) / SIDES for i in range(SIDES))]
    planes += [(p + d * top, -d), (p + d * dep, d)]
    fs = [f for f in bm.faces if f.material_index != mi and all(max((q.co - c).dot(o) for q in f.verts) > -99 and min((q.co - c).dot(o) for q in f.verts) < -1e-6 for c, o in planes)]
    for c, o in planes:
        if not fs: break
        geom = list({x for f in fs for x in (*f.verts, *f.edges)}) + fs
        g = bmesh.ops.bisect_plane(bm, geom=geom, dist=1e-6, plane_co=c, plane_no=o)["geom"]
        fs = [f for f in g if isinstance(f, bmesh.types.BMFace) and f.is_valid and (f.calc_center_median() - c).dot(o) < 0]
    inner = [f for f in fs if f.is_valid]
    assert inner, ("nothing to drill", n)
    ins = set(inner); rim = [(e.verts[0].co.copy(), e.verts[1].co.copy()) for f in inner for e in f.edges if not any(g in ins for g in e.link_faces if g is not f)]
    rim = [(a, b) for a, b in rim if all(abs(((x - p) - d * (x - p).dot(d)).length - R) < 0.03 * R + (R - ap) for x in (a, b))]
    bmesh.ops.delete(bm, geom=inner, context="FACES"); rim_h = 0.22 * s["r"]
    for a, b in rim:
        if (a - b).length < 1e-6: continue
        a2, b2 = (x + d * (dep - (x - p).dot(d)) for x in (a, b)); mid = (a + b) / 2 - p; mid -= d * mid.dot(d)
        if min((a2 - a).length, (b2 - b).length) < 1e-6: continue
        a1, b1 = (a + (a2 - a).normalized() * rim_h, b + (b2 - b).normalized() * rim_h)     # bevelled rim in the pin's plastic, then the dark bore
        a1, b1, a2, b2 = (x - (x - p - d * (x - p).dot(d)) * 0.07 for x in (a1, b1, a2, b2))
        quad(bm, [a, b, b1, a1], slot(n, PIN), -mid); quad(bm, [a1, b1, b2, a2], mi, -mid)
    quad(bm, ring(p + d * dep, d, R, SIDES), mi, -d)


def pin(n, s):
    bm = opened(n); mi = slot(n, PIN); p, d, r = s["p"], s["d"], s["r"]; t0 = min(s["tc"], 0) - 0.6 * r; t1 = s["L"] - 0.28 * r; lay = bm.loops.layers.float_vector["N0"]
    a, b, c = ring(p + d * t0, d, r, SIDES), ring(p + d * t1, d, r, SIDES), ring(p + d * s["L"], d, 0.72 * r, SIDES)
    for i in range(SIDES):
        j = (i + 1) % SIDES; mid = (a[i] + a[j]) / 2 - p; mid -= d * mid.dot(d)
        f = quad(bm, [a[i], a[j], b[j], b[i]], mi, mid)
        for l in f.loops: x = l.vert.co - p; l[lay] = (x - d * x.dot(d)).normalized()
        quad(bm, [b[i], b[j], c[j], c[i]], mi, mid)
    quad(bm, c, mi, d)


def commit(ch, pa, s):
    for n in (ch, pa): used[n].append((s["p"], s["d"], s["r"], s["L"]))
    drill(pa, s); pin(ch, s)


def apart(a, b):
    if S[a].bvh.overlap(S[b].bvh): return 0.0
    g = 9.0
    for x, y in ((a, b), (b, a)):
        for p in S[x].co[::max(1, len(S[x].co) // 4000)]:
            t = S[y].bvh.find_nearest(p, min(g, 0.6))[3]
            if t is not None: g = min(g, t)
    return g


GRP = {n: n for n in part}                    # parts already held together by pins
def grp(n):
    while GRP[n] != n: n = GRP[n]
    return n
for mk in kd["markers"]:
    if mk["a"] in JOIN and not mk.get("geometry", True): JOINED = (mk["a"], mk["b"]); mk["b"] = JOIN[mk["a"]]; RETOLD = globals().setdefault("RETOLD", {}); RETOLD[JOINED] = (mk["a"], mk["b"])
for mk in kd["markers"]:                      # pins the kit already has: leave them alone and keep clear of them
    if mk.get("geometry", True):
        GRP[grp(mk["a"])] = grp(mk["b"]); q, e = Vector(mk["p"]), Vector(mk["d"]).normalized()
        for n in (mk["a"], mk["b"]): used[n].append((q - e * mk["r"], e, mk["r"], ((Vector(mk["tip"]) - q).length if "tip" in mk else mk["r"] * 2) + mk["r"]))
inv = kd["numbers"]; done = twin = 0; bad = []; slim = []; moved = []; said = {}
for mk in kd["markers"]:
    if mk.get("geometry", True): continue
    a, b = mk["a"], mk["b"]
    if grp(a) == grp(b): continue             # extra contact between parts that are already held
    if apart(a, b) > 0.12:                    # the data joins two parts that are not neighbours: use the pair that really touches
        A_ = [n for n in part if kd["modules"][n] == kd["modules"][a] and grp(n) == grp(a)]; B_ = [n for n in part if kd["modules"][n] == kd["modules"][b] and grp(n) == grp(b)]
        t, x, y = min(((round(apart(x, y), 2) + 0.01 * (x != a) + 0.01 * (y != b)), x, y) for x in A_ for y in B_)
        if t < 0.15: moved.append((a, b, x, y)); mk["a"], mk["b"] = a, b = x, y
    s, pts = find(a, b); ch, pa = a, b
    if s is None or s["r"] < 0.05:            # thin parent: the pin may sit on the other part instead
        s2, p2 = find(b, a)
        if s2 and (s is None or s2["r"] > 1.5 * s["r"]): s, pts, ch, pa = s2, p2, b, a
    if s is None:
        s, ch, pa = bridge(a, b), a, b
        if s is None: s, ch, pa = bridge(b, a), b, a
        if s: pts = []; slim.append((a, b))
    if s is None:
        s, pts, ch, pa = *find(a, b, True), a, b
        if s is None: s, pts, ch, pa = *find(b, a, True), b, a
        if s: slim.append((a, b))
    if s is None: bad.append((a, b)); continue
    commit(ch, pa, s); done += 1; GRP[grp(a)] = grp(b); MIRROR.append((s["p"], s["d"], s["r"]))
    r2 = s["r"] * 0.7; best = None            # second pin, parallel to the first
    if s["r"] >= 0.05:
        for p, d in sorted(pts, key=lambda x: -(x[0] - s["p"]).length):
            if (p - s["p"]).length < 3.2 * s["r"]: break
            if d.dot(s["d"]) < 0.985: continue
            best = site(ch, pa, p, s["d"], r2)
            if best: break
    if best: commit(ch, pa, best); twin += 1
    f4 = lambda v: [round(float(x), 4) for x in v]
    mk.update(a=ch, b=pa, geometry=True, d=f4(s["d"]), r=round(s["r"], 4), p=f4(s["p"]), tip=f4(s["p"] + s["d"] * s["L"]), base=f4(s["p"] + s["d"] * min(s["tc"], 0)))
    said[(inv[a], inv[b])] = (inv[ch], inv[pa], 2 if best else 1)

for n, bm in work.items():
    me = part[n].data; bm.normal_update(); bm.to_mesh(me); lay = me.attributes["N0"]
    nn = [Vector(x.vector) for x in lay.data]; nn = [x.normalized() if x.length > 1e-6 else Vector((0, 0, 1)) for x in nn]
    me.attributes.remove(lay); me.normals_split_custom_set(nn); me.update(); bm.free()
for n, o in flat.items(): o.data = part[n].data


def export(path, obs):
    bpy.ops.object.select_all(action="DESELECT")
    for o in obs: o.select_set(True)
    bpy.ops.export_scene.gltf(filepath=path, use_selection=True, export_format="GLB", export_image_format="NONE", export_yup=True, export_vertex_color="NONE")
for n, o in part.items(): o.data.name = n
export(os.path.join(OUT, KIT + "_parts_flat.glb"), list(flat.values()))
for n, o in flat.items(): o.name = "F|" + n
for n, o in part.items(): o.name = n
export(os.path.join(OUT, KIT + "_blockout.glb"), list(part.values()))
ghost = {(m["a"], m["b"]) for m in kd["markers"] if not m.get("geometry", True) and grp(m["a"]) == grp(m["b"]) and apart(m["a"], m["b"]) > 0.12}   # "joints" between parts that never touch
kd["markers"] = [m for m in kd["markers"] if (m["a"], m["b"]) not in ghost]; ghost = {(inv[a], inv[b]) for a, b in ghost}
new = {(inv[a], inv[b]): (inv[x], inv[y]) for a, b, x, y in moved}
new.update({(inv[a], inv[b]): (inv[x], inv[y]) for (a, b), (x, y) in globals().get("RETOLD", {}).items()})
for st in kd["steps"]:
    keep = []
    for t in st["text"]:                      # moved joints name their new parts, ghost joints disappear
        m = re.match(r"(?:Seat|Plug) (\w+) (?:flush )?(?:on|into) (\w+)", t); f = re.match(r"(Fit the finished .+ onto )(\w+)( using )(\w+)\.$", t)
        k = m.groups() if m else (f.group(4), f.group(2)) if f else None
        if k in new:
            x, y = new[k]; t = f"{f.group(1)}{y}{f.group(3)}{x}." if f else t.replace(k[0], x).replace(k[1], y)
        elif k in ghost: continue
        if t not in keep: keep.append(t)
    st["text"] = keep
for st in kd["steps"]:
    for i, t in enumerate(st["text"]):
        m = re.match(r"Seat (\w+) (?:flush )?on (\w+)", t)
        if m and m.groups() in said:
            x, y, k = said[m.groups()]; st["text"][i] = f"Plug {x} into {y}." if k == 1 else f"Plug {x} into {y} (2 pins)."
txt = json.dumps(kd, separators=(",", ":"))
open(os.path.join(OUT, KIT + "_kitdata.gd"), "w", encoding="utf-8", newline="\n").write(SRC[:MT.start(1)] + txt + SRC[MT.end(1):])
print("PEGS", KIT, "joints", len(kd["markers"]), "pinned", done, "second pins", twin, "slim", len(slim), "left", len(bad), bad, "moved", len(moved), "ghosts", len(ghost), "GROUPS", len({grp(n) for n in part}), "radii", sorted(m["r"] for m in kd["markers"] if m.get("geometry"))[::6])
