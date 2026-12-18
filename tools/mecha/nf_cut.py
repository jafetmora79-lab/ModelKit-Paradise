"""NEURAL FRAME stage 4: cut the fused full-density solid into the approved pieces (exact Boolean INTERSECT, nothing remeshed).

  blender -b -P tools/mecha/nf_cut.py -- <in.glb> <analysis_dir> <outdir> [pitch=0.008]
  (or python -I tools/mecha/nf_cut.py ... with the pip bpy module; numpy only, no scipy/skimage)

1. weld the source (UV seams) into one watertight solid; original polygons, UVs and the texture are not touched
2. cutter per piece = its Voronoi cell around its labelled surface faces. The field per voxel is
   f_k = (distance to the nearest face NOT labelled k) - (distance to the nearest face labelled k) for the 3 nearest labels,
   so neighbouring cells share the same zero wall; the wall meets the outer surface on the label border. Extracted with a
   numpy surface-nets mesher, grown by EPS so neighbours overlap a hair (no gaps)
3. piece = solid INTERSECT cell (EXACT). Cut faces carry the cutter's UV = one neutral grey texel of the albedo
4. original faces get their original custom normals back (barycentric from the source corner normals); cut faces are flat
Writes outdir/pieces.blend (one object per piece, named NN_module), outdir/cut_report.json, outdir/exploded_*.png.
"""
import sys, os, json, math, time
import numpy as np
import bpy, bmesh
from mathutils import Vector
from mathutils.bvhtree import BVHTree
from mathutils.kdtree import KDTree

argv = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else sys.argv[1:]
SRC, ADIR, OUT = os.path.abspath(argv[0]), os.path.abspath(argv[1]), os.path.abspath(argv[2])
PITCH = float(argv[3]) if len(argv) > 3 else 0.008
EPS = 0.0006
os.makedirs(OUT, exist_ok=True)
open(os.path.join(OUT, ".gdignore"), "w").close()                 # keep Godot from importing work files (.blend!)
T0 = time.time()
def log(*a): print("[%6.1fs]" % (time.time() - T0), *a, flush=True)

lab = np.load(os.path.join(ADIR, "labels_full.npy")).astype(np.int64)
rep = json.load(open(os.path.join(ADIR, "parts.json")))
PARTS = {p["n"] - 1: p for p in rep["parts"]}
NL = int(lab.max()) + 1

bpy.ops.wm.read_factory_settings(use_empty=True)
bpy.ops.import_scene.gltf(filepath=SRC)
src = [o for o in bpy.data.objects if o.type == "MESH"][0]
me = src.data
assert len(me.polygons) == len(lab), "labels do not match the source triangle count"
assert np.allclose(np.array(src.matrix_world), np.eye(4), atol=1e-6)
MAT = me.materials[0]

# ------------------------------------------------------------------ original corner normals (for restoring later)
nloop = len(me.loops)
CN = np.empty(nloop * 3); me.corner_normals.foreach_get("vector", CN); CN = CN.reshape(-1, 3)
LV = np.empty(nloop, np.int64); me.loops.foreach_get("vertex_index", LV)
V0 = np.empty(len(me.vertices) * 3); me.vertices.foreach_get("co", V0); V0 = V0.reshape(-1, 3)
FL = np.empty(len(me.polygons), np.int64); me.polygons.foreach_get("loop_start", FL)
ORIG_BVH = BVHTree.FromPolygons([tuple(v) for v in V0], [tuple(LV[s:s + 3]) for s in FL])

# ------------------------------------------------------------------ grey texel: the most uniform near-neutral spot of the albedo
alb = None
for n in MAT.node_tree.nodes:
    if n.type == "TEX_IMAGE" and any(l.to_socket.name == "Base Color" for o in n.outputs for l in o.links): alb = n.image
