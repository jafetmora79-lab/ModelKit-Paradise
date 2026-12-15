"""Stage 5 (prototype): real connector geometry for THREE representative connections, exported as separate GLB parts.
  python kit_proto.py -- model.glb work/NAME outdir
Original polygons are copied untouched (UVs, custom normals, material); connectors are separate hidden objects built only from new geometry
(primitive solids, booleans on those primitives only) with a neutral texel UV. Writes validation into kit.config.json["prototype"]. Original GLB is never modified.
"""
import sys, os, json, time, math
import numpy as np
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import bpy, bmesh
from mathutils import Vector, Matrix
from mathutils.bvhtree import BVHTree
from PIL import Image, ImageDraw
import kitpipe

T0 = time.time(); TM = {}
def lap(k): TM[k] = round(time.time() - T0 - sum(TM.values()), 1)
glb, work, outd = sys.argv[sys.argv.index("--") + 1:][:3]
os.makedirs(outd, exist_ok=True)
cfg = json.load(open(os.path.join(work, "kit.config.json"))); an = json.load(open(os.path.join(work, "analysis.json")))
bpy.ops.wm.read_factory_settings(use_empty=True)
bpy.ops.import_scene.gltf(filepath=glb)
O = [x for x in bpy.data.objects if x.type == "MESH"][0]; me = O.data
assert np.allclose(np.array(O.matrix_world), np.eye(4), atol=1e-6), "imported object has a transform"
diag = float(np.linalg.norm(np.array(an["bbox"][1]) - np.array(an["bbox"][0])))
poly_part, pc, lab, _isl = kitpipe.polygon_parts(me, an, cfg)
P_ = cfg["parts"]; assert (poly_part >= 0).all(), f"{(poly_part < 0).sum()} polygons without part"
lap("map polygons")
# ---------------- pick the three connections by ROLE (module type), not by lion names
conns = cfg["connectors"]; mod_of = {int(p): v["module"] for p, v in P_.items()}
ringR = {d["id"]: d["ring"]["R"] for d in an["islands"] if d.get("ring")}
def best(pred, key=lambda c: c["confidence"]): return max([c for c in conns if pred(c)], key=key, default=None)
sel = [("structural peg (head)", best(lambda c: c.get("kind") == "module" and mod_of[c["child"]] == "Head" and c["type"] in ("peg", "root"))),
       ("mechanical axle (leg)", best(lambda c: c.get("source") == "ring" and "Leg" in mod_of[c["child"]] + mod_of[c["parent"]], key=lambda c: ringR.get(c.get("ring_island"), 0))),     # the most prominent pivot: the big silver joint
       ("keyed mount (weapon)", best(lambda c: c.get("kind") == "module" and mod_of[c["child"]] == "Top Mount"))]
sel = [(n, dict(c)) for n, c in sel if c]
if len(sel) < 3: print("WARNING: only", len(sel), "of 3 roles found")
# ---------------- geometry queries
depsg = bpy.context.evaluated_depsgraph_get()
verts = np.empty(len(me.vertices) * 3); me.vertices.foreach_get("co", verts); verts = verts.reshape(-1, 3)
me.calc_loop_triangles(); tris = np.array([t.vertices[:] for t in me.loop_triangles]); tpoly = np.array([t.polygon_index for t in me.loop_triangles])
def bvh_of(mask): return BVHTree.FromPolygons([tuple(v) for v in verts], [tuple(t) for t in tris[mask]], epsilon=0.0)
ALL = bvh_of(np.ones(len(tris), bool))
def clear(p): r = ALL.find_nearest(Vector(p)); return r[3] if r[3] is not None else 0.0
DIRS = [Vector(d) for d in ((1, 0, 0), (-1, 0, 0), (0, 1, 0), (0, -1, 0), (0, 0, 1), (0, 0, -1))]
def enclosed(p, maxd=None):
    maxd = maxd or diag; n = 0
    for d in DIRS:
        h = ALL.ray_cast(Vector(p) + d * 1e-5, d, maxd)
        n += h[0] is not None
    return n
def frame_of(ax):
    side = np.cross(ax, [0, 0, 1]); side = side / np.linalg.norm(side) if np.linalg.norm(side) > 1e-6 else np.array([1, 0, 0]); return side, np.cross(ax, side)
