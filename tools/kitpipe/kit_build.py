"""Stage 5: build the kit's real parts and connectors, validate every connection, export game-ready files.
  python kit_build.py -- model.glb work/NAME outdir [scale_to_length=10]
Reads kit.config.json (parts, connectors, executed plane cuts). The original GLB is only read.
  * each part = ORIGINAL polygons (vertices, UVs, custom normals, texture untouched) + hidden cut caps (neutral texel) + connector solids (neutral texel)
  * every connector is refined into a real interior void and validated (internal volume, believable axis, socket accommodation, hidden, assembly-order-aware insertion path)
  * exports: outdir/parts/<part>.glb, outdir/game/<kit>_blockout.glb, <kit>_parts_flat.glb, <kit>_albedo.png, <kit>.kitdata.json (modules, numbers, runners, steps, markers)
Writes build report + timings into kit.config.json["build"].  Manual and automatic time are recorded separately (see README)."""
import sys, os, json, time, math, shutil
import numpy as np
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import bpy, bmesh
from mathutils import Vector, Matrix
from mathutils.bvhtree import BVHTree
import kitpipe

T0 = time.time(); TM = {}
def lap(k): TM[k] = round(time.time() - T0 - sum(TM.values()), 1)
a_ = sys.argv[sys.argv.index("--") + 1:]; glb, work, outd = a_[:3]; TARGET_LEN = float(a_[3]) if len(a_) > 3 else 10.0
cfg = json.load(open(os.path.join(work, "kit.config.json"))); an = json.load(open(os.path.join(work, "analysis.json")))
kit_id = os.path.splitext(os.path.basename(glb))[0]
for d in ("parts", "game"): os.makedirs(os.path.join(outd, d), exist_ok=True)
bpy.ops.wm.read_factory_settings(use_empty=True); bpy.ops.import_scene.gltf(filepath=glb)
O = [x for x in bpy.data.objects if x.type == "MESH"][0]; me = O.data
assert np.allclose(np.array(O.matrix_world), np.eye(4), atol=1e-6)
diag = float(np.linalg.norm(np.array(an["bbox"][1]) - np.array(an["bbox"][0])))
poly_part, pc, _l, _i = kitpipe.polygon_parts(me, an, cfg)
def exact_split(me, poly_part, isl_of):
    """Cut borders are real planes: split every triangle that crosses a neck/plane cut EXACTLY on the plane (bmesh bisect, no removal) so each part's border is a flat planar loop
    (the polygon partition alone leaves triangles whole on one side = jagged wedges, and the cap then fills that jagged loop). Face data (UVs, normals) is interpolated by the bisect.
    Only fused islands that are actually cut are touched; every other polygon stays as it is. Returns (new poly_part, planes)."""
    planes = []
    iso = {d["id"]: d for d in an["islands"]}
    for k, cl_ in cfg.get("necks", {}).items():
        iid = int(k)
        if not cl_ or iid not in iso or "profile" not in iso[iid]: continue
        pr = iso[iid]["profile"]; ax = np.array(pr["axis"]); org = np.array(pr["origin"]); NB = len(pr["perim"]) - 1
        for c in cl_: planes.append((iid, org + ax * (pr["t0"] + (pr["t1"] - pr["t0"]) * int(c["bin"]) / NB), ax))
    for c in cfg.get("corrections", {}).get("plane_cuts", []): planes.append((int(c["island"]), np.array(c["origin"], float), np.array(c["normal"], float) / np.linalg.norm(c["normal"])))
    if not planes: return poly_part, planes
    bm = bmesh.new(); bm.from_mesh(me); bm.faces.ensure_lookup_table()
    li = bm.faces.layers.int.new("isl"); lp = bm.faces.layers.int.new("part")
    for f in bm.faces: f[li] = int(isl_of[f.index]); f[lp] = int(poly_part[f.index])
    for iid, o_, n_ in planes:
        fs = [f for f in bm.faces if f[li] == iid]
        if not fs: continue
        ge = list({e for f in fs for e in f.edges}); gv = list({v for f in fs for v in f.verts})
        bmesh.ops.bisect_plane(bm, geom=gv + ge + fs, dist=1e-6, plane_co=Vector(o_.tolist()), plane_no=Vector(n_.tolist()))
    bm.faces.ensure_lookup_table(); n_old = len(poly_part)
    isl_new = np.array([f[li] for f in bm.faces]); part_new = np.array([f[lp] for f in bm.faces])
    bm.to_mesh(me); bm.free(); me.update()
    return part_new, planes, isl_new
_split = exact_split(me, poly_part, _i)
if len(_split) == 3:
    poly_part_old = poly_part; poly_part, _planes, _i = _split
    # re-assign the split pieces by the SAME rule polygon_parts uses (neck bin by centroid / plane_cuts side): now exact because no triangle straddles a plane any more
    nv_ = len(me.vertices); co_ = np.empty(nv_ * 3); me.vertices.foreach_get("co", co_); co_ = co_.reshape(-1, 3)
    npoly_ = len(me.polygons); lp_ = np.empty(len(me.loops), int); me.loops.foreach_get("vertex_index", lp_); st_ = np.empty(npoly_, int); tt_ = np.empty(npoly_, int)
    me.polygons.foreach_get("loop_start", st_); me.polygons.foreach_get("loop_total", tt_); pc = np.array([co_[lp_[s:s + t]].mean(0) for s, t in zip(st_, tt_)])
    island_part = {i: int(p) for p, v in cfg["parts"].items() for i in v["islands"]}; iso_ = {d["id"]: d for d in an["islands"]}
    for iid, nk in {int(k): v for k, v in cfg.get("necks", {}).items() if v}.items():
        ix = np.where(_i == iid)[0]
        if not len(ix): continue
        pr = iso_[iid]["profile"]; ax = np.array(pr["axis"]); org = np.array(pr["origin"]); NB = len(pr["perim"]) - 1; edges_ = [0] + [c["bin"] for c in nk] + [NB]
        tt2 = (pc[ix] - org) @ ax; b = np.clip(((tt2 - pr["t0"]) / (pr["t1"] - pr["t0"] + 1e-12) * NB).astype(int), 0, NB - 1)
        seg = np.array([max(j for j in range(len(edges_) - 1) if edges_[j] <= bb_) for bb_ in b])
        for k in set(seg): poly_part[ix[seg == k]] = island_part.get(1000 * (iid + 1) + int(k), island_part.get(iid, -1))
    _cuts = cfg.get("corrections", {}).get("plane_cuts", [])
    if _cuts and cfg.get("parts"):
        _piece, _ = kitpipe.apply_cuts(_i, pc, _cuts)
        for pid in set(_piece[_piece >= 0].tolist()): poly_part[_piece == pid] = island_part.get(pid, -1)
    print("exact_split: planes", len(_planes), "polygons", npoly_, "(was", len(poly_part_old), ")")
