"""Shared helpers for the molded-plastic arm proof of concept (Blender + numpy). Not a script: imported by nf_molded_arm.py."""
import bpy, bmesh, json, struct, collections, numpy as np
from mathutils import Vector
from mathutils.bvhtree import BVHTree

# ---------------------------------------------------------------- GLB soups (same layout as the other kit tools)
def _load(p):
    b = open(p, "rb").read(); n = struct.unpack("<I", b[12:16])[0]; return json.loads(b[20:20 + n]), b[28 + n:]
def _acc(j, bn, i):
    a = j["accessors"][i]; v = j["bufferViews"][a["bufferView"]]; o = v.get("byteOffset", 0) + a.get("byteOffset", 0)
    k = {"SCALAR": 1, "VEC2": 2, "VEC3": 3}[a["type"]]; dt = np.dtype({5126: "<f4", 5123: "<u2", 5125: "<u4"}[a["componentType"]])
    size = k * dt.itemsize; st = v.get("byteStride", size)
    raw = np.frombuffer(bn, np.uint8, count=st * (a["count"] - 1) + size, offset=o)
    return raw[(np.arange(a["count"])[:, None] * st + np.arange(size)[None]).ravel()].view(dt).reshape(a["count"], k)
def read_soups(path, names=None):
    j, bn = _load(path); out = {}
    for n in j["nodes"]:
        if "mesh" not in n or (names and n["name"] not in names): continue
        pr = j["meshes"][n["mesh"]]["primitives"][0]; I = _acc(j, bn, pr["indices"]).ravel().astype(int)
        out[n["name"]] = [_acc(j, bn, pr["attributes"][a]).astype(float)[I].reshape(-1, 3, k) for a, k in (("POSITION", 3), ("NORMAL", 3), ("TEXCOORD_0", 2))]
    return out

# ---------------------------------------------------------------- soup <-> Blender mesh (GLB frame is kept, no axis swap)
def weld(P, nd=5):
    key = np.round(P.reshape(-1, 3), nd)
    _, first, inv = np.unique(key, axis=0, return_index=True, return_inverse=True)
    return inv.reshape(-1, 3), P.reshape(-1, 3)[first]
def heal(V, F):
    """resolve pinched edges (4 faces on one edge) and pinched vertices by splitting vertex fans: every vertex gets one copy per
    group of faces connected through 2-face edges (4-face edges are paired by angle: two sheets touching)"""
    nf = len(F); ed = {}
    for fi in range(nf):
        for k in range(3):
            a, b = F[fi][k], F[fi][(k + 1) % 3]; ed.setdefault((min(a, b), max(a, b)), []).append(fi)
    link = collections.defaultdict(list)                              # face pairs that continue each other across an edge
    for (a, b), fl in ed.items():
        if len(fl) == 2: link[a].append(tuple(fl)); link[b].append(tuple(fl))
        elif len(fl) == 4:
            ax = V[b] - V[a]; ax = ax / max(np.linalg.norm(ax), 1e-12); r = np.cross(ax, [0.3, 0.5, 0.8]); r /= np.linalg.norm(r); q = np.cross(ax, r)
            ang = [np.arctan2((V[[v for v in F[fi] if v != a and v != b][0]] - V[a]) @ q, (V[[v for v in F[fi] if v != a and v != b][0]] - V[a]) @ r) for fi in fl]
            o = [fl[i] for i in np.argsort(ang)]
            for pr in ((o[0], o[1]), (o[2], o[3])): link[a].append(pr); link[b].append(pr)
    inc = collections.defaultdict(list)
    for fi in range(nf):
        for v in F[fi]: inc[v].append(fi)
    V = list(map(np.array, V)); F = F.copy(); jit = np.array([2.1e-5, -1.3e-5, 1.7e-5])
    for v, fl in inc.items():
        par = {f: f for f in fl}
        def fd(x):
            while par[x] != x: par[x] = par[par[x]]; x = par[x]
            return x
        for f1, f2 in link.get(v, []): par[fd(f1)] = fd(f2)
        groups = collections.defaultdict(list)
        for f in fl: groups[fd(f)].append(f)
        for gi, (_, g) in enumerate(sorted(groups.items())):
            if gi == 0: continue
            nv = len(V); V.append(V[v] + jit * gi)
            for f in g: F[f] = np.where(F[f] == v, nv, F[f])
    return np.array(V), F