def evaluate(p, ax, r, t):
    """Full-connector check at candidate position p with radius r: wall clearance along the pin/socket and hidden-ness of the rim."""
    L = 2.6 * r; need = (1.7 if t == "axle" else 1.5) * r
    wall = min(clear(p + ax * s) for s in (-0.5 * L, 0.0, 0.65 * L)) / need
    side, up = frame_of(ax)
    rim = [p + ax * s + (side * np.cos(a) + up * np.sin(a)) * 1.7 * r for s in (-0.5 * L, 0.65 * L) for a in np.linspace(0, 2 * np.pi, 6, endpoint=False)]
    hid = float(np.mean([enclosed(q) >= 5 for q in rim]))
    return wall, hid
def refine(c):
    """Slide the connector off the exterior contact skin into a real void: the largest radius whose WHOLE connector keeps wall clearance and stays hidden."""
    pos = np.array(c["pos"]); ax = np.array(c["axis"]); R0 = 0.05 * diag; g = np.linspace(-R0, R0, 9); best_ = None
    for dx in g:
        for dy in g:
            for dz in g:
                p = pos + np.array([dx, dy, dz]); d = clear(p)
                if d < 0.002 * diag or enclosed(p) < 5: continue
                r = min(c["radius"], 0.4 * d); wall, hid = evaluate(p, ax, r, c["type"])
                ok = wall >= 0.9 and hid >= 1.0
                sc = (ok, r - 0.002 * np.linalg.norm(p - pos) / diag, wall + hid)
                if best_ is None or sc > best_[0]: best_ = (sc, p, r)
    if best_ is None: return pos, c["radius"], False
    return best_[1], best_[2], best_[0][0]
# ---------------- connector solids
GREY = None
def grey_uv():
    img = [i for i in bpy.data.images if i.size[0] > 0][0]; w, h = img.size; px = np.array(img.pixels[:]).reshape(h, w, 4)[:, :, :3]
    mx, mn = px.max(2), px.min(2); sat = (mx - mn) / (mx + 1e-6); m = (sat < 0.15) & (mx > 0.12) & (mx < 0.4)
    ys, xs = np.nonzero(m); med = np.median(px[ys, xs], axis=0); k = np.argmin(np.abs(px[ys, xs] - med).sum(1)); y, x = ys[k], xs[k]
    return ((x + 0.5) / w, (y + 0.5) / h)
GREY = grey_uv()
def solid(kind, center, axis, radius, length, size=None):
    b = bmesh.new()
    if kind == "cyl": bmesh.ops.create_cone(b, cap_ends=True, cap_tris=False, segments=32, radius1=radius, radius2=radius, depth=length)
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
    m.materials.append(O.data.materials[0])
    for p in m.polygons: p.use_smooth = False
    return ob
def build(c, pname_child, pname_parent):
    pos = np.array(c["pos"]); ax = np.array(c["axis"]); r = c["radius"]; L = c["length"]; side = np.cross(ax, [0, 0, 1]); side = side / np.linalg.norm(side) if np.linalg.norm(side) > 1e-6 else np.array([1, 0, 0])
    t = c["type"]; mk, fm = [], []
    if t == "axle":
        male = [solid("cyl", pos, ax, r, L)]
        outer = [solid("cyl", pos, ax, r * 1.7, 0.55 * L)]; inner = [solid("cyl", pos, ax, r * 1.1, 0.6 * L)]
    else:
        male = [solid("cyl", pos - ax * 0.05 * L, ax, r, L * 0.9), solid("cyl", pos - ax * 0.5 * L, ax, r * 1.7, 0.2 * r)]       # pin + mounting boss on the moving part
        outer = [solid("cyl", pos + ax * 0.32 * L, ax, r * 1.5, 0.7 * L)]; inner = [solid("cyl", pos + ax * 0.31 * L, ax, r * 1.1, 0.64 * L)]
        if t == "keyed":
            male.append(solid("box", pos - ax * 0.05 * L + side * r * 1.0, ax, 0, 0, size=(r * 0.7, r * 0.5, L * 0.9)))                   # key
            outer.append(solid("box", pos + ax * 0.32 * L + side * r * 1.2, ax, 0, 0, size=(r * 1.4, r * 1.1, 0.7 * L)))
            inner.append(solid("box", pos + ax * 0.31 * L + side * r * 1.0, ax, 0, 0, size=(r * 0.9, r * 0.7, 0.64 * L)))                  # keyway
    m_ob = union(male); f_out = union(outer); f_in = union(inner); boolean(f_out, f_in, "DIFFERENCE")
    return finish(m_ob, f"{pname_child}__male_{t}"), finish(f_out, f"{pname_parent}__female_{t}")
