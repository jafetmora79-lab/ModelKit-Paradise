"""Scorpion engineering refinement (run once on the 32-part painted-leg scorpion).  python -I tools/kitpipe/scorpion_refine.py [--apply]
1. Claw fingers: the movable finger is its own source shell -> new part Pincer_<side>_Finger, hinge axle into the palm it sits in.
2. Pincer arm mounts: the old mount pins were long rods through air; they are re-seated at the real arm/body contact.
3. Missing sockets: any joint whose pin has no socket wall around it gets a standard socket tube.
Original faces keep their positions, normals and UVs; only connector geometry (pins, tubes) is added or removed.
Without --apply it only reports."""
import json, struct, re, sys, collections
import numpy as np
kit = "scorpion"; APPLY = "--apply" in sys.argv; TRAY_W, GAP, RUN_W = 17.0, 0.6, 8.2; SEG = 24
CLEAR, WALL = 0.012, 0.03
def load(p):
    b = open(p, "rb").read(); n = struct.unpack("<I", b[12:16])[0]; return json.loads(b[20:20+n]), b[28+n:]
def acc(j, bn, i):
    a = j["accessors"][i]; v = j["bufferViews"][a["bufferView"]]; o = v.get("byteOffset", 0) + a.get("byteOffset", 0)
    k = {"SCALAR": 1, "VEC2": 2, "VEC3": 3}[a["type"]]; dt = np.dtype({5126: "<f4", 5123: "<u2", 5125: "<u4"}[a["componentType"]])
    size = k*dt.itemsize; st = v.get("byteStride", size)
    raw = np.frombuffer(bn, np.uint8, count=st*(a["count"]-1)+size, offset=o)
    return raw[(np.arange(a["count"])[:, None]*st + np.arange(size)[None]).ravel()].view(dt).reshape(a["count"], k)
def soup(j, bn, pr):
    I = acc(j, bn, pr["indices"]).ravel().astype(int)
    return tuple(acc(j, bn, pr["attributes"][a]).astype(float)[I].reshape(-1, 3, k) for a, k in (("POSITION", 3), ("NORMAL", 3), ("TEXCOORD_0", 2)))
path = f"assets/kits/{kit}/{kit}_blockout.glb"; gj, gb = load(path)
parts = {n["name"]: soup(gj, gb, gj["meshes"][n["mesh"]]["primitives"][0]) for n in gj["nodes"] if "mesh" in n}
assert "Pincer_L_Finger" not in parts, "already refined"
before = {n: len(v[0]) for n, v in parts.items()}
kp = f"scripts/{kit}_kitdata.gd"; ks = open(kp, encoding="utf-8", newline="").read(); km = re.search(r'"""(\{.*\})"""', ks, re.S); kd = json.loads(km.group(1))
B = lambda v: np.array([v[0], v[2], -v[1]], float)                                   # marker frame (Blender) -> GLB frame
bl = lambda p: [round(float(p[0]), 4), round(float(-p[2]), 4), round(float(p[1]), 4)]
def cat(*a): return tuple(np.concatenate([x[k] for x in a]) for k in range(3))
def keep(part, mask): parts[part] = tuple(x[mask] for x in parts[part])
def shells(P):
    _, inv = np.unique(np.round(P.reshape(-1, 3), 4), axis=0, return_inverse=True); w = inv.reshape(-1, 3); par = list(range(w.max()+1))
    def fd(x):
        while par[x] != x: par[x] = par[par[x]]; x = par[x]
        return x
    for a, b, c in w: par[fd(a)] = fd(b); par[fd(b)] = fd(c)
    comp = collections.defaultdict(list)
    for i, t in enumerate(w): comp[fd(t[0])].append(i)
    return sorted((np.array(v) for v in comp.values()), key=len, reverse=True)
def samples(T):
    return np.concatenate([(T*np.array(w_)[None, :, None]).sum(1) for w_ in ((1, 0, 0), (0, 1, 0), (0, 0, 1), (1/3, 1/3, 1/3), (.5, .5, 0), (0, .5, .5), (.5, 0, .5))])
