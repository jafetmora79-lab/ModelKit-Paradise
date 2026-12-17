"""Install the painted scorpion legs into the game files.  python -I tools/kitpipe/paint_install.py <dir with parts.json and joints.json>
Run once, on the one-piece-leg scorpion: paint_cut.py ... export first. Body, tail, claws and palms are copied unchanged.
Each upper leg keeps the old leg's mount pin (the body sockets are untouched); the unpainted pincer shoulder shells that were
filed under the front legs move to the pincer arms. Original faces keep the source normals and UVs."""
import json, struct, re, sys, os, collections
import numpy as np
work = sys.argv[1]; kit = "scorpion"; S = 10.0; TRAY_W, GAP, RUN_W = 17.0, 0.6, 8.2
def load(p):
    b = open(p, "rb").read(); n = struct.unpack("<I", b[12:16])[0]; return json.loads(b[20:20+n]), b[28+n:]
def acc(j, bn, i):
    a = j["accessors"][i]; v = j["bufferViews"][a["bufferView"]]; o = v.get("byteOffset", 0) + a.get("byteOffset", 0)
    k = {"SCALAR": 1, "VEC2": 2, "VEC3": 3}[a["type"]]; dt = np.dtype({5126: "<f4", 5123: "<u2", 5125: "<u4"}[a["componentType"]])
    size = k*dt.itemsize; st = v.get("byteStride", size)
    raw = np.frombuffer(bn, np.uint8, count=st*(a["count"]-1)+size, offset=o)
    return raw[(np.arange(a["count"])[:, None]*st + np.arange(size)[None]).ravel()].view(dt).reshape(a["count"], k)
def soup(j, bn, pr):       # per-corner arrays (F,3,n)
    I = acc(j, bn, pr["indices"]).ravel().astype(int)
    return [acc(j, bn, pr["attributes"][a]).astype(float)[I].reshape(-1, 3, k) for a, k in (("POSITION", 3), ("NORMAL", 3), ("TEXCOORD_0", 2))]
path = f"assets/kits/{kit}/{kit}_blockout.glb"; gj, gb = load(path)
old = {n["name"]: soup(gj, gb, gj["meshes"][n["mesh"]]["primitives"][0]) for n in gj["nodes"] if "mesh" in n}
assert "Leg_1_R_Leg" in old, "already installed"
sj, sb = load("source/meshy/scorpion.glb"); SP, SN, SU = soup(sj, sb, sj["meshes"][0]["primitives"][0])
ymin = SP[..., 1].min(); FLIP = np.array([-1.0, 1, -1])
to_game = lambda p: p*FLIP*S - [0, ymin*S, 0]
GP, GN = to_game(SP), SN*FLIP; C = GP.mean(1)
# ---- source shells
_, inv = np.unique(np.round(SP.reshape(-1, 3)/1e-6).astype(np.int64), axis=0, return_inverse=True); W = inv.reshape(-1, 3)
par = list(range(W.max()+1))
def fd(x):
    while par[x] != x: par[x] = par[par[x]]; x = par[x]
    return x
for a, b, c in W: par[fd(a)] = fd(b); par[fd(b)] = fd(c)
shells = collections.defaultdict(list)
for i, t in enumerate(W): shells[fd(t[0])].append(i)
grid = collections.defaultdict(list)
for i, c in enumerate(C): grid[tuple(np.floor(c/0.01).astype(int))].append(i)
def match(c, tol=0.002):
    k = np.floor(c/0.01).astype(int)
    for dx in (-1, 0, 1):
        for dy in (-1, 0, 1):
            for dz in (-1, 0, 1):
                for i in grid.get((k[0]+dx, k[1]+dy, k[2]+dz), ()):
                    if np.abs(C[i]-c).max() < tol: return i
    return -1
owner = {}; old_src = {}
for n, (P, N, U) in old.items():
    old_src[n] = np.array([match(c) for c in P.mean(1)])
    for i in old_src[n]:
        if i >= 0: owner[i] = n
# ---- where each painted leg sits today, and the new names
R = json.load(open("tools/regions/scorpion_legs.json")); lab = [g for g, n in R["rle"] for _ in range(n)]; names = [g["name"] for g in R["groups"]]
leg_of = {}
for num in "123456":
    c = collections.Counter(owner[i] for i in owner if lab[i] >= 0 and names[lab[i]].split()[-1] == num and "Leg" in owner[i])
    leg_of[num] = c.most_common(1)[0][0]