def orient_axle(c):
    lat = 0 if (an["bbox"][1][0] - an["bbox"][0][0]) < (an["bbox"][1][1] - an["bbox"][0][1]) else 1
    mid = (an["bbox"][1][lat] + an["bbox"][0][lat]) / 2; a_ = np.array(c["axis"])
    if abs(a_[lat]) > 0.7 and a_[lat] * (c["pos"][lat] - mid) > 0: c["axis"] = [float(-x) for x in a_]
def path_blocked(c, D):
    ax = np.array(c["axis"]); cm = poly_part == c["child"]; vm = np.zeros(len(verts), bool)
    for pid in np.where(cm)[0]: vm[list(me.polygons[int(pid)].vertices)] = True
    oth = bvh_of(~cm[tpoly]); cv = verts[vm]; cv = cv[:: max(1, len(cv) // 300)]
    return sum(oth.ray_cast(Vector(p) - Vector(ax) * 1e-5, Vector(-ax), D)[0] is not None for p in cv) / max(len(cv), 1)
# axle: several ring pivots qualify; take the most prominent one whose child part can actually slide out (collision-free path)
cands = sorted([dict(c) for c in conns if c.get("source") == "ring" and "Leg" in mod_of[c["child"]] + mod_of[c["parent"]]], key=lambda c: -ringR.get(c.get("ring_island"), 0))
scored = []
for c in cands: orient_axle(c); scored.append((path_blocked(c, 0.05 * diag + 0.02 * diag), -ringR.get(c.get("ring_island"), 0), c))
scored.sort(key=lambda t: (round(t[0], 2), t[1])); print("axle candidates (blocked, -R):", [(round(a, 2), round(b, 4)) for a, b, _ in scored[:6]])
if scored: sel[1] = (sel[1][0] if sel[1] else "mechanical axle (leg)", scored[0][2])
lap("setup")
# ---------------- per-connection refine, validate, build
report = []; extra = {}                   # part id -> [connector objects]
for n, (role, c) in enumerate(sel):
    if c["type"] == "axle":       # a lateral pivot is inserted from OUTSIDE the body: insertion direction (child -> parent) must point toward the centre plane
        lat = 0 if (an["bbox"][1][0] - an["bbox"][0][0]) < (an["bbox"][1][1] - an["bbox"][0][1]) else 1
        mid = (an["bbox"][1][lat] + an["bbox"][0][lat]) / 2; a_ = np.array(c["axis"])
        if abs(a_[lat]) > 0.7 and a_[lat] * (c["pos"][lat] - mid) > 0: c["axis"] = [float(-x) for x in a_]
    c0 = dict(c); pos2, r2, found = refine(c)
    c["pos"] = [float(x) for x in pos2]; c["radius"] = float(r2); c["length"] = float(2.6 * r2)
    pos = np.array(c["pos"]); ax = np.array(c["axis"]); r = c["radius"]; L = c["length"]
    v = dict(role=role, parent=P_[str(c["parent"])]["name"], child=P_[str(c["child"])]["name"], type=c["type"], moved_from_contact=round(float(np.linalg.norm(pos - np.array(c0["pos"]))) / diag, 3))
    # 1. internal volume: wall distance along the whole connector must exceed its outer radius (socket outer = 1.5 r; axle bush 1.7 r)
    ts = np.linspace(-0.5 * L, 0.65 * L, 7); dist = [clear(pos + ax * t) for t in ts]; need = (1.7 if c["type"] == "axle" else 1.5) * r
    v["wall_clearance_min_over_need"] = round(float(min(dist) / need), 2); v["internal_volume_ok"] = bool(min(dist) >= 0.9 * need)
    # 2. hidden after assembly: rim points of male+female must be enclosed by the model from (nearly) every direction
    side = np.cross(ax, [0, 0, 1]); side = side / np.linalg.norm(side) if np.linalg.norm(side) > 1e-6 else np.array([1, 0, 0]); up = np.cross(ax, side)
    pts = [pos + ax * t + (side * np.cos(a) + up * np.sin(a)) * rr for t in (-0.5 * L, 0.65 * L) for a in np.linspace(0, 2 * np.pi, 6, endpoint=False) for rr in (1.7 * r,)]
    enc = [enclosed(p) for p in pts]; v["hidden_fraction"] = round(float(np.mean([e >= 5 for e in enc])), 2); v["exterior_safe"] = bool(min(enc) >= 5)
    # 3. insertion path: slide the child part straight out along -axis; rays from its vertices must not hit any OTHER part
    cm = poly_part == c["child"]; vmask = np.zeros(len(verts), bool)
    for pid in np.where(cm)[0]:
        vmask[list(me.polygons[int(pid)].vertices)] = True
    others = bvh_of(~cm[tpoly]); cv = verts[vmask]; cv = cv[:: max(1, len(cv) // 500)]; D = 0.9 * L + 0.05 * diag; blockers = {}
    for p in cv:
        h = others.ray_cast(Vector(p) - Vector(ax) * 1e-5, Vector(-ax), D)
        if h[0] is not None:
            pp = int(poly_part[tpoly[h[2]]] if False else poly_part[me.loop_triangles[h[2]].polygon_index]); blockers[P_[str(pp)]["name"]] = blockers.get(P_[str(pp)]["name"], 0) + 1
    v["path_blocked_fraction"] = round(sum(blockers.values()) / max(len(cv), 1), 2); v["path_blockers"] = dict(sorted(blockers.items(), key=lambda kv: -kv[1])[:3]); v["path_free"] = v["path_blocked_fraction"] <= 0.05
    v["valid"] = bool(v["internal_volume_ok"] and v["exterior_safe"] and v["path_free"])
    report.append(v); c["role"] = role
    male, female = build(c, v["child"], v["parent"]); extra.setdefault(c["child"], []).append(male); extra.setdefault(c["parent"], []).append(female); sel[n] = (role, c)
lap("validate+build")
# ---------------- export: involved parts + remainder, each its own GLB (original polygons copied untouched)
involved = sorted(set(extra)); texture = [i for i in bpy.data.images if i.size[0] > 0][0]
def part_object(name, keep_mask):
    ob = O.copy(); ob.data = O.data.copy(); ob.name = name; bpy.context.scene.collection.objects.link(ob)
    bpy.ops.object.select_all(action="DESELECT"); bpy.context.view_layer.objects.active = ob; ob.select_set(True)
    bpy.ops.object.mode_set(mode="EDIT"); b_ = bmesh.from_edit_mesh(ob.data); b_.faces.ensure_lookup_table()
    bmesh.ops.delete(b_, geom=[f for f in b_.faces if not keep_mask[f.index]], context="FACES")
    bmesh.update_edit_mesh(ob.data); bpy.ops.object.mode_set(mode="OBJECT"); return ob
files = []; objs = {}
def export(name, objects):
    for o_ in bpy.data.objects: o_.select_set(False)
    for o_ in objects: o_.select_set(True)
    path = os.path.join(outd, name + ".glb"); bpy.ops.export_scene.gltf(filepath=path, use_selection=True, export_format="GLB", export_image_format="NONE", export_apply=False, export_yup=True); files.append(path)
for pid in involved:
    ob = part_object(P_[str(pid)]["name"], poly_part == pid); objs[pid] = ob; export(ob.name, [ob] + extra[pid])
rest = part_object("Remainder", ~np.isin(poly_part, involved)); export("Remainder", [rest]); lap("export")
cfg["prototype"] = dict(connections=report, files=[os.path.basename(f) for f in files], connectors=[dict(role=r, **{k: c[k] for k in ("parent", "child", "type", "pos", "axis", "radius", "length")}) for r, c in sel], timings_s=TM)
json.dump(cfg, open(os.path.join(work, "kit.config.json"), "w"), indent=1)
json.dump(dict(sel=[dict(role=r, parent=c["parent"], child=c["child"], pos=c["pos"], axis=c["axis"], radius=c["radius"], length=c["length"], type=c["type"]) for r, c in sel], files=[os.path.basename(f) for f in files]), open(os.path.join(outd, "proto.json"), "w"), indent=1)
print(json.dumps(report, indent=1)); print("timings", TM)
