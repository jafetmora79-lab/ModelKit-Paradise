"""NEURAL FRAME post-process: smooth the CUT walls of an installed kit (the lumpy inner faces left by the voxel cutter).

  python -I tools/mecha/nf_smooth_caps.py <kit> [--out DIR] [--crease 35] [--apply]

Only cut faces (UV = the neutral grey texel) of each part's main shell move. Original Meshy faces, their UVs and normals are not
touched, and neither are the cut-wall vertices that lie on them (the wall's rim), on a sharp crease between two cut faces
(>crease degrees: wall corners, pin and socket rims) or on a connector island. Everything else is replaced by the harmonic fill
(each free vertex = mean of its neighbours, solved exactly with conjugate gradients) = the smooth membrane spanning the rim.
Cut-face normals are recomputed (smooth within the crease angle). Both GLBs (assembled + runner layout) get the same result.
Without --apply the files go to --out (default work/smooth/<kit>/) and the kit is not changed."""
import json, struct, sys, os, collections
import numpy as np

args = sys.argv[1:]
kit = args[0]; APPLY = "--apply" in args
CREASE = float(args[args.index("--crease") + 1]) if "--crease" in args else 110.0
OUT = args[args.index("--out") + 1] if "--out" in args else f"work/smooth/{kit}"
COS = np.cos(np.radians(CREASE)); HALO = 0.06
def load(p):
    b = open(p, "rb").read(); n = struct.unpack("<I", b[12:16])[0]; return json.loads(b[20:20 + n]), b[28 + n:]
def acc(j, bn, i):
    a = j["accessors"][i]; v = j["bufferViews"][a["bufferView"]]; o = v.get("byteOffset", 0) + a.get("byteOffset", 0)
    k = {"SCALAR": 1, "VEC2": 2, "VEC3": 3}[a["type"]]; dt = np.dtype({5126: "<f4", 5123: "<u2", 5125: "<u4"}[a["componentType"]])
    size = k * dt.itemsize; st = v.get("byteStride", size)
    raw = np.frombuffer(bn, np.uint8, count=st * (a["count"] - 1) + size, offset=o)
    return raw[(np.arange(a["count"])[:, None] * st + np.arange(size)[None]).ravel()].view(dt).reshape(a["count"], k)
def soup(j, bn, pr):
    I = acc(j, bn, pr["indices"]).ravel().astype(int)
    return [acc(j, bn, pr["attributes"][a]).astype(float)[I].reshape(-1, 3, k) for a, k in (("POSITION", 3), ("NORMAL", 3), ("TEXCOORD_0", 2))]
def read(path):
    j, bn = load(path)
    parts = {n["name"]: soup(j, bn, j["meshes"][n["mesh"]]["primitives"][0]) for n in j["nodes"] if "mesh" in n}
    offs = {n["name"]: n["translation"] for n in j["nodes"] if "translation" in n}
    return j, bn, parts, offs

def weld(P):
    key = np.round(P.reshape(-1, 3), 4)
    _, first, inv = np.unique(key, axis=0, return_index=True, return_inverse=True)
    return inv.reshape(-1, 3), P.reshape(-1, 3)[first]
def components(w, nv):
    par = np.arange(nv)
    def fd(x):
        while par[x] != x: par[x] = par[par[x]]; x = par[x]
        return x
    for a, b, c in w: par[fd(a)] = fd(b); par[fd(b)] = fd(c)
    return np.array([fd(i) for i in range(nv)])