A = np.empty(alb.size[0] * alb.size[1] * 4, np.float32); alb.pixels.foreach_get(A); A = A.reshape(alb.size[1], alb.size[0], 4)[:, :, :3].astype(np.float64)
def boxmean(img, r):
    c = np.cumsum(np.cumsum(np.pad(img, ((r + 1, r), (r + 1, r), (0, 0)), mode="edge"), 0), 1)
    return (c[2 * r + 1:, 2 * r + 1:] - c[:-2 * r - 1, 2 * r + 1:] - c[2 * r + 1:, :-2 * r - 1] + c[:-2 * r - 1, :-2 * r - 1]) / (2 * r + 1) ** 2
mu = boxmean(A, 4); var = (boxmean(A * A, 4) - mu * mu).sum(2)
target = np.array([0.42, 0.42, 0.42])
score = ((mu - target) ** 2).sum(2) + 4 * (mu.max(2) - mu.min(2)) ** 2 + 20 * var
gy, gx = np.unravel_index(np.argmin(score), score.shape)
GREY_UV = ((gx + 0.5) / A.shape[1], (gy + 0.5) / A.shape[0])           # Blender pixel rows start at the bottom = v
log("grey texel", int(gx), int(gy), "colour", np.round(mu[gy, gx], 3).tolist(), "local var %.5f" % var[gy, gx])

# ------------------------------------------------------------------ welded watertight solid
solid = bpy.data.objects.new("SOLID", me.copy()); bpy.context.collection.objects.link(solid)
bm = bmesh.new(); bm.from_mesh(solid.data)
fi_ = bm.faces.layers.int.new("fi")                          # source face index survives the weld
for f in bm.faces: f[fi_] = f.index
bmesh.ops.remove_doubles(bm, verts=bm.verts, dist=1e-5)
for f in bm.faces: f[fi_] += 1
flaps = [f for f in bm.faces if any(len(e.link_faces) == 1 for e in f.edges) and any(len(e.link_faces) > 2 for e in f.edges)]
if flaps:                                                    # a stray source triangle lying over its neighbours (open edge +
    log("removed %d stray flap faces, %.2f mm2" % (len(flaps), sum(f.calc_area() for f in flaps) * 1e6))   # 3-face edges)
    bmesh.ops.delete(bm, geom=flaps, context="FACES_ONLY")
    bmesh.ops.delete(bm, geom=[e for e in bm.edges if not e.link_faces], context="EDGES")
FI = np.array([f[fi_] - 1 for f in bm.faces], np.int64)
if len(FI) != len(lab): log("weld + clean-up removed %d source faces" % (len(lab) - len(FI)))
nm = sum(1 for e in bm.edges if not e.is_manifold)
bm.faces.layers.int.remove(fi_)
bm.to_mesh(solid.data); bm.free()
ao = solid.data.attributes.new("nf_orig", "INT", "FACE"); ao.data.foreach_set("value", np.ones(len(FI), np.int32))
al = solid.data.attributes.new("nf_label", "INT", "FACE"); al.data.foreach_set("value", lab[FI].astype(np.int32))
_b = bmesh.new(); _b.from_mesh(solid.data); SOLID_VOL = _b.calc_volume(signed=True); _b.free()
log("solid faces %d  non-manifold edges %d  volume %.1f cm3" % (len(lab), nm, SOLID_VOL * 1e6))
bpy.data.objects.remove(src)

# ------------------------------------------------------------------ labelled field on a voxel grid
C = np.array([np.mean(V0[LV[s:s + 3]], 0) for s in FL])
kd = KDTree(len(C))
for i, c in enumerate(C): kd.insert(c, i)
kd.balance()
lo = V0.min(0) - 3 * PITCH; hi = V0.max(0) + 3 * PITCH
ax = [np.arange(lo[i], hi[i] + PITCH, PITCH) for i in range(3)]
shape = tuple(len(a) for a in ax)
G = np.stack(np.meshgrid(*ax, indexing="ij"), -1).reshape(-1, 3)
CACHE = os.path.join(OUT, "field_cache.npz")
if os.path.exists(CACHE) and np.load(CACHE)["key"].tolist() == [len(G), NL, int(lab.sum()), PITCH]:
    z_ = np.load(CACHE); TOP, TD, band = z_["TOP"], z_["TD"], z_["band"]; bi = np.nonzero(band.ravel())[0]
    log("field from cache")