def mesh_from(name, P, U, N=None, healing=True):
    """P (nt,3,3) U (nt,3,2) -> object. Corner normals are not kept (recomputed at the end)."""
    F, V = weld(P)
    ok = (F[:, 0] != F[:, 1]) & (F[:, 1] != F[:, 2]) & (F[:, 0] != F[:, 2])
    F = F[ok]; U = U[ok]
    if healing: V, F = heal(V, F)
    me = bpy.data.meshes.new(name); me.from_pydata(V.tolist(), [], F.tolist()); me.update()
    uv = me.uv_layers.new(name="UVMap"); uv.data.foreach_set("uv", U.reshape(-1, 2).ravel())
    ob = bpy.data.objects.new(name, me); bpy.context.collection.objects.link(ob); return ob
def soup_of(ob):
    """object -> (P, U) triangle soups (evaluated, triangulated)."""
    dg = bpy.context.evaluated_depsgraph_get(); me = bpy.data.meshes.new_from_object(ob.evaluated_get(dg), depsgraph=dg)
    bm = bmesh.new(); bm.from_mesh(me); bmesh.ops.triangulate(bm, faces=bm.faces); bm.to_mesh(me); bm.free()
    me.calc_loop_triangles(); nl = len(me.loop_triangles)
    lt = np.empty(nl * 3, np.int64); me.loop_triangles.foreach_get("loops", lt)
    V = np.empty(len(me.vertices) * 3); me.vertices.foreach_get("co", V); V = V.reshape(-1, 3)
    LV = np.empty(len(me.loops), np.int64); me.loops.foreach_get("vertex_index", LV)
    uvl = me.uv_layers.get("UVMap"); UV = np.zeros((len(me.loops), 2))
    if uvl: a = np.empty(len(me.loops) * 2); uvl.data.foreach_get("uv", a); UV = a.reshape(-1, 2)
    bpy.data.meshes.remove(me)
    return V[LV[lt]].reshape(-1, 3, 3), UV[lt].reshape(-1, 3, 2)

def boolean(a, b, op):
    """exact boolean a (op) b; returns a NEW object, inputs untouched. op in UNION / DIFFERENCE / INTERSECT"""
    c = a.copy(); c.data = a.data.copy(); bpy.context.collection.objects.link(c)
    m = c.modifiers.new("b", "BOOLEAN"); m.operation = op; m.solver = "EXACT"; m.object = b
    P, U = soup_of(c); bpy.data.objects.remove(c)
    return mesh_from(a.name + "_" + op[:1], P, U)
def volume(ob):
    bm = bmesh.new(); bm.from_mesh(ob.data); v = bm.calc_volume(signed=True); bm.free(); return v
def nonmanifold(ob):
    bm = bmesh.new(); bm.from_mesh(ob.data); n = sum(1 for e in bm.edges if not e.is_manifold); bm.free(); return n

CORNER = [(i, j, k) for i in (0, 1) for j in (0, 1) for k in (0, 1)]
def _split(bits):
    """True if the set corners (or the unset ones) of a 2x2x2 block are not face-connected inside the block"""
    for want in (1, 0):
        on = [c for c in range(8) if ((bits >> c) & 1) == want]
        if len(on) < 2: continue
        seen = {on[0]}; st = [on[0]]
        while st:
            a = st.pop()
            for b in on:
                if b not in seen and sum(abs(x - y) for x, y in zip(CORNER[a], CORNER[b])) == 1: seen.add(b); st.append(b)
        if len(seen) < len(on): return True
    return False
AMBIG = np.array([_split(b) for b in range(256)])
def make_manifold(F):
    """fill 2x2x2 blocks with diagonal-only contacts (the configurations where surface nets goes non-manifold)"""
    for _ in range(50):
        s = F > 0; nx, ny, nz = s.shape
        code = np.zeros((nx - 1, ny - 1, nz - 1), np.int64)
        for c, (i, j, k) in enumerate(CORNER): code |= s[i:nx - 1 + i, j:ny - 1 + j, k:nz - 1 + k].astype(np.int64) << c
        bad = AMBIG[code]
        if not bad.any(): return F
        for i, j, k in CORNER:
            blk = F[i:nx - 1 + i, j:ny - 1 + j, k:nz - 1 + k]
            blk[bad & (blk <= 0)] = 1e-4
    return F