def dist_to(Q, S):           # distance from each point of Q to the point set S
    out = np.empty(len(Q))
    for i in range(0, len(Q), 400): out[i:i+400] = np.sqrt(((Q[i:i+400, None] - S[None])**2).sum(-1).min(1))
    return out
def basis_of(n):
    n = n/np.linalg.norm(n); a = np.array([1.0, 0, 0]) if abs(n[0]) < 0.9 else np.array([0, 1.0, 0])
    u = np.cross(n, a); u /= np.linalg.norm(u); return u, np.cross(n, u)
def ring(c, ax, r):
    u, v = basis_of(ax); ang = np.linspace(0, 2*np.pi, SEG, endpoint=False); return c + (np.outer(np.cos(ang), u) + np.outer(np.sin(ang), v))*r
def cyl(c, ax, r, length, cap_far=True, cap_near=False, inward=False):
    a = ring(c, ax, r); b = ring(c + ax*length, ax, r); V = np.vstack([a, b]); F = []
    for i in range(SEG):
        j = (i+1) % SEG; F += [(i, j, SEG+j), (i, SEG+j, SEG+i)]
    if cap_far:
        V = np.vstack([V, c + ax*length]); F += [(SEG+(i+1) % SEG, SEG+i, len(V)-1) for i in range(SEG)]
    if cap_near:
        V = np.vstack([V, c]); F += [(i, (i+1) % SEG, len(V)-1) for i in range(SEG)]
    F = np.array(F)
    return V[F[:, ::-1] if inward else F]
def tube(c, ax, r_in, r_out, length):
    mi, mo = ring(c, ax, r_in), ring(c, ax, r_out); V = np.vstack([mi, mo]); F = []
    for i in range(SEG):
        j = (i+1) % SEG; F += [(i, SEG+i, SEG+j), (i, SEG+j, j)]
    return np.concatenate([cyl(c, ax, r_in, length, inward=True), cyl(c, ax, r_out, length, cap_far=False), V[np.array(F)]])
# neutral plastic texel = the UV the existing pins use
m0 = kd["markers"][0]; P0, _, U0 = parts[m0["a"]]; q = P0 - B(m0["base"]); d0 = B(m0["d"]); ax0 = q @ d0
NEUTRAL = U0[(np.linalg.norm(q - ax0[..., None]*d0, axis=-1).max(1) < m0["r"]*1.02) & (ax0.min(1) > 0.05)][0, 0]
def geo(T):                  # new connector triangles -> soup with flat normals and the neutral texel
    n = np.cross(T[:, 1]-T[:, 0], T[:, 2]-T[:, 0]); n /= np.linalg.norm(n, axis=1, keepdims=True) + 1e-12
    return T, np.repeat(n[:, None], 3, 1), np.tile(NEUTRAL, (len(T), 3, 1))
def add(part, T): parts[part] = cat(parts[part], geo(T))
def island_near(P, pt, sizes, rad):
    for s in shells(P):
        if len(s) in sizes and np.linalg.norm(P[s].reshape(-1, 3).mean(0) - pt) < rad: return s
    return None
def socket_cover(m):
    """fraction of the inserted pin surface that has parent material within 0.03"""
    p, t = B(m["p"]), B(m["tip"]); d = (t-p)/np.linalg.norm(t-p); S = samples(parts[m["b"]][0])
    S = S[np.linalg.norm(S - (p+t)/2, axis=1) < 0.6]
    if not len(S): return 0.0
    Q = np.concatenate([ring(p + (t-p)*f, d, m["r"]) for f in (.3, .6, .9)])
    return float((dist_to(Q, S) < 0.03).mean())
log = []
cover_before = {m["a"]: socket_cover(m) for m in kd["markers"]}