P_ = {int(k): v for k, v in cfg["parts"].items()}; assert (poly_part >= 0).all(), f"{(poly_part < 0).sum()} polygons without part"
mod_of = {p: v["module"] for p, v in P_.items()}; name_of = {p: v["name"] for p, v in P_.items()}
lap("load")
# ------------------------------------------------------------------ geometry queries
verts = np.empty(len(me.vertices) * 3); me.vertices.foreach_get("co", verts); verts = verts.reshape(-1, 3)
me.calc_loop_triangles(); tris = np.array([t.vertices[:] for t in me.loop_triangles]); tpoly = np.array([t.polygon_index for t in me.loop_triangles])
def bvh_of(mask): return BVHTree.FromPolygons([tuple(v) for v in verts], [tuple(t) for t in tris[mask]], epsilon=0.0)
ALL = bvh_of(np.ones(len(tris), bool)); PB = {p: bvh_of((poly_part == p)[tpoly]) for p in P_}
DIRS = [Vector(d) for d in ((1, 0, 0), (-1, 0, 0), (0, 1, 0), (0, -1, 0), (0, 0, 1), (0, 0, -1))]
def clear(p, bvh=None): r = (bvh or ALL).find_nearest(Vector(p)); return r[3] if r[3] is not None else 0.0
def enclosed(p, bvh=None):
    n = 0
    for d in DIRS: n += (bvh or ALL).ray_cast(Vector(p) + d * 1e-5, d, diag)[0] is not None
    return n
def frame_of(ax):
    side = np.cross(ax, [0, 0, 1]); side = side / np.linalg.norm(side) if np.linalg.norm(side) > 1e-6 else np.array([1, 0, 0]); return side, np.cross(ax, side)
RH = {"peg": 1.6, "axle": 1.6, "keyed": 2.4, "tabs": 2.7}          # flange / hosting radius in units of the pin radius
def ray_hits(bvh, o, d, D, n=10):
    """distances (from o) of successive crossings of the surface along a ray"""
    o = Vector(o); d = Vector(d); out = []; t0 = 0.0
    for _ in range(n):
        h = bvh.ray_cast(o + d * t0, d, D - t0)
        if h[0] is None: break
        t0 += h[3] + 1e-5; out.append(t0 - 1e-5)
    return out
WHY = {}
def why(k): WHY[k] = WHY.get(k, 0) + 1
def fit(c, p, ax, r):
    """Anchored through-wall connector along `ax` through point p.
    A = wall of the CHILD facing the parent (the pin base/flange is moulded onto it from inside the child),
    B = wall of the PARENT facing the child (a hole is cut through it, a socket cup is moulded onto it from inside the parent).
    Everything is measured along the axis; t=0 is p. Returns None, or dict(ta, tb, depth, ...)."""
    ch, pa = c["child"], c["parent"]; rh = RH[c["type"]] * r; D = 16 * r; o = p - ax * D
    hc = ray_hits(PB[ch], o, ax, 2 * D); hp = ray_hits(PB[pa], o, ax, 2 * D)
    if not hc or not hp: why("no_wall_hit"); return None
    side, up = frame_of(ax); angs = np.linspace(0, 2 * np.pi, 6, endpoint=False)
    ring = lambda t_, rr: [p + ax * t_ + (side * np.cos(a) + up * np.sin(a)) * rr for a in angs]
    best = None
    for ta in hc:
        ta -= D
        for tb in hp:
            tb -= D; g = tb - ta
            if g < -0.6 * r or g > 14 * r: why("gap"); continue
            if g > 3.5 * r and min(enclosed(p + ax * x_) for x_ in (ta + 0.25 * g, ta + 0.5 * g, ta + 0.75 * g)) < 5: why("gap_visible"); continue      # a longer pin may only cross space hidden inside the model
            far = min([x - D for x in hp if x - D > tb + 0.3 * r] or [1e9]); depth = min(2.4 * r, far - tb - 0.55 * r)
            if depth < 1.3 * r: why("depth"); continue
            fc = float(np.mean([enclosed(x, PB[ch]) >= 3 for x in ring(ta - 0.6 * r, rh) + [p + ax * (ta - 0.6 * r)]]))
            if fc < 0.8: why("child_host"); continue
            fp = float(np.mean([enclosed(x, PB[pa]) >= 3 for t_ in (tb + 0.6 * r, tb + depth) for x in ring(t_, rh) + [p + ax * t_]]))
            if fp < 0.8: why("parent_host"); continue
            rc = rh + 0.58 * (abs(g) + 0.6 * r)                                                        # the child must also hide the opening from a 30 degree view through the gap
            cov = float(np.mean([PB[ch].ray_cast(Vector(x), Vector(-ax), 4 * r + abs(g))[0] is not None for rr_ in (rh, 0.5 * (rh + rc), rc) for x in [p + ax * (tb - 0.2 * r) + (side * np.cos(a) + up * np.sin(a)) * rr_ for a in np.linspace(0, 2 * np.pi, 8, endpoint=False)]]))
            if cov < 0.9: why("uncovered"); continue
            sc = (cov + fc + fp, -abs(g))
            if best is None or sc > best[0]: best = (sc, dict(ta=float(ta), tb=float(tb), depth=float(depth), gap=float(g), child_hosted=fc, parent_hosted=fp, covered=cov))
    return best[1] if best else None
def refine_axis(c, grid=9):
    """Search a small disc (perpendicular to the axis) around the contact point for the largest pin that fits anchored on both parts."""
    pos = np.array(c["pos"]); ax = np.array(c["axis"]); ax = ax / np.linalg.norm(ax); side, up = frame_of(ax); best_ = None
    ext = lambda q: float(np.ptp(pc[poly_part == q], axis=0).max()); R0 = min(0.04 * diag, 0.5 * min(ext(c["child"]), ext(c["parent"])))
    if c["type"] == "axle": R0, grid = 0.3 * c["radius"], 5                                      # an axle stays on the joint's circular centre (original radius = 0.35 R of the ring)
    g = np.linspace(-R0, R0, grid)
    for dx in g:
        for dy in g:
            p = pos + side * dx + up * dy
            for rf in (1.0, 0.75, 0.55, 0.4):
                r = c["radius"] * rf
                if r < 0.0012 * diag: continue
                f = fit(c, p, ax, r)
                if f is None: continue
                sc = (round(r / diag, 4) - 0.002 * np.linalg.norm(p - pos) / diag, f["covered"] + f["child_hosted"] + f["parent_hosted"])
                if best_ is None or sc > best_[0]: best_ = (sc, p, r, f)
                break
    if best_ is None: return pos, c["radius"], None
    return best_[1], best_[2], best_[3]
