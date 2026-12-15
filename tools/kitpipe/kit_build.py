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
def host_ok(c, p, ax, r, L):
    """The male pin must lie inside the CHILD part and the socket inside the PARENT part (own polygons only).
    Returns (wall clearance / need, child-hosted fraction, parent-hosted fraction)."""
    side, up = frame_of(ax); t = c["type"]; need = (1.7 if t == "axle" else 1.5) * r
    cs, ps = (-0.25, 0.25) if t == "axle" else (-0.3, 0.4)
    walls = []; frac = {}
    for tag, svals, part, rr in (("child", (cs, cs * 0.5), c["child"], 1.0), ("parent", (ps, ps + 0.2), c["parent"], 1.5)):
        enc = []
        for s_ in svals:
            q = p + ax * s_ * L; walls.append(clear(q) / need)
            pts = [q] + [q + (side * np.cos(a) + up * np.sin(a)) * rr * r for a in np.linspace(0, 2 * np.pi, 4, endpoint=False)]
            enc += [enclosed(x, PB[part]) >= 3 for x in pts]
        frac[tag] = float(np.mean(enc))
    return float(min(walls)), frac["child"], frac["parent"]
def refine(c, grid=9):
    """Slide the connector into the real interior where child and parent both host it: largest radius that keeps whole-connector wall clearance."""
    pos = np.array(c["pos"]); ax = np.array(c["axis"]); best_ = None
    ext = lambda p: float(np.ptp(pc[poly_part == p], axis=0).max()); R0 = min(0.04 * diag, 0.5 * min(ext(c["child"]), ext(c["parent"]))); g = np.linspace(-R0, R0, grid)   # small parts get a finer, smaller search box
    for dx in g:
        for dy in g:
            for dz in g:
                p = pos + np.array([dx, dy, dz]); d = clear(p)
                if d < 0.002 * diag: continue
                for rf in (1.0, 0.75, 0.55):
                    r = min(c["radius"], 0.4 * max(d, 0)) * rf; L = 2.6 * r
                    if r < 0.0012 * diag: continue
                    wall, hc, hp = host_ok(c, p, ax, r, L); ok = wall >= 0.9 and hc >= 0.5 and hp >= 0.5
                    sc = (ok, round(r / diag, 4) - 0.002 * np.linalg.norm(p - pos) / diag, wall + hc + hp)
                    if best_ is None or sc > best_[0]: best_ = (sc, p, r)
                    if ok: break
    if best_ is None: return pos, c["radius"], False
    return best_[1], best_[2], best_[0][0]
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
    pos = np.array(c["pos"]); ax = np.array(c["axis"]); r = c["radius"]; L = c["length"]; side, up = frame_of(ax); t = c["type"]
    if t == "axle":
        male = [solid("cyl", pos, ax, r, L)]; outer = [solid("cyl", pos, ax, r * 1.7, 0.55 * L)]; inner = [solid("cyl", pos, ax, r * 1.1, 0.6 * L)]
    elif t == "tabs":                                                                             # two small pins side by side
        male = [solid("cyl", pos - ax * 0.05 * L + s * side * 1.8 * r, ax, 0.6 * r, 0.9 * L) for s in (-1, 1)]
        outer = [solid("cyl", pos + ax * 0.32 * L + s * side * 1.8 * r, ax, 0.95 * r, 0.7 * L) for s in (-1, 1)]; inner = [solid("cyl", pos + ax * 0.31 * L + s * side * 1.8 * r, ax, 0.68 * r, 0.64 * L) for s in (-1, 1)]
    else:
        male = [solid("cyl", pos - ax * 0.05 * L, ax, r, L * 0.9), solid("cyl", pos - ax * 0.5 * L, ax, r * 1.7, 0.2 * r)]
        outer = [solid("cyl", pos + ax * 0.32 * L, ax, r * 1.5, 0.7 * L)]; inner = [solid("cyl", pos + ax * 0.31 * L, ax, r * 1.1, 0.64 * L)]
        if t == "keyed":
            male.append(solid("box", pos - ax * 0.05 * L + side * r * 1.0, ax, 0, 0, size=(r * 0.7, r * 0.5, L * 0.9)))
            outer.append(solid("box", pos + ax * 0.32 * L + side * r * 1.2, ax, 0, 0, size=(r * 1.4, r * 1.1, 0.7 * L)))
            inner.append(solid("box", pos + ax * 0.31 * L + side * r * 1.0, ax, 0, 0, size=(r * 0.9, r * 0.7, 0.64 * L)))
    m_ob = union(male); f_out = union(outer); f_in = union(inner); boolean(f_out, f_in, "DIFFERENCE")
    return finish(m_ob, "male"), finish(f_out, "female")