assert len(set(leg_of.values())) == 6, leg_of
SEG = {"bottom": "Tip", "middle": "Middle", "upper": "Upper"}
new_name = {g: leg_of[g.split()[-1]][:8] + SEG[g.split()[0].lower()] for g in names}
# ---- new geometry
def flat_normal(t):
    n = np.cross(t[1]-t[0], t[2]-t[0]); return np.tile(n/(np.linalg.norm(n)+1e-12), (3, 1))
def from_blender(tris):
    P = []; N = []; U = []; used = []
    for t in tris:
        p = to_game(np.array([[v[0][0], v[0][2], -v[0][1]] for v in t])); u = np.array([[v[1][0], 1 - v[1][1]] for v in t])
        i = match(p.mean(0), 2e-4)
        if i >= 0:                      # an original face: source normals and UVs, matched corner by corner
            order = [int(np.argmin(((GP[i]-q)**2).sum(1))) for q in p]
            P.append(p); N.append(GN[i][order]); U.append(SU[i][order]); used.append(i); continue
        n = None
        near = np.where((np.abs(C - p.mean(0)) < 0.6).all(1))[0]
        for i in near:                  # a piece of an original face (re-triangulated around a socket): blend its normals
            a, b, c = GP[i]; fn = np.cross(b-a, c-a); L = np.linalg.norm(fn)
            if L < 1e-12 or abs(np.dot(p.mean(0)-a, fn/L)) > 2e-4: continue
            M = np.array([b-a, c-a, fn/L]).T
            w = np.linalg.solve(M, (p - a).T).T
            bc = np.column_stack([1 - w[:, 0] - w[:, 1], w[:, 0], w[:, 1]])
            if bc.mean(0).min() < -1e-3 or np.abs(w[:, 2]).max() > 2e-3: continue
            n = bc @ GN[i]; n /= np.linalg.norm(n, axis=1, keepdims=True) + 1e-12; break
        P.append(p); N.append(flat_normal(p) if n is None else n); U.append(u)
    return np.array(P), np.array(N), np.array(U), used
def source(ids): return GP[ids], GN[ids], SU[ids]
def cat(*a): return tuple(np.concatenate([x[k] for x in a]) for k in range(3))
T = json.load(open(os.path.join(work, "parts.json"))); joints = json.load(open(os.path.join(work, "joints.json")))
parts = {n: old[n] for n in old if "Leg" not in n}; used = set()
for g in names:
    P, N, U, u = from_blender(T[g]); parts[new_name[g]] = (P, N, U); used.update(u)
# shells the old legs held that nobody painted: pincer shoulder segments -> that pincer arm; the one hip cover -> the upper leg it touches
painted_by = {new_name[g]: np.unique(parts[new_name[g]][0].reshape(-1, 3), axis=0) for g in names}
def dist(a, b): return float(np.sqrt(((a[:, None]-b[None])**2).sum(-1)).min())
for s in shells.values():
    c = collections.Counter(owner.get(i) for i in s); top = c.most_common(1)[0][0]
    if not top or "Leg" not in top or sum(i in used for i in s) > 0.3*len(s) or sum(lab[i] >= 0 for i in s) > (0.3 if len(s) < 100 else 0.5)*len(s): continue
    v = GP[s].reshape(-1, 3); cen = v.mean(0)
    if top.startswith("Leg_1_"): dest = f"Pincer_{top[6]}_Arm"
    else: dest = min((n for n in painted_by if n.endswith("Upper")), key=lambda n: dist(v, painted_by[n]))
    parts[dest] = cat(parts[dest], source(s)); used.update(s)
    print("unpainted shell", len(s), "from", top, "->", dest)
# the old mount pins move to the upper legs
kd = json.loads(re.search(r'"""(\{.*\})"""', open(f"scripts/{kit}_kitdata.gd").read(), re.S).group(1))
B = lambda v: np.array([v[0], v[2], -v[1]], float)
for m in kd["markers"]:
    assert "Leg" not in m["b"]
    if "Leg" not in m["a"]: continue
    a, t = B(m["base"]), B(m["tip"]); L = np.linalg.norm(t-a); d = (t-a)/L
    P, N, U = old[m["a"]]; q = P - a; ax = q @ d; rad = np.linalg.norm(q - ax[..., None]*d, axis=-1)
    pin = (old_src[m["a"]] < 0) & (rad.max(1) < m["r"]*1.02) & (ax.min(1) > -0.03) & (ax.max(1) < L + 0.03)
    assert pin.sum() >= 40, (m["a"], pin.sum())
    name = m["a"][:8] + "Upper"; parts[name] = cat(parts[name], (P[pin], N[pin], U[pin])); m["a"] = name