# ---------------------------------------------------------------- 1. claw fingers -> own part, hinge axle in the palm
for side in "LR":
    claw, palm, fin = f"Pincer_{side}_Claw", f"Pincer_{side}_Palm", f"Pincer_{side}_Finger"
    P = parts[claw][0]; sh = shells(P); s = sh[1]                       # second largest shell = the movable finger
    Pm = samples(parts[palm][0]); F = samples(P[s])
    assert dist_to(F[::5], Pm).min() < 0.02, "finger does not sit in the palm"
    mask = np.zeros(len(P), bool); mask[s] = True
    parts[fin] = tuple(x[mask] for x in parts[claw]); keep(claw, ~mask)
    c = F[dist_to(F, Pm) < 0.06].mean(0)
    col = Pm[np.linalg.norm(Pm[:, [0, 2]] - c[[0, 2]], axis=1) < 0.18]; ymid = (col[:, 1].min() + col[:, 1].max())/2
    r, L = 0.1, 0.25; d = np.array([0.0, 1, 0]); p = np.array([c[0], ymid - L/2, c[2]])
    add(fin, cyl(p - d*0.02, d, r, L + 0.02, cap_near=True)); add(palm, tube(p, d, r + CLEAR, r + CLEAR + WALL, L + 2*CLEAR))
    kd["markers"].append(dict(a=fin, b=palm, type="axle", valid=True, geometry=True, d=bl(d), r=r, p=bl(p), tip=bl(p + d*L), base=bl(p)))
    log.append(f"finger {side}: {mask.sum()} source faces -> {fin}; hinge axle r {r} at {np.round(p, 2)}, pin to finger skin {dist_to(ring(p, d, r), F).min():.3f}")

# ---------------------------------------------------------------- 2. pincer arm mounts re-seated at the real contact
for side in "LR":
    arm = f"Pincer_{side}_Arm"; m = next(x for x in kd["markers"] if x["a"] == arm); body = m["b"]
    base, tip = B(m["base"]), B(m["tip"]); oldL = np.linalg.norm(tip - base)
    pin = island_near(parts[arm][0], (base + tip)/2, (72, 96), 0.3); tb = island_near(parts[body][0], B(m["p"]) + (tip-base)/oldL*0.16, (168,), 0.25)
    assert pin is not None and tb is not None, (arm, pin is None, tb is None)
    k = np.ones(len(parts[arm][0]), bool); k[pin] = False; keep(arm, k)
    k = np.ones(len(parts[body][0]), bool); k[tb] = False; keep(body, k)
    A = samples(parts[arm][0]); Bd = samples(parts[body][0]); Bn = Bd[np.linalg.norm(Bd - A.mean(0), axis=1) < 4]
    dd = dist_to(A[::3], Bn); c = A[::3][dd < 0.08].mean(0)
    d = Bn[np.linalg.norm(Bn - c, axis=1) < 0.45].mean(0) - A[np.linalg.norm(A - c, axis=1) < 0.45].mean(0); d /= np.linalg.norm(d)
    r, L, back = 0.15, 0.3, 0.15
    add(arm, cyl(c - d*back, d, r, L + back, cap_near=True)); add(body, tube(c, d, r + CLEAR, r + CLEAR + WALL, L + 2*CLEAR))
    m.update(d=bl(d), r=r, p=bl(c), tip=bl(c + d*L), base=bl(c - d*back))
    log.append(f"arm {side}: mount pin {oldL:.2f} long through air -> {L + back:.2f} at the contact {np.round(c, 2)}, axis {np.round(d, 2)}")

# ---------------------------------------------------------------- 3. missing sockets
for m in kd["markers"]:
    if m["type"] == "axle" or m["a"].endswith("_Arm") and m["b"] == "Chassis_Body": continue
    cv = cover_before[m["a"]]
    if cv >= 0.15: continue          # only pins with no socket wall at all (sample-based measure; partial real sockets are left alone)
    p, t = B(m["p"]), B(m["tip"]); L = np.linalg.norm(t-p); d = (t-p)/L
    add(m["b"], tube(p, d, m["r"] + CLEAR, m["r"] + CLEAR + WALL, L + 2*CLEAR))
    log.append(f"socket added: {m['a']} -> {m['b']} (wall cover was {cv:.0%}, now {socket_cover(m):.0%})")