else:
    near = np.empty(len(G), np.int64); d1 = np.empty(len(G))
    for i, g in enumerate(G):
        co, idx, dist = kd.find(g); near[i] = idx; d1[i] = dist
    L1 = lab[near].reshape(shape)
    log("grid", shape, "voxels", len(G))
    band = np.zeros(shape, bool)                             # voxels within 2 of a label change need the exact top-3 field
    for axis in range(3):
        for sh in (1, 2):
            a_ = np.take(L1, range(sh, shape[axis]), axis); b_ = np.take(L1, range(0, shape[axis] - sh), axis)
            diff = a_ != b_
            sl1 = [slice(None)] * 3; sl1[axis] = slice(sh, None); sl2 = [slice(None)] * 3; sl2[axis] = slice(0, -sh)
            band[tuple(sl1)] |= diff; band[tuple(sl2)] |= diff
    bi = np.nonzero(band.ravel())[0]
    TOP = np.full((len(G), 3), -1, np.int64); TD = np.full((len(G), 3), 9.0)
    TOP[:, 0] = L1.ravel(); TD[:, 0] = d1
    for i in bi:
        found = []; ds = []
        for co, idx, dist in kd.find_n(G[i], 48):
            l_ = lab[idx]
            if l_ not in found:
                found.append(l_); ds.append(dist)
                if len(found) == 3: break
        TOP[i, :len(found)] = found; TD[i, :len(found)] = ds
        if len(found) < 3: TD[i, len(found):] = dist + PITCH
    np.savez_compressed(CACHE, TOP=TOP, TD=TD, band=band, key=np.array([len(G), NL, int(lab.sum()), PITCH]))
log("band voxels", len(bi))

def field_for(k):
    """f_k on the grid: positive inside cell k"""
    f = np.full(len(G), -9.0)
    a = TOP[:, 0] == k; b = TOP[:, 1] == k; c = TOP[:, 2] == k
    f[a] = TD[a, 1] - TD[a, 0]
    f[b] = TD[b, 0] - TD[b, 1]
    f[c] = TD[c, 0] - TD[c, 2]
    inner = a & ~band.ravel(); f[inner] = 3 * PITCH                  # deep inside its own cell
    return f.reshape(shape) + EPS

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

def surface_nets(F, origin):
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

def cutter(k):
    f = field_for(k)
    on = np.argwhere(f > 0)
    if not len(on): return None
    i0 = np.maximum(on.min(0) - 2, 0); i1 = np.minimum(on.max(0) + 3, np.array(shape))
    sub = f[i0[0]:i1[0], i0[1]:i1[1], i0[2]:i1[2]]
    v, q = surface_nets(sub, lo + i0 * PITCH)
    # Taubin smoothing (lambda/mu): removes the voxel ripple without shrinking; shared walls move alike in both cells
    e = np.concatenate([q[:, [0, 1]], q[:, [1, 2]], q[:, [2, 3]], q[:, [3, 0]]]); e = np.unique(np.sort(e, 1), axis=0)
    deg = np.bincount(e.ravel(), minlength=len(v)).astype(float)[:, None]
    for it in range(20):
        f_ = 0.5 if it % 2 == 0 else -0.53
        acc = np.zeros_like(v); np.add.at(acc, e[:, 0], v[e[:, 1]]); np.add.at(acc, e[:, 1], v[e[:, 0]])
        v = v + f_ * (acc / np.maximum(deg, 1) - v)
    m = bpy.data.meshes.new("CELL%d" % k); m.from_pydata(v.tolist(), [], q.tolist()); m.update()
    o = bpy.data.objects.new("CELL%d" % k, m); bpy.context.collection.objects.link(o)
    b = bmesh.new(); b.from_mesh(m)
    if b.calc_volume(signed=True) < 0: bmesh.ops.reverse_faces(b, faces=b.faces)
    b.to_mesh(m); b.free()
    m.uv_layers.new(name=solid.data.uv_layers.active.name)
    uv = np.tile(np.array(GREY_UV), len(m.loops)); m.uv_layers.active.data.foreach_set("uv", uv)
    m.materials.append(MAT)
    return o