# ---- connectivity of every changed part (shells must touch or nearly touch)
for n, (P, _, _) in parts.items():
    if not (n.startswith("Leg") or n.endswith("_Arm")): continue
    _, iv = np.unique(np.round(P.reshape(-1, 3), 4), axis=0, return_inverse=True); w = iv.reshape(-1, 3); V = np.round(P.reshape(-1, 3), 4)
    p2 = list(range(w.max()+1))
    def f2(x):
        while p2[x] != x: p2[x] = p2[p2[x]]; x = p2[x]
        return x
    for a, b, c in w: p2[f2(a)] = f2(b); p2[f2(b)] = f2(c)
    comp = collections.defaultdict(list)
    for i, t in enumerate(w): comp[f2(t[0])].append(i)
    def samples(ids):
        t = P[ids]; return np.concatenate([(t*np.array(w_)[None, :, None]).sum(1) for w_ in ((1, 0, 0), (0, 1, 0), (0, 0, 1), (1/3, 1/3, 1/3), (.5, .5, 0), (0, .5, .5), (.5, 0, .5))])
    groups = [samples(v) for v in sorted(comp.values(), key=len, reverse=True)]
    main = groups.pop(0); moved = True
    while groups and moved:
        moved = False
        for k_ in range(len(groups)-1, -1, -1):
            if dist(groups[k_], main) < 0.12: main = np.concatenate([main, groups.pop(k_)]); moved = True
    if groups: print("NOT TOUCHING", n, [round(dist(g_, main), 2) for g_ in groups])
# ---- joints inside each leg
bl = lambda p: [round(float(p[0]), 4), round(float(-p[2]), 4), round(float(p[1]), 4)]
for j in joints:
    pt = to_game(np.array([j["point"][0], j["point"][2], -j["point"][1]])); d = np.array([j["axis"][0], j["axis"][2], -j["axis"][1]])*FLIP
    tip = pt + d*j["tip"]*S
    kd["markers"].append(dict(a=new_name[j["child"]], b=new_name[j["parent"]], type="peg", valid=True, geometry=True, d=bl(d), r=round(j["radius"]*S, 3), p=bl(pt), tip=bl(tip), base=bl(pt)))
# ---- modules, runners, numbers, steps (same rules as blueprint_export.py)
def module_of(p):
    t = p.split("_")
    if t[0] in ("Chassis", "Tail"): return t[0]
    if t[0] == "Pincer": return f"Pincer {t[1]}"
    return f"Leg {t[1]} {t[2]}"
mods = sorted({module_of(p) for p in parts}, key=lambda m: (0 if m == "Chassis" else 1 if m.startswith("Pincer") else 2 if m.startswith("Leg") else 3, m))
runner = {m: "ABCDEFGHIJKLMNOPQRSTUVWXYZ"[i] for i, m in enumerate(mods)}
BB = {p: (v[0].reshape(-1, 3).min(0), v[0].reshape(-1, 3).max(0)) for p, v in parts.items()}
def shelf(items, width, size_of):
    x = y = rowh = 0.0; pos = {}; maxw = 0
    for it in items:
        w, h = size_of(it)
        if x + w > width and x > 0: x = 0; y += rowh + GAP; rowh = 0
        pos[it] = (x, y); x += w + GAP; rowh = max(rowh, h); maxw = max(maxw, x)
    return pos, maxw, y + rowh
rpos = {}
for m in mods:
    ps = sorted([p for p in parts if module_of(p) == m], key=lambda p: -(BB[p][1][1] - BB[p][0][1]))
    pos, w, h = shelf(ps, RUN_W, lambda p: (BB[p][1][0] - BB[p][0][0], BB[p][1][1] - BB[p][0][1])); rpos[m] = (pos, max(w - GAP, 1.0), h)
order_r = sorted(mods, key=lambda m: -rpos[m][2]); rp, tw, th = shelf(order_r, TRAY_W, lambda m: (rpos[m][1] + 0.8, rpos[m][2] + 0.8))
numbers = {}; runners = {}; offs = {}
for m in mods:
    ox, oy = rp[m]; pos, w, h = rpos[m]; runners[m] = dict(letter=runner[m], x=float(ox), y=float(-(oy + h + 0.8)), w=float(w + 0.8), h=float(h + 0.8), parts=[])
    for n, p in enumerate(sorted(pos, key=lambda p: (pos[p][1], pos[p][0])), 1):
        px, py = pos[p]; numbers[p] = f"{runner[m]}{n:02d}"; runners[m]["parts"].append(p)
        lo, hi = BB[p]; topy = -(oy + 0.4 + py)
        offs[p] = [float(ox + 0.4 + px - lo[0]), float(topy - hi[1]), float(-(lo[2] + hi[2]) / 2)]
