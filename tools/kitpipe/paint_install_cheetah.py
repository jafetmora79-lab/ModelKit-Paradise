"""Install the painted cheetah head and body into the game files.  python -I tools/kitpipe/paint_install_cheetah.py <out dir of paint_parts.py>
Run once, on the legacy cheetah. The five painted pieces replace the old faces they cover; legs, tail and unpainted armour keep their
geometry. Old parts left with almost nothing are folded into the piece they sit on. Original faces keep the source normals and UVs."""
import json, struct, re, sys, os, collections
import numpy as np
work = sys.argv[1]; kit = "cheetah"; S = 10.0049; TRAY_W, GAP, RUN_W = 17.0, 0.6, 8.2; SMALL = 200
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
assert "Head_Group_03" in old, "already installed"
sj, sb = load("source/meshy/cheetah.glb"); SP, SN, SU = soup(sj, sb, sj["meshes"][0]["primitives"][0])
ymin = SP[..., 1].min(); FLIP = np.array([-1.0, 1, -1])
to_game = lambda p: p*FLIP*S - [0, ymin*S, 0]
GP, GN = to_game(SP), SN*FLIP; C = GP.mean(1)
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
# ---- the five painted pieces
NEW = {"Body 1": "Chassis_Front", "Body 2": "Chassis_Rear", "Upper jaw": "Head_Upper_Jaw", "lower jaw": "Head_Lower_Jaw", "Head Cabin": "Head_Cabin"}
T = json.load(open(os.path.join(work, "parts.json"))); joints = json.load(open(os.path.join(work, "joints.json")))
def flat_normal(t):
    n = np.cross(t[1]-t[0], t[2]-t[0]); return np.tile(n/(np.linalg.norm(n)+1e-12), (3, 1))
def piece(tris):
    P = []; N = []; U = []
    for i, t in tris:
        p = to_game(np.array([[v[0][0], v[0][2], -v[0][1]] for v in t])); u = np.array([[v[1][0], 1 - v[1][1]] for v in t])
        if i < 0: n = flat_normal(p)                       # new geometry: sockets, pegs, plates
        else:                                              # original face (or a piece of one): source normals, blended across the triangle
            a, b, c = GP[i]; fn = np.cross(b-a, c-a); M = np.array([b-a, c-a, fn/(np.linalg.norm(fn)+1e-18)]).T
            w = np.linalg.lstsq(M, (p - a).T, rcond=None)[0].T
            n = np.column_stack([1 - w[:, 0] - w[:, 1], w[:, 0], w[:, 1]]) @ GN[i]; n /= np.linalg.norm(n, axis=1, keepdims=True) + 1e-12
        if i >= 0 and np.dot(np.cross(p[1]-p[0], p[2]-p[0]), fn) < 0:   # paint_parts re-winds faces: keep the source winding
            p, n, u = p[::-1], n[::-1], u[::-1]
        P.append(p); N.append(n); U.append(u)
    return np.array(P), np.array(N), np.array(U)
parts = {NEW[g]: piece(v) for g, v in T.items()}
used = {i for v in T.values() for i, _ in v if i >= 0}
def cat(*a): return tuple(np.concatenate([x[k] for x in a]) for k in range(3))
def pts(n):
    t = parts[n][0]; return np.unique(np.round(np.concatenate([t.reshape(-1, 3), t.mean(1)]), 3), axis=0)
def dist(a, b): return float(min(np.sqrt(((a[k:k+500, None]-b[None])**2).sum(-1)).min() for k in range(0, len(a), 500)))
# ---- old parts lose the painted faces; near-empty leftovers are folded into the painted piece they touch
folded = {}
for n, (P, N, U) in sorted(old.items()):
    ids = np.array([match(c) for c in P.mean(1)]); keep = ~np.isin(ids, list(used)); orig = keep & (ids >= 0)
    if orig.sum() >= SMALL: parts[n] = (P[keep], N[keep], U[keep])
    else:
        if orig.sum(): folded[n] = (P[orig], N[orig], U[orig])
        print("old part gone:", n, "leftover faces", int(orig.sum()))
def shells(P):
    _, iv = np.unique(np.round(P.reshape(-1, 3), 3), axis=0, return_inverse=True); w = iv.reshape(-1, 3); par = list(range(w.max()+1))
    def f(x):
        while par[x] != x: par[x] = par[par[x]]; x = par[x]
        return x
    for a, b, c in w: par[f(a)] = f(b); par[f(b)] = f(c)
    comp = collections.defaultdict(list)
    for i, t in enumerate(w): comp[f(t[0])].append(i)
    return list(comp.values())