# ------------------------------------------------------------------ cut
def restore_normals(o):
    m = o.data
    nl = len(m.loops)
    orig = np.empty(len(m.polygons), np.int32); m.attributes["nf_orig"].data.foreach_get("value", orig)
    ls = np.empty(len(m.polygons), np.int64); m.polygons.foreach_get("loop_start", ls)
    lt = np.empty(len(m.polygons), np.int64); m.polygons.foreach_get("loop_total", lt)
    lv = np.empty(nl, np.int64); m.loops.foreach_get("vertex_index", lv)
    vv = np.empty(len(m.vertices) * 3); m.vertices.foreach_get("co", vv); vv = vv.reshape(-1, 3)
    pn = np.empty(len(m.polygons) * 3); m.polygons.foreach_get("normal", pn); pn = pn.reshape(-1, 3)
    out = np.repeat(pn, lt, axis=0)
    cap = np.nonzero(orig == 0)[0]                      # cut faces: smooth normals averaged over the cap faces only
    if len(cap):
        pa_ = np.empty(len(m.polygons)); m.polygons.foreach_get("area", pa_)
        vn = np.zeros((len(m.vertices), 3))
        cl = np.concatenate([np.arange(ls[f], ls[f] + lt[f]) for f in cap]); cf = np.repeat(cap, lt[cap])
        np.add.at(vn, lv[cl], pn[cf] * pa_[cf][:, None])
        vn /= np.maximum(np.linalg.norm(vn, axis=1, keepdims=True), 1e-12)
        ok = (vn[lv[cl]] * pn[cf]).sum(1) > 0.5          # keep sharp where the cap folds
        out[cl[ok]] = vn[lv[cl[ok]]]
    for f in np.nonzero(orig)[0]:
        for li in range(ls[f], ls[f] + lt[f]):
            p = vv[lv[li]]
            hit = ORIG_BVH.find_nearest(Vector(p))
            g = hit[2]; s0 = FL[g]; tri = V0[LV[s0:s0 + 3]]
            T_ = np.array([tri[0] - tri[2], tri[1] - tri[2]]).T
            w = np.linalg.lstsq(T_, p - tri[2], rcond=None)[0]; w = np.clip(np.array([w[0], w[1], 1 - w[0] - w[1]]), 0, 1)
            nrm_ = (CN[s0:s0 + 3] * w[:, None]).sum(0)
            out[li] = nrm_ / max(np.linalg.norm(nrm_), 1e-12)
    m.normals_split_custom_set(out.tolist())