def surface_nets(F, origin, PITCH):
    """closed quad mesh of {F > 0} (F padded with negatives); one vertex per sign-changing cell"""
    F = make_manifold(np.pad(F, 1, constant_values=-1.0))
    s = F > 0
    nx, ny, nz = F.shape
    cs = (nx - 1, ny - 1, nz - 1)
    corner = [(i, j, k) for i in (0, 1) for j in (0, 1) for k in (0, 1)]
    S8 = np.stack([s[i:nx - 1 + i, j:ny - 1 + j, k:nz - 1 + k] for i, j, k in corner])
    act = S8.any(0) & ~S8.all(0)
    vid = np.full(cs, -1, np.int64); vid[act] = np.arange(act.sum())
    acc = np.zeros(cs + (3,)); cnt = np.zeros(cs)
    for c0 in range(8):
        for c1 in range(c0 + 1, 8):
            p0, p1 = np.array(corner[c0]), np.array(corner[c1])
            if np.abs(p0 - p1).sum() != 1: continue
            f0 = F[p0[0]:nx - 1 + p0[0], p0[1]:ny - 1 + p0[1], p0[2]:nz - 1 + p0[2]]
            f1 = F[p1[0]:nx - 1 + p1[0], p1[1]:ny - 1 + p1[1], p1[2]:nz - 1 + p1[2]]
            x = (f0 > 0) != (f1 > 0)
            t = np.where(x, f0 / np.where(x, f0 - f1, 1.0), 0.0)
            acc += x[..., None] * (p0 + t[..., None] * (p1 - p0))
            cnt += x
    loc = np.argwhere(act)
    verts = origin + (loc + acc[act] / cnt[act][:, None] - 1.0) * PITCH
    quads = []
    for axis in range(3):
        o1, o2 = [a for a in range(3) if a != axis]
        sl0 = [slice(1, -1)] * 3; sl1 = [slice(1, -1)] * 3
        sl0[axis] = slice(0, -1); sl1[axis] = slice(1, None)
        a_ = s[tuple(sl0)]; b_ = s[tuple(sl1)]
        e = np.argwhere(a_ != b_)                      # edge from grid point g to g+axis, g in sub-index space
        if not len(e): continue
        g = e.copy(); g[:, o1] += 1; g[:, o2] += 1     # back to full grid index
        inside_first = a_[tuple(e.T)]
        def cell(d1_, d2_):
            c = g.copy(); c[:, o1] -= d1_; c[:, o2] -= d2_
            return vid[tuple(c.T)]
        q = np.stack([cell(1, 1), cell(0, 1), cell(0, 0), cell(1, 0)], 1)
        if axis == 1: q = q[:, ::-1]                    # (z, x) plane orientation for the y axis
        q = np.where(inside_first[:, None], q, q[:, ::-1])
        quads.append(q)
    return verts, np.concatenate(quads)


# ---------------------------------------------------------------- distance-field layer around the outer skin (self-intersection free offset)
def skin_layer(Ps, t, pitch=0.006, margin=2, taubin=12):
    """closed solid {x : distance(x, skin) <= t}: smooth thick layer around the skin patch. Ps = skin triangle soup."""
    F, V = weld(Ps)
    bv = BVHTree.FromPolygons([tuple(v) for v in V], [tuple(f) for f in F])
    lo = V.min(0) - t - margin * pitch; hi = V.max(0) + t + margin * pitch
    ax = [np.arange(lo[i], hi[i] + pitch, pitch) for i in range(3)]; shape = tuple(len(a) for a in ax)
    G = np.stack(np.meshgrid(*ax, indexing="ij"), -1).reshape(-1, 3)
    d = np.empty(len(G))
    for i, g in enumerate(G):
        r = bv.find_nearest(Vector(g)); d[i] = r[3] if r[3] is not None else 9.0
    f = (t - d).reshape(shape)
    v, q = surface_nets(f, lo, pitch)
    e = np.unique(np.sort(np.concatenate([q[:, [0, 1]], q[:, [1, 2]], q[:, [2, 3]], q[:, [3, 0]]]), 1), axis=0)
    deg = np.bincount(e.ravel(), minlength=len(v)).astype(float)[:, None]
    for it in range(taubin):                                        # Taubin lambda/mu: removes voxel ripple without shrinking
        k = 0.5 if it % 2 == 0 else -0.53
        acc = np.zeros_like(v); np.add.at(acc, e[:, 0], v[e[:, 1]]); np.add.at(acc, e[:, 1], v[e[:, 0]])
        v = v + k * (acc / np.maximum(deg, 1) - v)
    tri = np.concatenate([q[:, [0, 1, 2]], q[:, [0, 2, 3]]])
    P = v[tri]
    vol = np.einsum("ij,ij->i", P[:, 0], np.cross(P[:, 1], P[:, 2])).sum() / 6
    if vol < 0: P = P[:, ::-1]
    return P