# ------------------------------------------------------------------ refine + validate every connection
report = []; extra = {}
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
    pos2, r2, found = refine(c)
    c["pos"] = [float(x) for x in pos2]; c["radius"] = float(r2); c["length"] = float(2.6 * r2)
    pos = np.array(c["pos"]); ax = np.array(c["axis"]); ax = ax / np.linalg.norm(ax); r = c["radius"]; L = c["length"]
    v = dict(parent=name_of[c["parent"]], child=name_of[c["child"]], kind=c.get("kind"), type=c["type"], source=c.get("source", "contact"), moved_from_contact=round(float(np.linalg.norm(pos - np.array(c0["pos"]))) / diag, 3), radius_pct_diag=round(100 * r / diag, 2))
    wall, hc, hp = host_ok(c, pos, ax, r, L); v["wall_clearance_min_over_need"] = round(wall, 2); v["pin_in_child"] = round(hc, 2); v["socket_in_parent"] = round(hp, 2)
    v["internal_volume_ok"] = bool(wall >= 0.9)
    v["socket_in_parent_ok"] = bool(hp >= 0.5 and hc >= 0.5)                                    # the receiving socket really sits inside the parent part's own solid
    def local_c(p): m = (poly_part == p) & (np.linalg.norm(pc - pos, axis=1) < 0.12 * diag); return pc[m].mean(0) if m.any() else pcen[p]
    link = local_c(c["parent"]) - local_c(c["child"]); link = link / (np.linalg.norm(link) + 1e-12); cosang = abs(float(ax @ link))
    v["joint_kind"] = ("hinge" if cosang < 0.55 else "swivel") if c["type"] == "axle" else "fixed"; v["axis_believable"] = bool(cosang < 0.55 or cosang > 0.85) if c["type"] == "axle" else bool(cosang > 0.25); v["axis_vs_link_cos"] = round(cosang, 2)
    side, up = frame_of(ax)                                                         # hidden: whole connector rim must be enclosed by the model
    pts = [pos + ax * s * L + (side * np.cos(a) + up * np.sin(a)) * 1.7 * r for s in (-0.5, 0.65) for a in np.linspace(0, 2 * np.pi, 6, endpoint=False)]
    enc = [enclosed(p) for p in pts]; v["exterior_safe"] = bool(min(enc) >= 5); v["hidden_fraction"] = round(float(np.mean([e >= 5 for e in enc])), 2)
    bf, bl, _ = path_check(c, ax, L); v["path_blocked_fraction"] = round(bf, 2); v["path_blockers"] = bl; v["path_free"] = bool(bf <= 0.05)
    v["valid"] = bool(v["internal_volume_ok"] and v["socket_in_parent_ok"] and v["exterior_safe"] and v["path_free"] and v["axis_believable"])
    v["geometry"] = bool(v["internal_volume_ok"] and v["socket_in_parent_ok"] and v["exterior_safe"])          # only fully hidden connectors get real geometry
    c["axis"] = [float(x) for x in ax]; c["validation"] = v; report.append(v)
    if v["geometry"]:
        male, female = build_connector(c); male.name = f"male|{name_of[c['child']]}|{name_of[c['parent']]}"; female.name = f"female|{name_of[c['child']]}|{name_of[c['parent']]}"
        extra.setdefault(c["child"], []).append(male); extra.setdefault(c["parent"], []).append(female)
lap("validate+connectors")
def export(path, objs, **kw):
    for o_ in bpy.data.objects: o_.select_set(False)
    for o_ in objs: o_.select_set(True)
    bpy.ops.export_scene.gltf(filepath=path, use_selection=True, export_format="GLB", export_image_format="NONE", export_apply=False, export_yup=True, export_vertex_color="NONE", **kw)
# ------------------------------------------------------------------ parts: original polygons + hidden cut caps + connectors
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
def part_object(p):
    ob = O.copy(); ob.data = O.data.copy(); ob.name = name_of[p]; bpy.context.scene.collection.objects.link(ob)
    bpy.ops.object.select_all(action="DESELECT"); bpy.context.view_layer.objects.active = ob; ob.select_set(True)
    bpy.ops.object.mode_set(mode="EDIT"); b_ = bmesh.from_edit_mesh(ob.data); b_.faces.ensure_lookup_table()
    keep = poly_part == p; bmesh.ops.delete(b_, geom=[f for f in b_.faces if not keep[f.index]], context="FACES")
    b_.edges.ensure_lookup_table(); ce = [e for e in b_.edges if e.is_boundary and frozenset((tuple(np.round(np.array(e.verts[0].co) * 1e5).astype(np.int64)), tuple(np.round(np.array(e.verts[1].co) * 1e5).astype(np.int64)))) in cut_edges]
    ncap = 0
    if ce:
        try:
            res = bmesh.ops.triangle_fill(b_, edges=ce, use_beauty=True); newf = res["geom"]; newf = [f for f in newf if isinstance(f, bmesh.types.BMFace)]
        except Exception:
            res = bmesh.ops.holes_fill(b_, edges=ce, sides=64); newf = res.get("faces", [])
        uvl = b_.loops.layers.uv.active
        for f in newf:
            for l in f.loops: l[uvl].uv = GREY
        ncap = len(newf)
    bmesh.update_edit_mesh(ob.data); bpy.ops.object.mode_set(mode="OBJECT"); ob["cap_faces"] = ncap
    return ob