pieces = []; report = []
for k in range(NL):
    c = cutter(k)
    if c is None: log("piece", k + 1, "EMPTY CELL"); continue
    cb = bmesh.new(); cb.from_mesh(c.data); cnm = sum(1 for e in cb.edges if not e.is_manifold); cb.free()
    expect = PARTS[k]["volume_cm3"] * 1e-6
    for attempt in range(4):                              # EXACT, EXACT self, cleaned cutter, then the MANIFOLD solver
        p = bpy.data.objects.new("P", solid.data.copy()); bpy.context.collection.objects.link(p)
        md = p.modifiers.new("cut", "BOOLEAN"); md.operation = "INTERSECT"; md.solver = "MANIFOLD" if attempt == 3 else "EXACT"; md.object = c
        md.material_mode = "TRANSFER"
        if attempt < 3: md.use_self = attempt > 0
        bpy.context.view_layer.objects.active = p; bpy.ops.object.modifier_apply(modifier="cut")
        b = bmesh.new(); b.from_mesh(p.data); vol = b.calc_volume(signed=True); bnm = sum(1 for e in b.edges if not e.is_manifold); b.free()
        if (vol > 0.5 * expect and bnm == 0) or attempt == 3: break
        log("piece %d: boolean gave %.1f cm3 (expected ~%.1f), %d open edges, cutter non-manifold edges %d -> retry" % (k + 1, vol * 1e6, expect * 1e6, bnm, cnm))
        if attempt == 2: bpy.data.objects.remove(p); continue
        bpy.data.objects.remove(p)
        cb = bmesh.new(); cb.from_mesh(c.data)
        bmesh.ops.triangulate(cb, faces=cb.faces)
        bmesh.ops.remove_doubles(cb, verts=cb.verts, dist=PITCH * 0.02 * (attempt + 1))
        bmesh.ops.dissolve_degenerate(cb, edges=cb.edges, dist=1e-7)
        bmesh.ops.recalc_face_normals(cb, faces=cb.faces)
        cnm = sum(1 for e in cb.edges if not e.is_manifold)
        cb.to_mesh(c.data); cb.free()
    bpy.data.objects.remove(c)
    pr = PARTS[k]
    p.name = p.data.name = "%02d_%s" % (k + 1, pr["module"])
    b = bmesh.new(); b.from_mesh(p.data)
    vol = b.calc_volume(signed=True); nme = sum(1 for e in b.edges if not e.is_manifold)
    b.verts.ensure_lookup_table()
    # islands
    seen = set(); isl = []
    for v in b.verts:
        if v.index in seen: continue
        st = [v]; seen.add(v.index); n_ = 0
        while st:
            x = st.pop(); n_ += 1
            for e in x.link_edges:
                y = e.other_vert(x)
                if y.index not in seen: seen.add(y.index); st.append(y)
        isl.append(n_)
    b.free()
    if len(isl) > 1:                                   # stray specks from the cut (a few verts) go; real islands are reported
        b = bmesh.new(); b.from_mesh(p.data); b.verts.ensure_lookup_table()
        comp = {}; seen = set()
        for v in b.verts:
            if v.index in seen: continue
            st = [v]; seen.add(v.index); grp = []
            while st:
                x = st.pop(); grp.append(x)
                for e in x.link_edges:
                    y = e.other_vert(x)
                    if y.index not in seen: seen.add(y.index); st.append(y)
            comp[len(comp)] = grp
        big = max(len(g) for g in comp.values())
        junk = [v for g in comp.values() if len(g) < 0.01 * big for v in g]
        if junk: bmesh.ops.delete(b, geom=junk, context="VERTS")
        b.to_mesh(p.data); b.free()
        isl = [n_ for n_ in isl if n_ >= 0.01 * max(isl)]
    orig = np.empty(len(p.data.polygons), np.int32); p.data.attributes["nf_orig"].data.foreach_get("value", orig)
    lb = np.empty(len(p.data.polygons), np.int32); p.data.attributes["nf_label"].data.foreach_get("value", lb)
    purity = float((lb[orig == 1] == k).mean()) if (orig == 1).any() else 0.0
    restore_normals(p)
    pieces.append(p)
    report.append(dict(n=k + 1, name=p.name, faces=len(p.data.polygons), orig_faces=int(orig.sum()), cap_faces=int((orig == 0).sum()),
                       volume_cm3=round(vol * 1e6, 1), nonmanifold_edges=nme, islands=len(isl), island_verts=sorted(isl, reverse=True)[:4],
                       label_purity=round(purity, 4)))
    log("%-16s faces %6d caps %5d vol %8.1f cm3 nm %d islands %d purity %.3f" % (p.name, len(p.data.polygons), (orig == 0).sum(), vol * 1e6, nme, len(isl), purity))
bpy.data.objects.remove(solid)
tot = sum(r["volume_cm3"] for r in report)
log("pieces %d  total volume %.1f cm3 (solid %.1f, overlap %.2f%%)" % (len(pieces), tot, SOLID_VOL * 1e6, 100 * (tot / (SOLID_VOL * 1e6) - 1)))
json.dump(dict(solid_volume_cm3=round(SOLID_VOL * 1e6, 1), grey_uv=GREY_UV, pitch=PITCH, eps=EPS, pieces=report), open(os.path.join(OUT, "cut_report.json"), "w"), indent=1)
bpy.ops.file.pack_all()
bpy.ops.wm.save_as_mainfile(filepath=os.path.join(OUT, "pieces.blend"))
log("saved", os.path.join(OUT, "pieces.blend"))