# ---------------------------------------------------------------- boolean + clean-up
def booln(a, b, op):
    """exact boolean a (op) b with self-intersection handling; returns a NEW object, inputs untouched"""
    c = a.copy(); c.data = a.data.copy(); bpy.context.collection.objects.link(c)
    m = c.modifiers.new("b", "BOOLEAN"); m.operation = op; m.solver = "EXACT"; m.use_self = True; m.object = b
    P, U = soup_of(c); bpy.data.objects.remove(c)
    return mesh_from(a.name, P, U)
def components_of(P):
    F, V = weld(P, 5); par = np.arange(len(V))
    def fd(x):
        while par[x] != x: par[x] = par[par[x]]; x = par[x]
        return x
    for a, b, c in F: par[fd(a)] = fd(b); par[fd(b)] = fd(c)
    return np.array([fd(f[0]) for f in F])
def solid_clean(P, U, thr=2e-6):
    """keep only the components that are real solids: drops debris (tiny) and internal voids (negative volume)"""
    comp = components_of(P); keep = np.zeros(len(P), bool)
    for c in np.unique(comp):
        m = comp == c; Q = P[m]; v = np.einsum("ij,ij->i", Q[:, 0], np.cross(Q[:, 1], Q[:, 2])).sum() / 6
        if v > thr: keep |= m
    return P[keep], U[keep]
def clean_obj(ob, thr=2e-6):
    P, U = soup_of(ob); P, U = solid_clean(P, U, thr); name = ob.name; bpy.data.objects.remove(ob); return mesh_from(name, P, U)

# ---------------------------------------------------------------- normals + GLB export
def smooth_normals(P, mask, crease_deg=40.0):
    """per-corner normals for the faces in `mask`: area weighted, smooth across edges flatter than crease_deg"""
    cosv = np.cos(np.radians(crease_deg)); F, V = weld(P, 5)
    fn = np.cross(P[:, 1] - P[:, 0], P[:, 2] - P[:, 0]); fa = np.linalg.norm(fn, axis=1); fn = fn / np.maximum(fa, 1e-20)[:, None]
    ci = np.nonzero(mask)[0]; N = np.zeros_like(P); N[:] = fn[:, None, :]
    if not len(ci): return N
    cv = F[ci].ravel(); ct = np.repeat(ci, 3); o = np.argsort(cv, kind="stable"); sv = cv[o]; st = ct[o]
    bs = np.nonzero(np.concatenate([[True], sv[1:] != sv[:-1]]))[0]; be = np.concatenate([bs[1:], [len(sv)]]); dg = be - bs
    md = int(dg.max()); slot = np.arange(len(sv)) - np.repeat(bs, dg); M = np.full((len(bs), md), -1); M[np.repeat(np.arange(len(bs)), dg), slot] = st
    vid = np.full(len(V), -1); vid[sv[bs]] = np.arange(len(bs))
    for c in range(3):
        row = M[vid[F[ci, c]]]; ok = row >= 0; r0 = np.where(ok, row, 0)
        keep = ((fn[r0] * fn[ci][:, None, :]).sum(2) > cosv) & ok
        s = (fn[r0] * (fa[r0] * keep)[:, :, None]).sum(1); ln = np.linalg.norm(s, axis=1, keepdims=True)
        N[ci, c] = np.where(ln > 1e-12, s / np.maximum(ln, 1e-12), fn[ci])
    return N