def smooth_part(P, N, U, grey, keep_pts=()):
    nt = len(P)
    same = (np.abs(U - U[:, :1]).max(axis=(1, 2)) < 1e-5) & (np.abs(U[:, 0] - grey).max(1) < 2e-4)
    if same.sum() < 10: return P, N, 0, 0.0
    w, V = weld(P); nv = len(V)
    comp = components(w, nv); main = np.bincount(comp).argmax()
    cap = same & (comp[w[:, 0]] == main)                        # cut faces of the main shell (pins / connector islands excluded)
    fn = np.cross(P[:, 1] - P[:, 0], P[:, 2] - P[:, 0]); area = np.linalg.norm(fn, axis=1); fn = fn / np.maximum(area, 1e-12)[:, None]
    pinned = np.zeros(nv, bool)
    for t in np.nonzero(~cap)[0]: pinned[w[t]] = True            # rim on original faces / islands
    for c in np.unique(comp):                                    # keep the wall around every connector island (pegs) where it was
        if c == main: continue
        iv = np.nonzero(comp == c)[0]; ctr = V[iv].mean(0); rad = np.linalg.norm(V[iv] - ctr, axis=1).max() + HALO
        pinned[np.linalg.norm(V - ctr, axis=1) < rad] = True
    for pt, rr in keep_pts:                                      # connector markers: the wall around every pin / socket stays as cut
        pinned[np.linalg.norm(V - pt, axis=1) < rr] = True
    ci = np.nonzero(cap)[0]
    E = np.concatenate([w[ci][:, [0, 1]], w[ci][:, [1, 2]], w[ci][:, [2, 0]]]); T = np.concatenate([ci, ci, ci])
    lo = np.minimum(E[:, 0], E[:, 1]); hi = np.maximum(E[:, 0], E[:, 1]); k = lo.astype(np.int64) * nv + hi
    order = np.argsort(k, kind="stable"); ks = k[order]; ts = T[order]
    brk = np.concatenate([[True], ks[1:] != ks[:-1], [True]]); starts = np.nonzero(brk[:-1])[0]; ends = np.nonzero(brk[1:])[0] + 1
    cnt = ends - starts
    ekey = ks[starts]; elo = (ekey // nv).astype(int); ehi = (ekey % nv).astype(int)
    open_edge = cnt != 2                                          # boundary or non-manifold edge
    pinned[elo[open_edge]] = True; pinned[ehi[open_edge]] = True
    two = np.nonzero(cnt == 2)[0]
    ta = ts[starts[two]]; tb = ts[starts[two] + 1]
    sharp = (fn[ta] * fn[tb]).sum(1) < COS
    pinned[elo[two][sharp]] = True; pinned[ehi[two][sharp]] = True
    free = np.zeros(nv, bool); free[w[ci].ravel()] = True; free &= ~pinned
    nfree = int(free.sum())
    if nfree == 0: return P, N, 0, 0.0
    # harmonic fill: for free i: deg_i x_i - sum_free_j x_j = sum_pinned_j x_j
    a = np.concatenate([elo, ehi]); b = np.concatenate([ehi, elo])
    deg = np.bincount(a, minlength=nv).astype(float)
    ff = free[a] & free[b]
    X = V.copy(); rhs = np.zeros((nv, 3))
    fp = free[a] & ~free[b]
    np.add.at(rhs, a[fp], X[b[fp]])
    def A(x):
        y = deg[:, None] * x
        np.subtract.at(y, a[ff], x[b[ff]]); return np.where(free[:, None], y, 0.0)
    x = X.copy(); x[~free] = 0
    r = np.where(free[:, None], rhs, 0.0) - A(x); r[~free] = 0
    dg = np.where(free, 1.0 / np.maximum(deg, 1), 0.0)[:, None]
    z = r * dg; p = z.copy(); rz = (r * z).sum()
    for it in range(4000):
        Ap = A(p); al = rz / max((p * Ap).sum(), 1e-30)
        x += al * p; r -= al * Ap
        if np.abs(r).max() < 1e-9: break
        z = r * dg; rz2 = (r * z).sum(); p = z + (rz2 / rz) * p; rz = rz2
    Vn = V.copy(); Vn[free] = x[free]
    moved = float(np.linalg.norm(Vn - V, axis=1).max())
    Pn = Vn[w]
    # cut-face normals: area weighted, smooth within the crease angle
    fn2 = np.cross(Pn[:, 1] - Pn[:, 0], Pn[:, 2] - Pn[:, 0]); fa = np.linalg.norm(fn2, axis=1); fn2 = fn2 / np.maximum(fa, 1e-12)[:, None]
    cvx = w[ci].ravel(); ctri = np.repeat(ci, 3)
    o = np.argsort(cvx, kind="stable"); sv = cvx[o]; st = ctri[o]
    bs = np.nonzero(np.concatenate([[True], sv[1:] != sv[:-1]]))[0]; be = np.concatenate([bs[1:], [len(sv)]])
    deg_n = be - bs; md = int(deg_n.max()); slot = np.arange(len(sv)) - np.repeat(bs, deg_n)
    vid = np.repeat(np.arange(len(bs)), deg_n); M = np.full((len(bs), md), -1); M[vid, slot] = st
    vert_of = np.full(nv, -1); vert_of[sv[bs]] = np.arange(len(bs))
    Nn = N.copy()
    for c in range(3):
        row = M[vert_of[w[ci, c]]]                                 # (ncap, md) neighbouring cut triangles at this corner
        ok = row >= 0; nb = fn2[np.where(ok, row, 0)]; wgt = fa[np.where(ok, row, 0)] * ok
        keep = (nb * fn2[ci][:, None, :]).sum(2) > COS
        s = (nb * (wgt * keep)[:, :, None]).sum(1); L = np.linalg.norm(s, axis=1, keepdims=True)
        Nn[ci, c] = np.where(L > 1e-12, s / np.maximum(L, 1e-12), fn2[ci])
    return Pn, Nn, nfree, moved

def write(j, bn, parts, offs, path):
    views = []; accs = []; meshes = []; nodes = []; blob = bytearray()
    def view(data, target=None):
        while len(blob) % 4: blob.append(0)
        v = dict(buffer=0, byteOffset=len(blob), byteLength=len(data))
        if target: v["target"] = target
        blob.extend(data); views.append(v); return len(views) - 1
    for im in j.get("images", []):
        v = j["bufferViews"][im["bufferView"]]; o = v.get("byteOffset", 0); im["bufferView"] = view(bn[o:o + v["byteLength"]])
    def addacc(arr, typ, ct, target):
        a = dict(bufferView=view(arr.tobytes(), target), componentType=ct, count=len(arr), type=typ)
        if typ == "VEC3": a["min"] = arr.min(0).tolist(); a["max"] = arr.max(0).tolist()
        accs.append(a); return len(accs) - 1
    material = next(m["primitives"][0]["material"] for m in j["meshes"])
    for n in sorted(parts):
        P, N, U = parts[n]
        rws = np.concatenate([P, N, U], axis=2).reshape(-1, 8).astype("<f4"); u, inv = np.unique(rws, axis=0, return_inverse=True)
        attrs = dict(POSITION=addacc(u[:, :3].copy(), "VEC3", 5126, 34962), NORMAL=addacc(u[:, 3:6].copy(), "VEC3", 5126, 34962), TEXCOORD_0=addacc(u[:, 6:].copy(), "VEC2", 5126, 34962))
        meshes.append(dict(name=n, primitives=[dict(attributes=attrs, indices=addacc(inv.reshape(-1).astype("<u4"), "SCALAR", 5125, 34963), material=material, mode=4)]))
        node = dict(name=n, mesh=len(meshes) - 1)
        if n in offs: node["translation"] = offs[n]
        nodes.append(node)
    nodes.append(dict(name="world", children=list(range(len(meshes)))))
    out = {k: j[k] for k in ("asset", "materials", "textures", "images", "samplers", "extensionsUsed") if k in j}
    out.update(scene=0, scenes=[dict(nodes=[len(nodes) - 1])], nodes=nodes, meshes=meshes, accessors=accs, bufferViews=views)
    while len(blob) % 4: blob.append(0)
    out["buffers"] = [dict(byteLength=len(blob))]
    t = json.dumps(out, separators=(",", ":")).encode(); t += b" " * (-len(t) % 4)
    open(path, "wb").write(struct.pack("<4sII", b"glTF", 2, 28 + len(t) + len(blob)) + struct.pack("<I4s", len(t), b"JSON") + t + struct.pack("<I4s", len(blob), b"BIN\0") + bytes(blob))

import re
_kd = json.loads(re.search(r'"""(\{.*\})"""', open(f"scripts/{kit}_kitdata.gd", encoding="utf-8").read(), re.S).group(1))
_B = lambda v: np.array([v[0], v[2], -v[1]], float)               # marker frame (Z up) -> GLB frame (Y up)
KEEP = collections.defaultdict(list)
for _m in _kd["markers"]:
    _r = max(0.09, 3 * _m.get("r", 0.03)); _b = _B(_m["base"]); _t = _B(_m["tip"])
    for _k in np.linspace(0, 1, 7): KEEP[_m["a"]].append((_b + (_t - _b) * _k, _r))
    KEEP[_m["b"]].append((_B(_m["p"]), _r))
src = f"assets/kits/{kit}"
dst = src if APPLY else OUT
os.makedirs(dst, exist_ok=True)
for fn in (f"{kit}_blockout.glb", f"{kit}_parts_flat.glb"):
    j, bn, parts, offs = read(f"{src}/{fn}")
    if fn.endswith("blockout.glb"):                               # grey texel = the UV shared by most single-UV triangles
        cnt = collections.Counter()
        for P, N, U in parts.values():
            s = np.abs(U - U[:, :1]).max(axis=(1, 2)) < 1e-5
            for u, c in zip(*np.unique(np.round(U[s][:, 0], 4), axis=0, return_counts=True)): cnt[tuple(u)] += c
        grey = np.array(cnt.most_common(1)[0][0]); print("grey texel", grey, "on", cnt.most_common(1)[0][1], "faces")
    tot = 0; mv = 0.0
    for n in sorted(parts):
        P, N, U = parts[n]
        Pn, Nn, nf, moved = smooth_part(P, N, U, grey, KEEP.get(n, ()))
        parts[n] = [Pn, Nn, U]; tot += nf; mv = max(mv, moved)
        if fn.endswith("blockout.glb"): print("  %-26s free cut verts %6d  max move %.4f" % (n, nf, moved))
    write(j, bn, parts, offs, f"{dst}/{fn}")
    print(fn, "free verts", tot, "max move", round(mv, 4))