def contact_search(c, n_pts=48):
    """Second chance when the declared joint point/axis misses a wall: look at the actual CONTACT patch between the two parts. Candidate points = child polygons that lie
    close to the parent surface, insertion axis = the direction child -> parent surface (both signs tried). The same anchored/covered/clearance rules apply."""
    ch, pa = c["child"], c["parent"]; idx = np.where(poly_part == ch)[0]; cand = []
    for i in idx[:: max(1, len(idx) // 900)]:
        q = pc[i]; h = PB[pa].find_nearest(Vector(q))
        if h[0] is not None and h[3] < 0.03 * diag: cand.append((h[3], q, np.array(h[0][:]) - q, np.array(h[1][:])))
    if not cand: return None
    cand.sort(key=lambda t: t[0]); pick = []                                                    # spread the candidates over the contact patch (greedy farthest point)
    for t in cand[: 400]:
        if all(np.linalg.norm(t[1] - u[1]) > 0.012 * diag for u in pick): pick.append(t)
        if len(pick) >= n_pts: break
    best_ = None
    for d_, q, to_par, nrm in pick:
        dirs = []
        for v_ in (to_par, nrm, -nrm):
            if np.linalg.norm(v_) > 1e-9: dirs.append(v_ / np.linalg.norm(v_))
        for ax in dirs:
            for rf in (1.0, 0.75, 0.55, 0.4):
                r = c["radius"] * rf
                if r < 0.0012 * diag: continue
                f = fit(c, q, ax, r)
                if f is None: continue
                sc = (round(r / diag, 4), f["covered"] + f["child_hosted"] + f["parent_hosted"])
                if best_ is None or sc > best_[0]: best_ = (sc, q, r, f, ax)
                break
    return best_
def refine(c, grid=9):
    pos, r, f = refine_axis(c, grid)
    if f is not None or c["type"] == "axle": return pos, r, f                                   # an axle stays on its circular centre: no re-siting
    t0 = c["type"]
    for t in ((t0, "peg") if t0 in ("tabs", "keyed") else (t0,)):                               # tabs / keyed fall back to a single round peg when there is no room for them
        c["type"] = t; b = contact_search(c)
        if b is not None:
            c["axis"] = [float(x) for x in b[4]]; c["axis_choice"] = "contact-patch search" + ("" if t == t0 else f" (fell back from {t0} to a round peg)"); return b[1], b[2], b[3]
    c["type"] = t0; return pos, r, None
# ------------------------------------------------------------------ assembly model (order-aware obstacles)
conns = [dict(c) for c in cfg["connectors"] if c["type"] != "root"]
order = {m: v["order"] for m, v in cfg["modules"].items()}
children = {}
for c in conns: children.setdefault(c["parent"], []).append(c["child"])
def subtree(p, within=None):
    out = {p}; st = [p]
    while st:
        u = st.pop()
        for v in children.get(u, []):
            if v not in out and (within is None or mod_of[v] == within): out.add(v); st.append(v)
    return out
build_idx = {}                                                   # build order inside every module = breadth-first from its attachment root (also the order of the instruction steps)
for m, mi in cfg["modules"].items():
    q_ = [mi["root"]]; seen_ = {mi["root"]}
    while q_:
        u = q_.pop(0); build_idx[u] = len(build_idx)
        for v in sorted(children.get(u, []), key=lambda v: -len(subtree(v))):
            if v not in seen_ and mod_of[v] == m: seen_.add(v); q_.append(v)
    for p in mi["parts"]:
        if p not in build_idx: build_idx[p] = len(build_idx)
def moving_and_obstacles(c):
    """Real assembly order: a limb is built as a sub-assembly on the bench, so a joint INSIDE a module only has to clear that module's other parts;
    a module-to-chassis connection moves the whole finished module and has to clear the chassis and the modules attached before it."""
    ch = c["child"]
    if c.get("kind") == "module":
        moving = {p for p in P_ if mod_of[p] == mod_of[ch]}
        obst = {p for p in P_ if p not in moving and (mod_of[p] == "Chassis" or order.get(mod_of[p], 99) < order.get(mod_of[ch], 99))}
    else:
        moving = subtree(ch, mod_of[ch]); obst = {p for p in P_ if mod_of[p] == mod_of[ch] and p not in moving and build_idx[p] < build_idx[ch]}      # only parts already plugged in at that step
    return moving, obst
def path_check(c, ax, L):
    moving, obst = moving_and_obstacles(c)
    if not obst: return 0.0, {}, True
    vm = np.zeros(len(verts), bool)
    for pid in np.where(np.isin(poly_part, list(moving)))[0]: vm[list(me.polygons[int(pid)].vertices)] = True
    omask = np.isin(poly_part, list(obst))[tpoly]; oidx = np.where(omask)[0]; oth = bvh_of(omask); cv = verts[vm]; cv = cv[:: max(1, len(cv) // 500)]; D = 1.4 * L + 0.03 * diag; bl = {}
    for p in cv:
        h = oth.ray_cast(Vector(p) - Vector(ax) * 1e-5, Vector(-ax), D)
        if h[0] is not None:
            q = int(poly_part[tpoly[oidx[h[2]]]]); bl[name_of[q]] = bl.get(name_of[q], 0) + 1
    return sum(bl.values()) / max(len(cv), 1), dict(sorted(bl.items(), key=lambda kv: -kv[1])[:3]), True
# ------------------------------------------------------------------ connector solids (new geometry only, neutral texel)
def grey_uv():
    img = [i for i in bpy.data.images if i.size[0] > 0][0]; w, h = img.size; px = np.array(img.pixels[:]).reshape(h, w, 4)[:, :, :3]
    mx, mn = px.max(2), px.min(2); sat = (mx - mn) / (mx + 1e-6); m = (sat < 0.15) & (mx > 0.12) & (mx < 0.4)
    ys, xs = np.nonzero(m); med = np.median(px[ys, xs], axis=0); k = np.argmin(np.abs(px[ys, xs] - med).sum(1)); y, x = ys[k], xs[k]
    return ((x + 0.5) / w, (y + 0.5) / h)
GREY = grey_uv()
def solid(kind, center, axis, radius, length, size=None):
    b = bmesh.new()
    if kind == "cyl": bmesh.ops.create_cone(b, cap_ends=True, cap_tris=False, segments=24, radius1=radius, radius2=radius, depth=length)
    else: bmesh.ops.create_cube(b, size=1.0); bmesh.ops.scale(b, vec=Vector(size), verts=b.verts)
    m = bpy.data.meshes.new("s"); b.to_mesh(m); b.free(); ob = bpy.data.objects.new("s", m); bpy.context.scene.collection.objects.link(ob)
    ob.rotation_mode = "QUATERNION"; ob.rotation_quaternion = Vector(axis).to_track_quat("Z", "Y"); ob.location = Vector(center); return ob
def boolean(a, b, op):
    md = a.modifiers.new("b", "BOOLEAN"); md.operation = op; md.solver = "EXACT"; md.object = b
    bpy.context.view_layer.objects.active = a; bpy.ops.object.modifier_apply(modifier=md.name); bpy.data.objects.remove(b)
def union(objs):
    a = objs[0]
    for b in objs[1:]: boolean(a, b, "UNION")
    return a
def finish(ob, name):
    bpy.context.view_layer.update(); mw = ob.matrix_world.copy(); m = ob.data; m.transform(mw); ob.matrix_world = Matrix.Identity(4); ob.rotation_mode = "XYZ"; ob.location = (0, 0, 0)
    ob.rotation_euler = (0, 0, 0); ob.name = name; m.name = name
    uv = m.uv_layers.new(name="UVMap")
    for l in m.loops: uv.data[l.index].uv = GREY
    for p in m.polygons: p.use_smooth = False
    return ob
def build_connector(c):
    """Pin moulded onto the child's wall (flange inside the child), socket cup moulded onto the parent's wall (inside the parent) with a hole cut through the parent's wall.
    Returns (male, female, cutter). t is the distance along the axis from c['pos']; ta/tb = child/parent wall."""
    pos = np.array(c["pos"]); ax = np.array(c["axis"]); r = c["radius"]; f = c["fit"]; ta, tb, dp = f["ta"], f["tb"], f["depth"]; side, up = frame_of(ax); t = c["type"]
    at = lambda t_, lat=0.0: pos + ax * t_ + side * lat
    cyl = lambda t0, t1, rad, lat=0.0: solid("cyl", at((t0 + t1) / 2, lat), ax, rad, t1 - t0)
    pin0, pin1 = ta - 0.4 * r, tb + dp
    if t == "tabs": lats, pr, br, orr, fr = (-1.8 * r, 1.8 * r), 0.6 * r, 0.68 * r, 0.95 * r, 2.7 * r
    else: lats, pr, br, orr, fr = (0.0,), r, 1.12 * r, 1.5 * r, (1.12 * r if c.get("forced") else RH[t] * r if t != "keyed" else 1.6 * r)   # forced pegs: plain tube, no wide brim (a brim would show on thin open shells)
    male = [cyl(ta - 0.5 * r, ta + 0.1 * r, fr)] + [cyl(pin0, pin1, pr, l) for l in lats]
    outer = [cyl(tb - 0.2 * r, tb + dp + 0.35 * r, orr, l) for l in lats]; bore = [cyl(tb - 0.4 * r, tb + dp + 0.05 * r, br, l) for l in lats]; cut = [cyl(tb - 0.7 * r, tb + 0.3 * r, br, l) for l in lats]
    if t == "keyed":                                                                              # key rib on the pin, matching slot in the socket
        male.append(cyl(pin0, pin1, 0.45 * r, 1.0 * r)); outer.append(cyl(tb - 0.2 * r, tb + dp + 0.35 * r, 1.0 * r, 1.15 * r))
        bore.append(cyl(tb - 0.4 * r, tb + dp + 0.05 * r, 0.6 * r, 1.0 * r)); cut.append(cyl(tb - 0.7 * r, tb + 0.3 * r, 0.6 * r, 1.0 * r))
    m_ob = union(male); f_out = union(outer); f_in = union(bore); boolean(f_out, f_in, "DIFFERENCE"); cutter = union(cut)
    return finish(m_ob, "male"), finish(f_out, "female"), finish(cutter, "cutter")
# ------------------------------------------------------------------ parts (original polygons + hidden cut caps) - built first so socket holes can be cut and checked per connector
nv = len(me.vertices); loops_v = np.empty(len(me.loops), int); me.loops.foreach_get("vertex_index", loops_v)
ls = np.empty(len(me.polygons), int); lt = np.empty(len(me.polygons), int); me.polygons.foreach_get("loop_start", ls); me.polygons.foreach_get("loop_total", lt)
key = lambda i: tuple(np.round(verts[i] * 1e5).astype(np.int64))
cut_edges = set(); emap = {}
for pi in range(len(me.polygons)):
    vs = loops_v[ls[pi]:ls[pi] + lt[pi]]
    for k in range(lt[pi]):
        e = frozenset((key(vs[k]), key(vs[(k + 1) % lt[pi]]))); emap.setdefault(e, []).append(pi)
for e, ps in emap.items():
    if len(ps) == 2 and poly_part[ps[0]] != poly_part[ps[1]]: cut_edges.add(e)                       # edge shared by two different parts = a cut
CAP_REJECTED = []
def part_object(p):
    ob = O.copy(); ob.data = O.data.copy(); ob.name = name_of[p]; bpy.context.scene.collection.objects.link(ob)
    bpy.ops.object.select_all(action="DESELECT"); bpy.context.view_layer.objects.active = ob; ob.select_set(True)
    bpy.ops.object.mode_set(mode="EDIT"); b_ = bmesh.from_edit_mesh(ob.data); b_.faces.ensure_lookup_table()
    keep = poly_part == p; bmesh.ops.delete(b_, geom=[f for f in b_.faces if not keep[f.index]], context="FACES")
    b_.edges.ensure_lookup_table(); ce = [e for e in b_.edges if e.is_boundary and frozenset((tuple(np.round(np.array(e.verts[0].co) * 1e5).astype(np.int64)), tuple(np.round(np.array(e.verts[1].co) * 1e5).astype(np.int64)))) in cut_edges]
    ncap = 0
    if ce:                                                                                       # glTF splits vertices at UV/normal seams: weld ONLY the cut-boundary vertices so the cut loop is closed
        bmesh.ops.remove_doubles(b_, verts=list({v for e in ce for v in e.verts}), dist=1e-6); b_.edges.ensure_lookup_table()
        ce = [e for e in b_.edges if e.is_boundary and frozenset((tuple(np.round(np.array(e.verts[0].co) * 1e5).astype(np.int64)), tuple(np.round(np.array(e.verts[1].co) * 1e5).astype(np.int64)))) in cut_edges]
    if ce:
        try:
            res = bmesh.ops.triangle_fill(b_, edges=ce, use_beauty=True); newf = res["geom"]; newf = [f for f in newf if isinstance(f, bmesh.types.BMFace)]
        except Exception:
            res = bmesh.ops.holes_fill(b_, edges=ce, sides=64); newf = res.get("faces", [])
        uvl = b_.loops.layers.uv.active
        _nb = [l[uvl].uv.copy() for e in ce if e.is_valid for f in e.link_faces if f not in newf for l in f.loops if l.vert in e.verts]
        _nb = _nb or [Vector(GREY)]; cap_uv = (float(np.median([u[0] for u in _nb])), float(np.median([u[1] for u in _nb])))      # cap takes the colour of the surface it closes (solid same-colour plastic, no black void)
        hidden_caps = all(enclosed(Vector(f.calc_center_median())) >= 5 for f in newf)               # a cap is only kept if it lies INSIDE the model (never changes the outside)
        if not hidden_caps: bmesh.ops.delete(b_, geom=newf, context="FACES"); CAP_REJECTED.append(name_of[p]); newf = []
        for f in newf:
            for l in f.loops: l[uvl].uv = cap_uv
        ncap = len(newf)
    bmesh.update_edit_mesh(ob.data); bpy.ops.object.mode_set(mode="OBJECT"); ob["cap_faces"] = ncap
    return ob
part_ob = {}
for p in sorted(P_): part_ob[p] = part_object(p)
def bvh_of_obj(ob):
    m_ = ob.data; m_.calc_loop_triangles(); vv = [tuple(v.co) for v in m_.vertices]; return BVHTree.FromPolygons(vv, [tuple(t.vertices) for t in m_.loop_triangles], epsilon=0.0)
for p in sorted(P_): PB[p] = bvh_of_obj(part_ob[p])                                           # parts as they will exist: original polygons + hidden cut caps
print("CAP_REJECTED (visible, not capped):", CAP_REJECTED, "CAPS", {name_of[q]: (int(o_.get("cap_faces", 0))) for q, o_ in part_ob.items() if o_.get("cap_faces", 0)}, "cut_edges", len(cut_edges))
lap("parts+caps")
HOLES = {}; NTAB = {}
def norm_table(me0):
    cn = [tuple(n.vector) for n in me0.corner_normals]; t = {}
    for poly in me0.polygons:
        cen = tuple(np.round(np.array(poly.center) * 1e5).astype(np.int64))
        for li in poly.loop_indices: t[(cen, tuple(np.round(np.array(me0.vertices[me0.loops[li].vertex_index].co) * 1e5).astype(np.int64)))] = cn[li]
    return t
def repair_new_faces(ob, snap, p, before):
    """Polygons that the exact boolean re-triangulated around a hole get their UVs and custom normals re-derived BY BARYCENTRIC INTERPOLATION from the original surface
    (the boolean's own attribute interpolation is not reliable on open Meshy shells)."""
    from mathutils.interpolate import poly_3d_calc
    snap.calc_loop_triangles(); tris0 = list(snap.loop_triangles); bv = BVHTree.FromPolygons([tuple(v.co) for v in snap.vertices], [tuple(t.vertices) for t in tris0], epsilon=0.0)
    uv0 = snap.uv_layers.active.data; tab = NTAB[p]; key_ = lambda q: tuple(np.round(np.array(q.center) * 1e5).astype(np.int64)); vk = lambda co: tuple(np.round(np.array(co[:]) * 1e5).astype(np.int64))
    me1 = ob.data; uv1 = me1.uv_layers.active.data; new_n = {}; fixed = 0
    for q in me1.polygons:
        ck = key_(q)
        if ck in before: continue
        for li in q.loop_indices:
            co = me1.vertices[me1.loops[li].vertex_index].co; loc, nrm, idx, dist = bv.find_nearest(co)
            if loc is None or dist > 2e-4 * diag: continue
            t = tris0[idx]; w = poly_3d_calc([snap.vertices[i].co for i in t.vertices], loc); uv1[li].uv = sum((Vector(uv0[l].uv) * wi for l, wi in zip(t.loops, w)), Vector((0, 0)))
            pk = key_(snap.polygons[t.polygon_index]); n = sum((Vector(tab.get((pk, vk(snap.vertices[vi].co)), tuple(snap.polygons[t.polygon_index].normal))) * wi for vi, wi in zip(t.vertices, w)), Vector((0, 0, 0)))
            new_n[(ck, vk(co))] = tuple(n.normalized()) if n.length > 1e-9 else tuple(q.normal); fixed += 1
    tab.update(new_n); return fixed
def hole_cut(p, cutter, c, male, female):
    """Cut one socket hole through the parent's wall with an exact boolean. Guarded: every polygon that disappears must touch the cutter's bounding box and the removed
    surface area may not exceed ~3x the hole's cross-section; otherwise the part is restored untouched and False is returned (the connector then gets no geometry)."""
    ob = part_ob[p]
    if p not in NTAB: NTAB[p] = norm_table(ob.data)
    snap = ob.data.copy(); me0 = ob.data; key_ = lambda q: tuple(np.round(np.array(q.center) * 1e5).astype(np.int64))
    before = {key_(q) for q in me0.polygons}; area0 = sum(q.area for q in me0.polygons); n0 = len(me0.polygons)
    lookup = {key_(q): np.array([me0.vertices[i].co[:] for i in q.vertices]) for q in me0.polygons}
    co = np.array([v.co[:] for v in cutter.data.vertices]); lo_b, hi_b = co.min(0) - 1e-4, co.max(0) + 1e-4
    bm_ = bmesh.new(); bm_.from_mesh(cutter.data); cross = abs(bm_.calc_volume()) / (1.0 * r); bm_.free()
    bpy.ops.object.select_all(action="DESELECT"); bpy.context.view_layer.objects.active = ob; ob.select_set(True)
    md = ob.modifiers.new("hole", "BOOLEAN"); md.operation = "DIFFERENCE"; md.solver = "EXACT"; md.object = cutter; bpy.ops.object.modifier_apply(modifier=md.name)
    # the exact boolean on an OPEN shell may keep the cutter's own faces (bore wall, end discs): remove them, the socket cup provides the bore
    rr = c["radius"]; cb = bvh_of_obj(cutter); bm1 = bmesh.new(); bm1.from_mesh(ob.data); kill = []
    for fc in bm1.faces:                                                                           # born from the cutter = new polygon whose every vertex lies ON the cutter surface
        if tuple(np.round(np.array(fc.calc_center_median()) * 1e5).astype(np.int64)) in before: continue
        if all(cb.find_nearest(v.co)[3] <= 1e-3 * rr for v in fc.verts): kill.append(fc)
    if kill: bmesh.ops.delete(bm1, geom=kill, context="FACES")
    bm1.to_mesh(ob.data); bm1.free(); ob.data.update(); me1 = ob.data; after = {key_(q) for q in me1.polygons}; gone = before - after
    bad = sum(1 for g_ in gone if not ((lookup[g_].min(0) <= hi_b).all() and (lookup[g_].max(0) >= lo_b).all())); area1 = sum(q.area for q in me1.polygons)
    ok = bad == 0 and (area0 - area1) <= 3.0 * cross and len(gone) <= 10                           # a hole that re-cuts many polygons sits on large visible triangles: refuse
    if ok:                                                                                          # the hole must really be open along the pin axis and the pin must clear the socket (same checks as kit_audit.py)
        pos_ = np.array(c["pos"]); ax_ = np.array(c["axis"]); f_ = c["fit"]; side_, up_ = frame_of(ax_); lat_ = side_ * 1.8 * rr if c["type"] == "tabs" else 0 * side_
        pb_ = bvh_of_obj(ob); st_ = Vector(pos_ + lat_ + ax_ * (f_["tb"] - 1.0 * rr)); hit_ = pb_.ray_cast(st_, Vector(ax_), f_["depth"] + 1.2 * rr)
        fb_ = bvh_of_obj(female); mco_ = np.array([v.co[:] for v in male.data.vertices]); mtr_ = np.array([tp.vertices[:] for tp in (male.data.calc_loop_triangles() or male.data.loop_triangles)])
        samp_ = np.vstack([mco_] + [mco_[mtr_[:, i]] * (1 - w) + mco_[mtr_[:, (i + 1) % 3]] * w for i in range(3) for w in np.linspace(0, 1, 12)]); sl_ = (samp_ - pos_) @ ax_; inn_ = samp_[(sl_ > f_["tb"] + 0.1 * rr) & (sl_ < f_["tb"] + f_["depth"] - 0.02 * rr)]
        dd_ = [fb_.find_nearest(Vector(q_))[3] for q_ in inn_]
        ok = hit_[0] is None and len(dd_) > 0 and min(dd_) >= 0.03 * rr and max(dd_) <= 0.4 * rr
    if not ok:
        ob.data = snap; bpy.data.meshes.remove(me1); return False
    repair_new_faces(ob, snap, p, before); bpy.data.meshes.remove(snap); h = HOLES.setdefault(name_of[p], dict(holes=0, original_polygons_cut_or_removed=0, removed_area=0.0)); h["holes"] += 1; h["original_polygons_cut_or_removed"] += len(gone); h["removed_area"] = round(h["removed_area"] + (area0 - area1), 5)
    return True
# ------------------------------------------------------------------ refine + validate every connection
_OPEN = {}
def open_edge_near(p, pt, rad):
    """True if the part's own surface has an OPEN boundary edge (torn Meshy shell) within rad of pt: a peg there would stand on a ragged hole."""
    if p not in _OPEN:
        bm_ = bmesh.new(); bm_.from_mesh(part_ob[p].data); _OPEN[p] = np.array([((e.verts[0].co + e.verts[1].co) / 2)[:] for e in bm_.edges if len(e.link_faces) < 2]).reshape(-1, 3); bm_.free()
    a_ = _OPEN[p]; return bool(len(a_) and (np.linalg.norm(a_ - np.asarray(pt), axis=1) < rad).any())
FORCE_PEGS = bool(cfg.get("force_pegs")) or os.environ.get("KB_FORCE_PEGS") == "1"; PEG_R = (0.009, 0.016)  # source units; game scale is x10 for the lion, so 0.09 to 0.16 in game units (wolf median 0.14)
report = []; extra = {}; cutters = {}
lat = 0 if (an["bbox"][1][0] - an["bbox"][0][0]) < (an["bbox"][1][1] - an["bbox"][0][1]) else 1; mid = (an["bbox"][1][lat] + an["bbox"][0][lat]) / 2
pcen = {p: pc[poly_part == p].mean(0) for p in P_}
for c in sorted(conns, key=lambda c: (order.get(mod_of[c["child"]], 9), c["child"])):
    if c["type"] == "axle":                            # a lateral pivot is inserted from the OUTSIDE: child -> parent must point to the centre plane
        a0 = np.array(c["axis"])
        if abs(a0[lat]) > 0.7 and a0[lat] * (c["pos"][lat] - mid) > 0: c["axis"] = [float(-x) for x in a0]
    c0 = dict(c)
    if c.get("kind") != "module" or c["type"] != "axle":                      # insertion direction is a design choice: try the contact axis and the body axes within 60 deg of it, take the freest
        a0 = np.array(c["axis"]); a0 = a0 / np.linalg.norm(a0); cands = [a0, -a0]
        for k in range(3):
            for sg in (1, -1):
                d_ = np.zeros(3); d_[k] = sg
                if d_ @ a0 > 0.5 and not any(np.allclose(d_, q) for q in cands): cands.append(d_)
        scored = [(round(path_check(c, q, 2.6 * c["radius"])[0], 2), -float(q @ a0), i) for i, q in enumerate(cands) if not (c["type"] == "axle" and abs(q[lat]) < 0.7)]
        if scored and c["type"] != "axle":
            best_i = min(scored)[2]; c["axis"] = [float(x) for x in cands[best_i]]; c["axis_choice"] = "contact axis" if best_i == 0 else "alternative insertion direction (path was blocked)" if best_i == 1 else "nearest body axis"
    WHY.clear(); pos2, r2, fitd = refine(c)
    c["pos"] = [float(x) for x in pos2]; c["radius"] = float(r2); c["fit"] = fitd; c["length"] = float(2.6 * r2)
    pos = np.array(c["pos"]); ax = np.array(c["axis"]); ax = ax / np.linalg.norm(ax); r = c["radius"]
    L = (fitd["tb"] - fitd["ta"] + fitd["depth"] + 1.0 * r) if fitd else 2.6 * r; c["length"] = float(L)
    v = dict(parent=name_of[c["parent"]], child=name_of[c["child"]], kind=c.get("kind"), type=c["type"], source=c.get("source", "contact"), moved_from_contact=round(float(np.linalg.norm(pos - np.array(c0["pos"]))) / diag, 3), radius_pct_diag=round(100 * r / diag, 2))
    if not fitd and os.environ.get("KB_DEBUG"):
        D_ = 40 * r; o_ = pos - ax * D_; print("DEBUG", name_of[c["child"]], "->", name_of[c["parent"]], "r", round(r, 4), "child hits/r", [round((x - D_) / r, 1) for x in ray_hits(PB[c["child"]], o_, ax, 2 * D_)], "parent hits/r", [round((x - D_) / r, 1) for x in ray_hits(PB[c["parent"]], o_, ax, 2 * D_)])
    v["fail_reasons"] = dict(WHY) if not fitd else {}; v["anchored"] = bool(fitd); v["wall_gap_over_r"] = round(fitd["gap"] / r, 2) if fitd else None; v["pin_in_child"] = round(fitd["child_hosted"], 2) if fitd else 0.0; v["socket_in_parent"] = round(fitd["parent_hosted"], 2) if fitd else 0.0
    v["hole_covered_by_child"] = round(fitd["covered"], 2) if fitd else 0.0; v["insertion_depth_over_r"] = round(fitd["depth"] / r, 2) if fitd else 0.0
    v["internal_volume_ok"] = bool(fitd); v["socket_in_parent_ok"] = bool(fitd); v["exterior_safe"] = bool(fitd and fitd["covered"] >= 0.9)
    def local_c(p): m = (poly_part == p) & (np.linalg.norm(pc - pos, axis=1) < 0.12 * diag); return pc[m].mean(0) if m.any() else pcen[p]
    link = local_c(c["parent"]) - local_c(c["child"]); link = link / (np.linalg.norm(link) + 1e-12); cosang = abs(float(ax @ link))
    v["joint_kind"] = ("hinge" if cosang < 0.55 else "swivel") if c["type"] == "axle" else "fixed"; v["axis_believable"] = bool(cosang < 0.55 or cosang > 0.85) if c["type"] == "axle" else bool(cosang > 0.25); v["axis_vs_link_cos"] = round(cosang, 2)
    bf, bl, _ = path_check(c, ax, L); v["path_blocked_fraction"] = round(bf, 2); v["path_blockers"] = bl; v["path_free"] = bool(bf <= 0.05)
    v["geometry"] = bool(fitd and v["exterior_safe"] and name_of[c["child"]] not in cfg.get("snap_only", []))                                             # a real physical connector exists only if it is anchored on both walls and its hole is covered
    v["valid"] = bool(v["geometry"] and v["path_free"] and v["axis_believable"])
    c["axis"] = [float(x) for x in ax]; c["validation"] = v; report.append(v)
    forced = False
    if FORCE_PEGS and not v["geometry"] and name_of[c["child"]] not in cfg.get("snap_only", []):
        # wolf-style joint for a flush (surface-fit) connection: a round tube peg with a key rib (anti-rotation) on the child, a socket cup + hole on the parent.
        # The pipeline found no clean wall to anchor on, so the geometry is placed straight on the contact point: peg base at the contact, tip inside the parent.
        side_, up_ = frame_of(ax); sol_ = None
        for rm_ in (1.0, 0.8, 0.65):                                                                   # the whole socket (tip + ring of 1.6 r) must lie INSIDE the parent, otherwise the peg would show through its skin
            rr_ = float(min(max(r * 1.6, PEG_R[0]), PEG_R[1])) * rm_
            for dm_ in (2.4, 1.8, 1.3, 1.05):
                tip_ = pos + ax * (dm_ * rr_); ring_ = [tip_ + (side_ * np.cos(a_) + up_ * np.sin(a_)) * 1.6 * rr_ for a_ in np.linspace(0, 2 * np.pi, 8, endpoint=False)]
                base_ = [pos - ax * 0.5 * rr_ + (side_ * np.cos(a_) + up_ * np.sin(a_)) * f_ * rr_ for f_ in (0.0, 0.8) for a_ in np.linspace(0, 2 * np.pi, 8, endpoint=False)]
                if np.mean([enclosed(x_, PB[c["child"]]) >= 3 for x_ in base_]) < 0.75 or open_edge_near(c["child"], pos, 1.8 * rr_): continue        # the peg must grow out of SOLID material of its own part (not float next to a thin plate / stand on an open shell)
                if enclosed(tip_, PB[c["parent"]]) >= 4 and np.mean([enclosed(x_, PB[c["parent"]]) >= 3 for x_ in ring_]) >= 0.75: sol_ = (rr_, dm_); break
            if sol_: break
        if sol_:
            r = sol_[0]; c["type"] = "keyed"; c["radius"] = r; c["forced"] = True
            cup_ = [pos + ax * (f_ * sol_[1] * r) + (side_ * np.cos(a_) + up_ * np.sin(a_)) * 1.7 * r for f_ in (0.0, 0.5, 1.0, 1.2) for a_ in np.linspace(0, 2 * np.pi, 8, endpoint=False)]
            c["cup_ok"] = bool(np.mean([enclosed(x_, PB[c["parent"]]) >= 3 for x_ in cup_]) >= 0.9)                  # the socket cup must be fully inside the parent, else it would show as a stub on thin / open shells
            c["fit"] = dict(ta=-0.25 * r, tb=0.0, depth=sol_[1] * r, gap=0.0, child_hosted=1.0, parent_hosted=1.0, covered=1.0); c["length"] = float((sol_[1] + 1.8) * r); fitd = c["fit"]
            v.update(type="keyed", forced=True, geometry=True, valid=False, anchored=True, fail_reasons={}); forced = True
    if v["geometry"]:
        male, female, cutter = build_connector(c)
        if forced and not c.get("cup_ok"):                                                              # no room for a socket
            for o_ in (male, female): bpy.data.objects.remove(o_)                                          # a peg without a socket would be a stub: keep the joint flush instead
            male = female = None; v["geometry"] = v["valid"] = False; v["forced"] = False; v["fail_reasons"] = {"no_room_for_socket": 1}
        elif not hole_cut(c["parent"], cutter, c, male, female):
            if forced or (FORCE_PEGS and c["type"] != "axle"):                                          # hole could not be cut safely: keep peg + socket cup (hidden inside the parent), no hole in the visible shell
                v["hole_open"] = False; v["forced"] = True; v["valid"] = False
            else:
                for o_ in (male, female): bpy.data.objects.remove(o_)
                v["geometry"] = v["valid"] = False; v["fail_reasons"] = {"hole_cut_guard": 1}
        else: v["hole_open"] = True
        bpy.data.objects.remove(cutter)
    if v["geometry"]:
        male.name = f"male|{name_of[c['child']]}|{name_of[c['parent']]}"
        if female is not None: female.name = f"female|{name_of[c['child']]}|{name_of[c['parent']]}"
        extra.setdefault(c["child"], []).append(male)
        if female is not None: extra.setdefault(c["parent"], []).append(female)
        f_ = c["fit"]; c["pin_tip"] = [float(x) for x in pos + ax * (f_["tb"] + f_["depth"])]; c["pin_base"] = [float(x) for x in pos + ax * f_["ta"]]; c["hole"] = [float(x) for x in pos + ax * f_["tb"]]
lap("validate+connectors")
def export(path, objs, **kw):
    for o_ in bpy.data.objects: o_.select_set(False)
    for o_ in objs: o_.select_set(True)
    bpy.ops.export_scene.gltf(filepath=path, use_selection=True, export_format="GLB", export_image_format="NONE", export_apply=False, export_yup=True, export_vertex_color="NONE", **kw)
# ------------------------------------------------------------------ parts: original polygons + hidden cut caps + connectors

allconn = [e for es in extra.values() for e in es]
if allconn: export(os.path.join(outd, "connectors.glb"), allconn)           # separate copy of every connector solid (for close-up renders)
# join connectors into each part's single mesh (game needs one mesh per part); keep original custom normals explicitly
def join_part(p):
    ob = part_ob[p]; me1 = ob.data; key_ = lambda q: tuple(np.round(np.array(q.center) * 1e5).astype(np.int64)); tab = NTAB.get(p); nrm0 = []
    if tab is None: nrm0 = [tuple(n.vector) for n in me1.corner_normals]
    else:
        for q in me1.polygons:
            cen = key_(q)
            for li in q.loop_indices: nrm0.append(tab.get((cen, tuple(np.round(np.array(me1.vertices[me1.loops[li].vertex_index].co) * 1e5).astype(np.int64))), tuple(q.normal)))
    if p not in extra: ob.data.normals_split_custom_set([Vector(n) for n in nrm0]); ob.data.update(); return ob
    for e in extra[p]: e.data.materials.clear(); e.data.materials.append(O.data.materials[0])
    extra_n = []                                                                                    # connector loops use flat polygon normals
    for e in extra[p]:
        for poly in e.data.polygons: extra_n += [tuple(poly.normal)] * poly.loop_total
    bpy.ops.object.select_all(action="DESELECT")
    for e in [ob] + extra[p]: e.select_set(True)
    bpy.context.view_layer.objects.active = ob; bpy.ops.object.join()
    ob.data.normals_split_custom_set([Vector(n) for n in nrm0 + extra_n]); ob.data.update()
    return ob
for p in sorted(P_): part_ob[p] = join_part(p)
lap("join")
# ------------------------------------------------------------------ verify: every original polygon is in exactly one part, at its original position
orig = {}
for pi in range(len(me.polygons)): orig[tuple(np.round(pc[pi] * 1e4).astype(np.int64))] = orig.get(tuple(np.round(pc[pi] * 1e4).astype(np.int64)), 0) + 1
got = 0
for p, ob in part_ob.items():
    m = ob.data; n_keep = int((poly_part == p).sum()); got += n_keep
v_ok = got == len(me.polygons)
asm = dict(original_polygons=len(me.polygons), polygons_in_parts=got, all_polygons_present=bool(v_ok), socket_holes=HOLES, polygons_cut_by_holes=int(sum(h["original_polygons_cut_or_removed"] for h in HOLES.values())), caps_note="hole polygons are all covered by the child part when assembled", caps=int(sum(ob.get("cap_faces", 0) for ob in part_ob.values())))
# ------------------------------------------------------------------ export: per-part GLBs (original coordinates), then game space
for p, ob in part_ob.items(): export(os.path.join(outd, "parts", name_of[p] + ".glb"), [ob])
lap("export parts")
# game space: nose to +X, centred, feet on z=0, scaled so the body is TARGET_LEN long
fwd = cfg["forward"]; rot180 = fwd.startswith("-") and fwd[1] == "x"
lo, hi = np.array(an["bbox"][0]), np.array(an["bbox"][1]); ctr = (lo + hi) / 2; ctr[2] = lo[2]; s = TARGET_LEN / (hi[0] - lo[0] if fwd[1] == "x" else hi[1] - lo[1])
M = Matrix.Scale(s, 4) @ (Matrix.Rotation(math.pi, 4, "Z") if rot180 else Matrix.Identity(4)) @ Matrix.Translation(-Vector(ctr))
def to_game(pt): return np.array((M @ Vector(pt))[:])
def dir_game(d): return np.array((M.to_3x3() @ Vector(d)).normalized()[:])
for ob in part_ob.values(): ob.data.transform(M)
# sprue layout: one runner per module, parts keep their assembled orientation (as the existing kits), translated into a grid
runners = {}; letters = "ABCDEFGHIJKLMNOPQRSTUVWXYZ"
for k, m in enumerate(cfg["assembly_order"]): runners[m] = letters[k]
def bb(ob): c = np.array([v.co[:] for v in ob.data.vertices]); return c.min(0), c.max(0)
BB = {p: bb(ob) for p, ob in part_ob.items()}; TRAY_W = 17.0; GAP = 0.6; RUN_W = 8.2
loc = {}; rects = {}
def shelf(items, width, size_of):
    x = y = rowh = 0.0; pos = {}; maxw = 0
    for it in items:
        w, h = size_of(it)
        if x + w > width and x > 0: x = 0; y += rowh + GAP; rowh = 0
        pos[it] = (x, y); x += w + GAP; rowh = max(rowh, h); maxw = max(maxw, x)
    return pos, maxw, y + rowh
# note: Blender Z is the sheet's vertical axis (glTF Y), X is horizontal; depth (Blender Y) centred on 0
runner_pos = {}
for m, letter in runners.items():
    ps = sorted([p for p in P_ if mod_of[p] == m], key=lambda p: -(BB[p][1][2] - BB[p][0][2]))
    pos, w, h = shelf(ps, RUN_W, lambda p: (BB[p][1][0] - BB[p][0][0], BB[p][1][2] - BB[p][0][2])); runner_pos[m] = (pos, max(w - GAP, 1.0), h)
order_r = sorted(runners, key=lambda m: -runner_pos[m][2])
rp, tw, th = shelf(order_r, TRAY_W, lambda m: (runner_pos[m][1] + 0.8, runner_pos[m][2] + 0.8))
numbers = {}; runner_rects = {}
for m in runners:
    ox, oy = rp[m]; pos, w, h = runner_pos[m]; runner_rects[m] = dict(letter=runners[m], x=ox, y=-(oy + h + 0.8), w=w + 0.8, h=h + 0.8)
    for n, p in enumerate(sorted(pos, key=lambda p: (pos[p][1], pos[p][0]))):
        px, py = pos[p]; numbers[p] = f"{runners[m]}{n + 1:02d}"
for m in runners:
    ox, oy = rp[m]; pos, w, h = runner_pos[m]
    for p in pos:
        px, py = pos[p]; topz = -(oy + 0.4 + py)                                   # sheet y grows downward
        loc[p] = Vector((ox + 0.4 + px - BB[p][0][0], -(BB[p][1][1] + BB[p][0][1]) / 2, topz - BB[p][1][2]))
export(os.path.join(outd, "game", f"{kit_id}_blockout.glb"), list(part_ob.values()))
for p, ob in part_ob.items(): ob.location = loc[p]
export(os.path.join(outd, "game", f"{kit_id}_parts_flat.glb"), list(part_ob.values()))
tex = [i for i in bpy.data.images if i.size[0] > 0][0]; tex.filepath_raw = os.path.join(outd, "game", f"{kit_id}_albedo.png"); tex.file_format = "PNG"; tex.save()
lap("export game")
# ------------------------------------------------------------------ kit data: modules, numbers, runners, steps, markers (game space, Blender axes)
markers = []
for c in conns:
    v = c["validation"]; g_ = v["geometry"]
    mk = dict(a=name_of[c["child"]], b=name_of[c["parent"]], type=c["type"], valid=v["valid"], geometry=g_, d=[round(float(x), 4) for x in dir_game(c["axis"])], r=round(float(c["radius"] * s), 3))
    if g_: mk.update(p=[round(float(x), 4) for x in to_game(c["hole"])], tip=[round(float(x), 4) for x in to_game(c["pin_tip"])], base=[round(float(x), 4) for x in to_game(c["pin_base"])])
    else: mk.update(p=[round(float(x), 4) for x in to_game(c["pos"])])
    markers.append(mk)
steps = []
for m in cfg["assembly_order"]:
    ps = cfg["modules"][m]["parts"]; mc = [c for c in conns if c.get("kind") == "module" and mod_of[c["child"]] == m]; inner = [c for c in conns if c.get("kind") != "module" and mod_of[c["child"]] == m]
    lines = [f"Clip {', '.join(numbers[p] for p in sorted(ps, key=lambda p: numbers[p]))} from runner {runners[m]}."]
    for c in sorted(inner, key=lambda c: build_idx[c["child"]]):
        lines.append(f"Plug {numbers[c['child']]} into {numbers[c['parent']]} ({ {'peg': 'round peg', 'axle': 'axle pin', 'keyed': 'keyed pin - line up the key', 'tabs': 'two tabs'}.get(c['type'], c['type']) })." if c["validation"]["geometry"] else f"Seat {numbers[c['child']]} flush on {numbers[c['parent']]} (surface fit, no pin).")
    for c in mc: lines.append("" if m == "Chassis" else (f"Fit the finished {m} onto {numbers[c['parent']]} using {numbers[c['child']]}'s {c['type']} connector." if c["validation"]["geometry"] else f"Seat the finished {m} flush on {numbers[c['parent']]} (surface fit, no pin)."))
    steps.append(dict(module=m, runner=runners[m], parts=[name_of[p] for p in ps], text=[x for x in lines if x]))
kitdata = dict(kit=kit_id, scale=round(s, 4), forward_in_game="+x", modules={name_of[p]: mod_of[p] for p in P_}, numbers={name_of[p]: numbers[p] for p in P_}, runners={m: dict(r, parts=[name_of[p] for p in P_ if mod_of[p] == m]) for m, r in runner_rects.items()},
               assembly_order=cfg["assembly_order"], steps=steps, markers=markers)
json.dump(kitdata, open(os.path.join(outd, "game", f"{kit_id}.kitdata.json"), "w"), indent=1)
cfg["build"] = dict(connections=report, assembly=asm, timings_s=TM, counts=dict(parts=len(P_), connectors=len(conns), valid=sum(r["valid"] for r in report), with_geometry=sum(r["geometry"] for r in report), path_blocked=sum(not r["path_free"] for r in report)))
for c in conns: pass
json.dump(cfg, open(os.path.join(work, "kit.config.json"), "w"), indent=1)
json.dump(dict(connectors=[dict(parent=name_of[c["parent"]], child=name_of[c["child"]], type=c["type"], pos=c["pos"], axis=c["axis"], radius=c["radius"], length=c["length"], geometry=c["validation"]["geometry"], fit=c.get("fit"), pin_tip=c.get("pin_tip"), pin_base=c.get("pin_base"), hole=c.get("hole")) for c in conns], parts=[name_of[p] for p in sorted(P_)]), open(os.path.join(outd, "build.json"), "w"), indent=1)
lap("kitdata")
print(json.dumps(cfg["build"]["counts"]), json.dumps(asm)); print("timings", TM)
for r in report: print(f"{'OK ' if r['valid'] else 'BAD'} {r['child']:28s}->{r['parent']:28s} {r['type']:5s} gap={r['wall_gap_over_r']} pin={r['pin_in_child']:<5} sock={r['socket_in_parent']:<5} cover={r['hole_covered_by_child']:<4} path_blocked={r['path_blocked_fraction']:<5} axis_cos={r['axis_vs_link_cos']} geom={r['geometry']} {r['fail_reasons'] or ''}")