def restore_skin_normals(Pn, Nn, skin_mask, Po, No):
    """new faces that are pieces of original skin triangles get the original corner normals back (barycentric on the source)"""
    bv = BVHTree.FromPolygons([tuple(v) for v in Po.reshape(-1, 3)], [(3 * i, 3 * i + 1, 3 * i + 2) for i in range(len(Po))])
    out = Nn.copy()
    for fi in np.nonzero(skin_mask)[0]:
        for c in range(3):
            loc, nrm, idx, dist = bv.find_nearest(Vector(Pn[fi, c]))
            if idx is None: continue
            a, b, cc = Po[idx]; p = np.array(loc); v0, v1, v2 = b - a, cc - a, p - a
            d00, d01, d11, d20, d21 = v0 @ v0, v0 @ v1, v1 @ v1, v2 @ v0, v2 @ v1; den = d00 * d11 - d01 * d01
            if abs(den) < 1e-20: continue
            v = (d11 * d20 - d01 * d21) / den; w = (d00 * d21 - d01 * d20) / den; u = 1 - v - w
            n = u * No[idx][0] + v * No[idx][1] + w * No[idx][2]; ln = np.linalg.norm(n)
            if ln > 1e-9: out[fi, c] = n / ln
    return out
def export_glb(path, parts, template):
    """parts: name -> (P, N, U) soups; materials/texture copied from the template GLB; no node translations (assembled pose)"""
    j, bn = _load(template); views = []; accs = []; meshes = []; nodes = []; blob = bytearray()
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
        at = dict(POSITION=addacc(u[:, :3].copy(), "VEC3", 5126, 34962), NORMAL=addacc(u[:, 3:6].copy(), "VEC3", 5126, 34962), TEXCOORD_0=addacc(u[:, 6:].copy(), "VEC2", 5126, 34962))
        meshes.append(dict(name=n, primitives=[dict(attributes=at, indices=addacc(inv.reshape(-1).astype("<u4"), "SCALAR", 5125, 34963), material=material, mode=4)]))
        nodes.append(dict(name=n, mesh=len(meshes) - 1))
    nodes.append(dict(name="world", children=list(range(len(meshes)))))
    out = {k: j[k] for k in ("asset", "materials", "textures", "images", "samplers", "extensionsUsed") if k in j}
    out.update(scene=0, scenes=[dict(nodes=[len(nodes) - 1])], nodes=nodes, meshes=meshes, accessors=accs, bufferViews=views)
    while len(blob) % 4: blob.append(0)
    out["buffers"] = [dict(byteLength=len(blob))]
    t = json.dumps(out, separators=(",", ":")).encode(); t += b" " * (-len(t) % 4)
    open(path, "wb").write(struct.pack("<4sII", b"glTF", 2, 28 + len(t) + len(blob)) + struct.pack("<I4s", len(t), b"JSON") + t + struct.pack("<I4s", len(blob), b"BIN\0") + bytes(blob))
def finish(name_P_U, orig, grey, texel_of):
    """name -> (P,U) new soups; orig: name -> (P,N,U) source soups. Interior (non-original) faces get the piece's own plastic texel,
    skin faces keep their UVs and original normals; returns name -> (P,N,U)"""
    out = {}
    for n, (P, U) in name_P_U.items():
        Po, No, Uo = orig[n]
        single = np.abs(U - U[:, :1]).max(axis=(1, 2)) < 1e-5
        interior = single & ((np.abs(U[:, 0] - grey).max(1) < 2e-4) | (np.abs(U[:, 0] - np.array(texel_of[n])).max(1) < 2e-4))
        U2 = U.copy(); U2[interior] = np.array(texel_of[n])
        N = smooth_normals(P, interior, 40.0); N = restore_skin_normals(P, N, ~interior, Po, No)
        out[n] = (P, N, U2)
    return out

# ---------------------------------------------------------------- flat mating faces between two touching parts
def cut_faces(P, U, grey):
    return (np.abs(U - U[:, :1]).max(axis=(1, 2)) < 1e-5) & (np.abs(U[:, 0] - grey).max(1) < 2e-4)
def contact_plane(PA, UA, PB, UB, grey, tol=0.015):
    """best plane through the cut faces of A that lie on cut faces of B; returns (centre, normal pointing from A to B, rms, n tris)"""
    ca = PA[cut_faces(PA, UA, grey)].mean(1); cb = PB[cut_faces(PB, UB, grey)].mean(1)
    d = np.concatenate([np.linalg.norm(ca[i:i + 1500, None] - cb[None], axis=2).min(1) for i in range(0, len(ca), 1500)])
    pts = ca[d < tol]; c = pts.mean(0); u, s, vt = np.linalg.svd(pts - c, full_matrices=False); n = vt[2]
    if (PB.reshape(-1, 3).mean(0) - PA.reshape(-1, 3).mean(0)) @ n < 0: n = -n
    return c, n, float(s[2] / np.sqrt(len(pts))), len(pts)