parent_of = {x["a"]: x["b"] for x in kd["markers"]}
def depth(p): return 0 if p not in parent_of else 1 + depth(parent_of[p])
steps = []
for m in mods:
    ps = sorted([p for p in parts if module_of(p) == m], key=lambda p: (depth(p), numbers[p]))
    lines = [f"Clip {', '.join(sorted(numbers[p] for p in ps))} from runner {runner[m]}."]; modline = ""
    for p in ps:
        q = parent_of.get(p)
        if q is None: continue
        if module_of(q) == m: lines.append(f"Plug {numbers[p]} into {numbers[q]} (round peg).")
        else: modline = f"Fit the finished {m} onto {numbers[q]} using {numbers[p]}'s round peg."
    if modline: lines.append(modline)
    steps.append(dict(module=m, runner=runner[m], parts=ps, text=lines))
kd.update(modules={p: module_of(p) for p in parts}, numbers=numbers, runners=runners, assembly_order=mods, steps=steps)
# ---- write both GLBs (same materials and image stub) and the kit data
def write(path, offsets):
    j, bn = load(path); views = []; accs = []; meshes = []; nodes = []; blob = bytearray()
    def view(data, target=None):
        while len(blob) % 4: blob.append(0)
        v = dict(buffer=0, byteOffset=len(blob), byteLength=len(data))
        if target: v["target"] = target
        blob.extend(data); views.append(v); return len(views)-1
    images = j.get("images", [])
    for im in images:
        v = j["bufferViews"][im["bufferView"]]; o = v.get("byteOffset", 0); im["bufferView"] = view(bn[o:o+v["byteLength"]])
    def add(arr, typ, ct, target):
        a = dict(bufferView=view(arr.tobytes(), target), componentType=ct, count=len(arr), type=typ)
        if typ == "VEC3": a["min"] = arr.min(0).tolist(); a["max"] = arr.max(0).tolist()
        accs.append(a); return len(accs)-1
    material = next(m["primitives"][0]["material"] for m in j["meshes"])
    for n in sorted(parts):
        P, N, U = parts[n]
        rows = np.concatenate([P, N, U], axis=2).reshape(-1, 8).astype("<f4")
        u, inv = np.unique(rows, axis=0, return_inverse=True)
        attrs = dict(POSITION=add(u[:, :3].copy(), "VEC3", 5126, 34962), NORMAL=add(u[:, 3:6].copy(), "VEC3", 5126, 34962), TEXCOORD_0=add(u[:, 6:].copy(), "VEC2", 5126, 34962))
        meshes.append(dict(name=n, primitives=[dict(attributes=attrs, indices=add(inv.reshape(-1).astype("<u4"), "SCALAR", 5125, 34963), material=material, mode=4)]))
        node = dict(name=n, mesh=len(meshes)-1)
        if n in offsets: node["translation"] = offsets[n]
        nodes.append(node)
    nodes.append(dict(name="world", children=list(range(len(meshes)))))
    out = {k: j[k] for k in ("asset", "materials", "textures", "images", "samplers", "extensionsUsed") if k in j}
    out.update(scene=0, scenes=[dict(nodes=[len(nodes)-1])], nodes=nodes, meshes=meshes, accessors=accs, bufferViews=views)
    while len(blob) % 4: blob.append(0)
    out["buffers"] = [dict(byteLength=len(blob))]
    t = json.dumps(out, separators=(",", ":")).encode(); t += b" " * (-len(t) % 4)
    open(path, "wb").write(struct.pack("<4sII", b"glTF", 2, 28+len(t)+len(blob)) + struct.pack("<I4s", len(t), b"JSON") + t + struct.pack("<I4s", len(blob), b"BIN\0") + bytes(blob))
write(f"assets/kits/{kit}/{kit}_blockout.glb", {}); write(f"assets/kits/{kit}/{kit}_parts_flat.glb", offs)
p = f"scripts/{kit}_kitdata.gd"; s = open(p, encoding="utf-8", newline="").read(); m_ = re.search(r'"""(\{.*\})"""', s, re.S)
text = json.dumps(kd, separators=(",", ":")); assert '"""' not in text
open(p, "w", encoding="utf-8", newline="").write(s[:m_.start(1)] + text + s[m_.end(1):])
print("installed", len(parts), "parts,", len(kd["markers"]), "joints; modules", mods)