# ---------------------------------------------------------------- report + fidelity (every original face still there, untouched)
def rows(v): return np.round(np.concatenate([v[0], v[1], v[2]], axis=2).reshape(len(v[0]), -1), 5)
old = {n: soup(gj, gb, gj["meshes"][nd["mesh"]]["primitives"][0]) for nd in gj["nodes"] if "mesh" in nd for n in [nd["name"]]}
O = collections.Counter(map(bytes, np.concatenate([rows(v) for v in old.values()])))
N_ = collections.Counter(map(bytes, np.concatenate([rows(v) for v in parts.values()])))
gone = sum((O - N_).values()); new = sum((N_ - O).values())
print("\n".join(log))
print(f"parts {len(before)} -> {len(parts)}; joints {len(cover_before)} -> {len(kd['markers'])}; weak sockets (cover < 50%) before: {sorted(k for k, v in cover_before.items() if v < .5)}")
print(f"faces removed {gone} (expected {2*72 + 2*168} = two old arm pins + two old tubes), faces added {new}; all other faces identical in position, normal and UV")
assert gone == 2*72 + 2*168, gone
if not APPLY: sys.exit(0)

# ---------------------------------------------------------------- modules, runners, numbers, steps (same rules as paint_install.py)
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
parent_of = {x["a"]: x["b"] for x in kd["markers"]}; kind_of = {x["a"]: x["type"] for x in kd["markers"]}
def depth(p): return 0 if p not in parent_of else 1 + depth(parent_of[p])
steps = []
for m in mods:
    ps = sorted([p for p in parts if module_of(p) == m], key=lambda p: (depth(p), numbers[p]))
    lines = [f"Clip {', '.join(sorted(numbers[p] for p in ps))} from runner {runner[m]}."]; modline = ""
    for p in ps:
        q = parent_of.get(p)
        if q is None: continue
        if module_of(q) != m: modline = f"Fit the finished {m} onto {numbers[q]} using {numbers[p]}'s round peg."
        elif kind_of[p] == "axle": lines.append(f"Hinge {numbers[p]} onto {numbers[q]} (axle pin, from below).")
        else: lines.append(f"Plug {numbers[p]} into {numbers[q]} (round peg).")
    if modline: lines.append(modline)
    steps.append(dict(module=m, runner=runner[m], parts=ps, text=lines))
kd.update(modules={p: module_of(p) for p in parts}, numbers=numbers, runners=runners, assembly_order=mods, steps=steps)
def write(path, offsets):
    j, bn = load(path); views = []; accs = []; meshes = []; nodes = []; blob = bytearray()
    def view(data, target=None):
        while len(blob) % 4: blob.append(0)
        v = dict(buffer=0, byteOffset=len(blob), byteLength=len(data))
        if target: v["target"] = target
        blob.extend(data); views.append(v); return len(views)-1
    for im in j.get("images", []):
        v = j["bufferViews"][im["bufferView"]]; o = v.get("byteOffset", 0); im["bufferView"] = view(bn[o:o+v["byteLength"]])
    def addacc(arr, typ, ct, target):
        a = dict(bufferView=view(arr.tobytes(), target), componentType=ct, count=len(arr), type=typ)
        if typ == "VEC3": a["min"] = arr.min(0).tolist(); a["max"] = arr.max(0).tolist()
        accs.append(a); return len(accs)-1
    material = next(m["primitives"][0]["material"] for m in j["meshes"])
    for n in sorted(parts):
        P, N, U = parts[n]
        rws = np.concatenate([P, N, U], axis=2).reshape(-1, 8).astype("<f4"); u, inv = np.unique(rws, axis=0, return_inverse=True)
        attrs = dict(POSITION=addacc(u[:, :3].copy(), "VEC3", 5126, 34962), NORMAL=addacc(u[:, 3:6].copy(), "VEC3", 5126, 34962), TEXCOORD_0=addacc(u[:, 6:].copy(), "VEC2", 5126, 34962))
        meshes.append(dict(name=n, primitives=[dict(attributes=attrs, indices=addacc(inv.reshape(-1).astype("<u4"), "SCALAR", 5125, 34963), material=material, mode=4)]))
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
text = json.dumps(kd, separators=(",", ":")); assert '"""' not in text
open(kp, "w", encoding="utf-8", newline="").write(ks[:km.start(1)] + text + ks[km.end(1):])
print("installed", len(parts), "parts,", len(kd["markers"]), "joints")