def halfspace(c, n, size=3.0):
    """big box covering {x : (x-c).n >= 0} near the parts"""
    a = np.cross(n, [0.3, 0.5, 0.8]); a /= np.linalg.norm(a); b = np.cross(n, a)
    corners = [c + a * sx * size + b * sy * size + n * z for sx in (-1, 1) for sy in (-1, 1) for z in (0, size * 2)]
    V = np.array(corners); idx = [(0, 2, 6, 4), (1, 5, 7, 3), (0, 1, 3, 2), (4, 6, 7, 5), (0, 4, 5, 1), (2, 3, 7, 6)]
    me = bpy.data.meshes.new("hs"); me.from_pydata(V.tolist(), [], idx); me.update()
    bm = bmesh.new(); bm.from_mesh(me); bmesh.ops.recalc_face_normals(bm, faces=bm.faces); bmesh.ops.triangulate(bm, faces=bm.faces); bm.to_mesh(me); bm.free()
    uv = me.uv_layers.new(name="UVMap"); ob = bpy.data.objects.new("hs", me); bpy.context.collection.objects.link(ob); return ob
def flatten_pair(A, B, grey):
    """A, B objects (touching solids). Returns new A', B' sharing one planar wall, plus a report dict"""
    PA, UA = soup_of(A); PB, UB = soup_of(B)
    c, n, rms, nt = contact_plane(PA, UA, PB, UB, grey)
    U_ = booln(A, B, "UNION"); hs = halfspace(c, n)
    a2 = clean_obj(booln(U_, hs, "DIFFERENCE")); b2 = clean_obj(booln(U_, hs, "INTERSECT"))
    va, vb = volume(A), volume(B)
    rep = dict(plane_rms=round(rms, 4), contact_tris=nt, normal=[round(float(x), 3) for x in n], vol_a=round(va, 5), vol_b=round(vb, 5),
               new_a=round(volume(a2), 5), new_b=round(volume(b2), 5), moved=round(abs(volume(a2) - va), 5))
    bpy.data.objects.remove(U_); bpy.data.objects.remove(hs)
    return a2, b2, rep


# ---------------------------------------------------------------- harmonic cut-wall smoothing (from nf_smooth_caps.py)
HALO = 0.06
def components(w, nv):
    par = np.arange(nv)
    def fd(x):
        while par[x] != x: par[x] = par[par[x]]; x = par[x]
        return x
    for a, b, c in w: par[fd(a)] = fd(b); par[fd(b)] = fd(c)
    return np.array([fd(i) for i in range(nv)])

def smooth_part(P, N, U, grey, keep_pts=(), COS=np.cos(np.radians(70.0))):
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


def warp_flatten(PA, UA, PB, UB, contact_pts, grey, reach=0.05, inner=0.02):
    """flat shared wall between two touching parts WITHOUT booleans: cut-wall vertices near the original contact patch are pulled onto
    the best plane through it with a smooth falloff; both parts use the same position->displacement function so they stay complementary."""
    c = contact_pts.mean(0); u, s, vt = np.linalg.svd(contact_pts - c, full_matrices=False); n = vt[2]
    def facet(P, U):
        cut = cut_faces(P, U, grey); w, V = weld(P, 5); pinned = np.zeros(len(V), bool)
        for t in np.nonzero(~cut)[0]: pinned[w[t]] = True                  # vertices shared with original skin never move
        return w, V, pinned
    out = []
    for P, U in ((PA, UA), (PB, UB)):
        w, V, pinned = facet(P, U)
        d = np.concatenate([np.linalg.norm(V[i:i + 4000, None] - contact_pts[None], axis=2).min(1) for i in range(0, len(V), 4000)])
        wgt = np.clip((reach - d) / (reach - inner), 0, 1); wgt = wgt * wgt * (3 - 2 * wgt); wgt[pinned] = 0
        dist = (V - c) @ n; Vn = V - (wgt * dist)[:, None] * n
        out.append(Vn[w])
    return out[0], out[1], n, c