targets = {n: pts(n) for n in parts}
for n, g in folded.items():                                # shell by shell: onto the part it touches, the painted pieces first
    for ids in shells(g[0]):
        h = tuple(x[ids] for x in g); v = h[0].reshape(-1, 3)
        gaps = {m: dist(v, targets[m]) for m in targets}; low = min(gaps.values())
        dest = min((m for m in gaps if gaps[m] <= low + 0.02), key=lambda m: (m not in NEW.values(), gaps[m]))
        parts[dest] = cat(parts[dest], h); print("  ", n, len(ids), "faces ->", dest)
# ---- joint tree: painted joints, then every surviving old connector, then re-hang orphans on what they touch
kd = json.loads(re.search(r'''"""(\{.*\})"""''', open(f"scripts/{kit}_kitdata.gd").read(), re.S).group(1))
B = lambda v: np.array([v[0], v[2], -v[1]], float)
bl = lambda p: [round(float(p[0]), 4), round(float(-p[2]), 4), round(float(p[1]), 4)]
markers = []
for j in joints:
    pt = to_game(np.array([j["point"][0], j["point"][2], -j["point"][1]])); d = np.array([j["axis"][0], j["axis"][2], -j["axis"][1]])*FLIP
    markers.append(dict(a=NEW[j["child"]], b=NEW[j["parent"]], type="peg", valid=j["socket"], geometry=j["socket"], d=bl(d), r=round(j["radius"]*S, 3), p=bl(pt), tip=bl(pt + d*j["tip"]*S), base=bl(pt)))
parent_of = {m["a"]: m["b"] for m in markers}
def root(p):
    while p in parent_of: p = parent_of[p]
    return p
orphans = []
for m in kd["markers"]:
    a, b = m["a"], m["b"]
    if a in parts and b in parts and a not in parent_of and root(b) != a: markers.append(m); parent_of[a] = b
    elif a in parts and a not in parent_of: orphans.append(m)
marked = {m["a"]: m for m in orphans}
allpts = {n: pts(n) for n in parts}
loose = [n for n in parts if root(n) != "Chassis_Front"]
while loose:                                               # nearest loose sub-tree hangs on the connected part it touches
    done = [n for n in parts if root(n) == "Chassis_Front"]; tops = sorted({root(n) for n in loose})
    gap, a, b = min((dist(allpts[t], allpts[q]), t, q) for t in tops for q in done)
    m = marked.get(a)
    if m: m = dict(a=a, b=b, type=m["type"], valid=False, geometry=False, d=m["d"], r=m["r"], p=m["p"])
    else:
        va, vb = allpts[a], allpts[b]; k = int(np.argmin(((va - vb.mean(0))**2).sum(1))); d = vb.mean(0) - va.mean(0)
        m = dict(a=a, b=b, type="tabs", valid=False, geometry=False, d=bl(d/np.linalg.norm(d)), r=0.05, p=bl(va[k]))
    markers.append(m); parent_of[a] = b; print("re-hung", a, "on", b, "gap", round(gap, 3))
    loose = [n for n in parts if root(n) != "Chassis_Front"]
kd["markers"] = markers
# ---- connectivity of the painted pieces and trimmed parts
for n, (P, _, _) in parts.items():
    if n in old and len(P) == len(old[n][0]): continue
    _, iv = np.unique(np.round(P.reshape(-1, 3), 3), axis=0, return_inverse=True); w = iv.reshape(-1, 3)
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
# ---- modules, runners, numbers, steps
MODS = ["Chassis", "Head", "Front Leg L", "Front Leg R", "Hind Leg R", "Hind Leg L", "Tail"]
oldmod = kd["modules"]
module = {n: ("Head" if n.startswith("Head_") else "Chassis") for n in NEW.values()}
def module_of(p):
    if p in module: return module[p]
    if p.startswith("Head_"): return module_of(parent_of[p])     # legacy "Head" bits that are really shoulder armour follow what they sit on
    return oldmod[p]
mods = [m for m in MODS if any(module_of(p) == m for p in parts)]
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
def depth(p): return 0 if p not in parent_of else 1 + depth(parent_of[p])
valid = {m["a"] for m in markers if m.get("geometry", True)}
steps = []
for m in mods:
    ps = sorted([p for p in parts if module_of(p) == m], key=lambda p: (depth(p), numbers[p]))
    lines = [f"Clip {', '.join(sorted(numbers[p] for p in ps))} from runner {runner[m]}."]; modline = ""
    for p in ps:
        q = parent_of.get(p)
        if q is None: continue
        how = "round peg" if p in valid else "surface fit, no pin"
        if module_of(q) == m: lines.append(f"Plug {numbers[p]} into {numbers[q]} (round peg)." if p in valid else f"Seat {numbers[p]} flush on {numbers[q]} (surface fit, no pin).")
        else: modline = f"Fit the finished {m} onto {numbers[q]} ({how})."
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
print("installed", len(parts), "parts,", len(markers), "joints")