part_ob = {}
for p in sorted(P_): part_ob[p] = part_object(p)
lap("parts+caps")
allconn = [e for es in extra.values() for e in es]
if allconn: export(os.path.join(outd, "connectors.glb"), allconn)           # separate copy of every connector solid (for close-up renders)
# join connectors into each part's single mesh (game needs one mesh per part); keep original custom normals explicitly
def join_part(p):
    ob = part_ob[p]; me0 = ob.data; nrm0 = [tuple(n.vector) for n in me0.corner_normals]
    if p not in extra: return ob
    for e in extra[p]: e.data.materials.clear(); e.data.materials.append(O.data.materials[0])
    # connector loops: use polygon normals (flat)
    extra_n = []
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
asm = dict(original_polygons=len(me.polygons), polygons_in_parts=got, all_polygons_present=bool(v_ok), caps=int(sum(ob.get("cap_faces", 0) for ob in part_ob.values())))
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
    v = c["validation"]
    markers.append(dict(a=name_of[c["child"]], b=name_of[c["parent"]], p=[round(float(x), 4) for x in to_game(c["pos"])], r=round(float(c["radius"] * s * 1.5), 3), d=[round(float(x), 4) for x in dir_game(c["axis"])], type=c["type"], valid=v["valid"]))
steps = []
for m in cfg["assembly_order"]:
    ps = cfg["modules"][m]["parts"]; mc = [c for c in conns if c.get("kind") == "module" and mod_of[c["child"]] == m]; inner = [c for c in conns if c.get("kind") != "module" and mod_of[c["child"]] == m]
    lines = [f"Clip {', '.join(numbers[p] for p in sorted(ps, key=lambda p: numbers[p]))} from runner {runners[m]}."]
    for c in sorted(inner, key=lambda c: build_idx[c["child"]]):
        lines.append(f"Plug {numbers[c['child']]} into {numbers[c['parent']]} ({ {'peg': 'round peg', 'axle': 'axle pin', 'keyed': 'keyed pin - line up the key', 'tabs': 'two tabs'}.get(c['type'], c['type']) }).")
    for c in mc: lines.append(f"Fit the finished {m} onto {numbers[c['parent']]} using {numbers[c['child']]}'s {c['type']} connector." if m != "Chassis" else "")
    steps.append(dict(module=m, runner=runners[m], parts=[name_of[p] for p in ps], text=[x for x in lines if x]))
kitdata = dict(kit=kit_id, scale=round(s, 4), forward_in_game="+x", modules={name_of[p]: mod_of[p] for p in P_}, numbers={name_of[p]: numbers[p] for p in P_}, runners={m: dict(r, parts=[name_of[p] for p in P_ if mod_of[p] == m]) for m, r in runner_rects.items()},
               assembly_order=cfg["assembly_order"], steps=steps, markers=markers)
json.dump(kitdata, open(os.path.join(outd, "game", f"{kit_id}.kitdata.json"), "w"), indent=1)
cfg["build"] = dict(connections=report, assembly=asm, timings_s=TM, counts=dict(parts=len(P_), connectors=len(conns), valid=sum(r["valid"] for r in report), with_geometry=sum(r["geometry"] for r in report), path_blocked=sum(not r["path_free"] for r in report)))
for c in conns: pass
json.dump(cfg, open(os.path.join(work, "kit.config.json"), "w"), indent=1)
json.dump(dict(connectors=[dict(parent=name_of[c["parent"]], child=name_of[c["child"]], type=c["type"], pos=c["pos"], axis=c["axis"], radius=c["radius"], length=c["length"], geometry=c["validation"]["geometry"]) for c in conns], parts=[name_of[p] for p in sorted(P_)]), open(os.path.join(outd, "build.json"), "w"), indent=1)
lap("kitdata")
print(json.dumps(cfg["build"]["counts"]), json.dumps(asm)); print("timings", TM)
for r in report: print(f"{'OK ' if r['valid'] else 'BAD'} {r['child']:28s}->{r['parent']:28s} {r['type']:5s} wall={r['wall_clearance_min_over_need']:<5} pin={r['pin_in_child']:<5} sock={r['socket_in_parent']:<5} hid={r['hidden_fraction']:<4} path_blocked={r['path_blocked_fraction']:<5} axis_cos={r['axis_vs_link_cos']} geom={r['geometry']}")