# ---------------------------------------------------------------- injection-moulded connector geometry
def circle_poly(r, n=28): a = np.linspace(0, 2 * np.pi, n, endpoint=False); return np.stack([r * np.cos(a), r * np.sin(a)], 1)
def dkey_poly(r, n=28, flat=0.55):
    """circle with a flat chord at x = flat*r: a keyed peg that only enters its socket one way round"""
    p = circle_poly(r, n); p[:, 0] = np.minimum(p[:, 0], flat * r); return p
def rect_poly(w, h, n=28):
    k = n // 4; sx, sy = w / 2, h / 2; edges = [np.linspace([-sx, -sy], [sx, -sy], k, endpoint=False), np.linspace([sx, -sy], [sx, sy], k, endpoint=False),
                                                   np.linspace([sx, sy], [-sx, sy], k, endpoint=False), np.linspace([-sx, sy], [-sx, -sy], k, endpoint=False)]
    return np.concatenate(edges)
def grow(poly, d):
    """offset a convex-ish polygon outwards by d (about its centroid, per-vertex along the radial direction)"""
    c = poly.mean(0); v = poly - c; ln = np.maximum(np.linalg.norm(v, axis=1, keepdims=True), 1e-9); return poly + v / ln * d
def loft(polys, zs):
    """closed solid through same-sized polygons at heights zs (triangle soup in local coordinates, outward normals)"""
    n = len(polys[0]); tris = []
    for k in range(len(polys) - 1):
        for i in range(n):
            j = (i + 1) % n; a = np.append(polys[k][i], zs[k]); b = np.append(polys[k][j], zs[k]); c = np.append(polys[k + 1][j], zs[k + 1]); d = np.append(polys[k + 1][i], zs[k + 1])
            tris += [(a, b, c), (a, c, d)]
    for poly, z, up in ((polys[0], zs[0], False), (polys[-1], zs[-1], True)):
        ctr = np.append(poly.mean(0), z)
        for i in range(n):
            j = (i + 1) % n; a = np.append(poly[i], z); b = np.append(poly[j], z); tris += [(ctr, a, b) if up else (ctr, b, a)]
    T = np.array(tris); vol = np.einsum("ij,ij->i", T[:, 0], np.cross(T[:, 1], T[:, 2])).sum() / 6
    return T if vol > 0 else T[:, ::-1]
def peg_solid(poly, length, chamfer, embed=0.012):
    """peg growing along +z from z=0 (the mating face); embedded below z=0 so it fuses with the part; tip chamfered"""
    c = poly.mean(0); rad = np.linalg.norm(poly - c, axis=1).max(); s = max(0.45, 1 - chamfer / rad)
    return loft([poly, poly, poly, c + (poly - c) * s], [-embed, 0.0, length - chamfer, length])
def socket_cutter(poly, length, chamfer, clearance, depth_extra=0.012, mouth=0.012, lead=0.02):
    """cavity matching peg_solid(poly, length, ...) plus clearance, a bottom gap, and a flared mouth (entry chamfer) that guides the peg"""
    p0 = grow(poly, clearance); pm = grow(poly, clearance + mouth)
    return loft([grow(poly, clearance + mouth + lead), pm, p0, p0, grow(poly, clearance - 0.004)], [-lead, 0.0, mouth, length + depth_extra - chamfer, length + depth_extra])
def place(T, origin, z, xhint):
    z = np.asarray(z, float); z = z / np.linalg.norm(z); x = np.asarray(xhint, float); x = x - z * (x @ z)
    if np.linalg.norm(x) < 1e-6: x = np.cross(z, [0, 1, 0.1])
    x = x / np.linalg.norm(x); y = np.cross(z, x)
    return np.asarray(origin) + T[..., 0:1] * x + T[..., 1:2] * y + T[..., 2:3] * z
def inside(bvh, p, dirs=((1, 0.2, 0.1), (0.1, 1, 0.3), (0.3, 0.1, 1))):
    """point in closed mesh: majority parity of ray hits along three directions"""
    votes = 0
    for d in dirs:
        d = Vector(d).normalized(); o = Vector(p); n = 0
        for _ in range(40):
            hit = bvh.ray_cast(o, d)
            if hit[0] is None: break
            n += 1; o = hit[0] + d * 1e-5
        votes += n % 2
    return votes >= 2
def chord(bvh, p, z, step=0.01, maxd=0.3):
    """how far one can travel from p along z while staying inside the closed mesh"""
    z = np.asarray(z, float); d = 0.0
    while d < maxd and inside(bvh, p + z * (d + step)): d += step
    return d
