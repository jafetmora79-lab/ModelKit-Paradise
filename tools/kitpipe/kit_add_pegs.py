"""Add wolf-style keyed tube pegs + sockets to an INSTALLED kit (no pipeline rebuild), and close small tears in thin Meshy shells.
  blender -b -P tools/kitpipe/bpy_run.py -- kit_add_pegs.py <kit> <repo> <outdir> [--no-repair]
Reads  <repo>/assets/kits/<kit>/<kit>_{blockout,parts_flat}.glb, <repo>/assets/kits/<kit>/<kit>_albedo.png, <repo>/scripts/<kit>_kitdata.gd, <repo>/configs/<kit>/kit.config.json (snap_only)
Writes <outdir>/<kit>_{blockout,parts_flat}.glb and <outdir>/<kit>_kitdata.gd  (nothing in the repo is touched; copy them over after review).
 1. repair (owner approved 2026-12-19): boundary loops of a part that are small and nearly flat are closed with a cap using the neutral grey texel. Big open sheets are left alone.
 2. pegs: every marker without geometry gets a keyed tube peg on the child and a socket cup in the parent, but only where the peg tip and the whole cup lie inside the parent,
    the base grows out of solid material of the child and no open (torn) edge is near the base. Otherwise the joint stays flush.
The original polygons, UVs and normals of the parts are not changed; only new polygons are added."""
import sys, os, json, re, math
import numpy as np
import bpy, bmesh
from mathutils import Vector, Matrix
from mathutils.bvhtree import BVHTree

a_ = sys.argv[sys.argv.index("--") + 1:]; KIT, REPO, OUT = a_[:3]; REPAIR = "--no-repair" not in a_
os.makedirs(OUT, exist_ok=True)
ASSET = os.path.join(REPO, "assets", "kits", KIT)
kd_text = open(os.path.join(REPO, "scripts", f"{KIT}_kitdata.gd"), encoding="utf-8").read()
kd = json.loads(re.search(r'"""(.*)"""', kd_text, re.S).group(1))
cfgp = os.path.join(REPO, "configs", KIT, "kit.config.json"); snap_only = json.load(open(cfgp, encoding="utf-8")).get("snap_only", []) if os.path.exists(cfgp) else []
PEG_R = (0.09, 0.16); RH = 1.12; DEBUG = os.environ.get("KB_DEBUG") == "1"; OPEN_MAX = int(os.environ.get("KB_OPEN_MAX", "8"))   # PEG_R in game units; multipliers down to 0.4 are tried on thin parts

bpy.ops.wm.read_factory_settings(use_empty=True)
bpy.ops.import_scene.gltf(filepath=os.path.join(ASSET, f"{KIT}_blockout.glb"))
part = {o.name: o for o in bpy.data.objects if o.type == "MESH"}
for n, o in part.items(): o.name = "B|" + n
bpy.ops.import_scene.gltf(filepath=os.path.join(ASSET, f"{KIT}_parts_flat.glb"))
flat = {o.name: o for o in bpy.data.objects if o.type == "MESH" and not o.name.startswith("B|")}
assert set(part) == set(flat), (set(part) ^ set(flat))

# neutral grey texel of the real albedo (same rule as kit_build.grey_uv)
img = bpy.data.images.load(os.path.join(ASSET, f"{KIT}_albedo.png")); w, h = img.size; px = np.array(img.pixels[:]).reshape(h, w, 4)[:, :, :3]
mx, mn = px.max(2), px.min(2); sat = (mx - mn) / (mx + 1e-6); m_ = (sat < 0.15) & (mx > 0.12) & (mx < 0.4); ys, xs = np.nonzero(m_)
med = np.median(px[ys, xs], axis=0); k_ = np.argmin(np.abs(px[ys, xs] - med).sum(1)); GREY = ((xs[k_] + 0.5) / w, (ys[k_] + 0.5) / h); del px

def corner_normals(me): return [tuple(n.vector) for n in me.corner_normals]
def set_normals(ob, nrm):
    ob.data.normals_split_custom_set([Vector(n) for n in nrm]); ob.data.update()

# ------------------------------------------------------------------ 1. repair small, nearly flat tears
def vkey(co): return (round(co[0] * 1e5), round(co[1] * 1e5), round(co[2] * 1e5))
def boundary(bm):
    """Directed boundary edges (key_a, key_b, co_a, co_b) of the surface. Edges are matched by POSITION, so seams where the importer duplicated vertices (UV seams) are not holes."""
    cnt = {}; dirs = []
    for f in bm.faces:
        for l in f.loops:
            ka, kb = vkey(l.vert.co), vkey(l.link_loop_next.vert.co); k = (ka, kb) if ka < kb else (kb, ka); cnt[k] = cnt.get(k, 0) + 1; dirs.append((k, ka, kb, l.vert.co.copy(), l.link_loop_next.vert.co.copy()))
    return [(ka, kb, ca, cb) for k, ka, kb, ca, cb in dirs if cnt[k] == 1]
def loops_of(bnd):
    nxt = {}; co = {}; bad = set()
    for ka, kb, ca, cb in bnd:
        if ka in nxt: bad.add(ka)
        nxt[ka] = kb; co[ka] = ca; co[kb] = cb
    seen = set(); out = []
    for k0 in list(nxt):
        if k0 in seen: continue
        loop = []; k = k0; ok = True
        while True:
            if k in seen and k != k0: ok = False; break
            seen.add(k); loop.append(k)
            if k in bad or k not in nxt: ok = False; break
            k = nxt[k]
            if k == k0: break
            if len(loop) > 2000: ok = False; break
        out.append((loop if ok else None, [co[x] for x in (loop or [])]))
    return out
def repair(ob):
    me = ob.data; nrm0 = corner_normals(me); L0 = len(me.loops)
    bm = bmesh.new(); bm.from_mesh(me); diag = max(np.linalg.norm(np.array(ob.dimensions[:])), 1e-6)
    filled = skipped = 0
    for loop, cos in loops_of(boundary(bm)):
        if loop is None: skipped += 1; continue
        P = np.array([c[:] for c in cos]); c = P.mean(0)
        if len(P) < 3: skipped += 1; continue
        ev, evec = np.linalg.eigh(np.cov((P - c).T)); dia = 2 * np.linalg.norm(P - c, axis=1).max(); thick = 2 * np.abs((P - c) @ evec[:, 0]).max()
        if len(P) > 90 or dia > 0.3 * diag or thick > 0.3 * dia: skipped += 1; continue
        vs = [bm.verts.new(cc) for cc in reversed(cos)]                                              # cap winding is the reverse of the adjacent faces' winding
        try: f = bm.faces.new(vs)
        except ValueError: skipped += 1; continue
        bmesh.ops.triangulate(bm, faces=[f]); filled += 1
    bm.to_mesh(me); bm.free(); me.update()
    uv = me.uv_layers.active; nn = nrm0[:]
    for poly in me.polygons:
        if poly.loop_start >= L0:
            for li in poly.loop_indices: uv.data[li].uv = GREY
            nn += [tuple(poly.normal)] * poly.loop_total
    assert len(nn) == len(me.loops), (len(nn), len(me.loops))
    set_normals(ob, nn); return filled, skipped

rep = {}
if REPAIR:
    for n, ob in part.items():
        f, s = repair(ob); rep[n] = (f, s)
    print("REPAIR filled", sum(v[0] for v in rep.values()), "loops; left open", sum(v[1] for v in rep.values()))

# ------------------------------------------------------------------ 2. pegs
def bvh_of(ob):
    me = ob.data; me.calc_loop_triangles(); co = [v.co[:] for v in me.vertices]
    return BVHTree.FromPolygons(co, [tuple(t.vertices) for t in me.loop_triangles], epsilon=0.0)
DIRS = [Vector(v) for v in ((1, 0, 0), (-1, 0, 0), (0, 1, 0), (0, -1, 0), (0, 0, 1), (0, 0, -1))]
DIAG = float(np.linalg.norm(np.array(bpy.context.scene.objects[0].dimensions[:]))) * 20 + 100
def enclosed(p, bvh): return sum(bvh.ray_cast(Vector(p) + d * 1e-5, d, DIAG)[0] is not None for d in DIRS)
OPEN = {}
def open_near(n, pt, rad):
    """number of boundary edge midpoints (position-matched, so UV seams do not count) of part n within rad of pt"""
    if n not in OPEN:
        bm = bmesh.new(); bm.from_mesh(part[n].data); OPEN[n] = np.array([((ca + cb) / 2)[:] for ka, kb, ca, cb in boundary(bm)]).reshape(-1, 3); bm.free()
    a = OPEN[n]; return int((np.linalg.norm(a - np.asarray(pt), axis=1) < rad).sum()) if len(a) else 0
def frame_of(ax):
    side = np.cross(ax, [0, 0, 1]); side = side / np.linalg.norm(side) if np.linalg.norm(side) > 1e-6 else np.array([1, 0, 0]); return side, np.cross(ax, side)
def solid(center, axis, radius, length):
    b = bmesh.new(); bmesh.ops.create_cone(b, cap_ends=True, cap_tris=False, segments=24, radius1=radius, radius2=radius, depth=length)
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
    bpy.context.view_layer.update(); mw = ob.matrix_world.copy(); m = ob.data; m.transform(mw); ob.matrix_world = Matrix.Identity(4); ob.rotation_mode = "XYZ"; ob.location = (0, 0, 0); ob.rotation_euler = (0, 0, 0); ob.name = name; m.name = name
    uv = m.uv_layers.new(name="UVMap")
    for l in m.loops: uv.data[l.index].uv = GREY
    for p in m.polygons: p.use_smooth = False
    return ob
def build(pos, ax, r, ta, tb, dp):
    side, up = frame_of(ax); at = lambda t_, lat=0.0: pos + ax * t_ + side * lat
    cyl = lambda t0, t1, rad, lat=0.0: solid(at((t0 + t1) / 2, lat), ax, rad, t1 - t0)
    male = union([cyl(ta - 0.5 * r, ta + 0.1 * r, RH * r), cyl(ta - 0.4 * r, tb + dp, r), cyl(ta - 0.4 * r, tb + dp, 0.45 * r, 1.0 * r)])
    outer = union([cyl(tb - 0.2 * r, tb + dp + 0.35 * r, 1.5 * r), cyl(tb - 0.2 * r, tb + dp + 0.35 * r, 1.0 * r, 1.15 * r)])
    bore = union([cyl(tb - 0.4 * r, tb + dp + 0.05 * r, 1.12 * r), cyl(tb - 0.4 * r, tb + dp + 0.05 * r, 0.6 * r, 1.0 * r)])
    boolean(outer, bore, "DIFFERENCE"); return finish(male, "male"), finish(outer, "female")

BV = {n: bvh_of(o) for n, o in part.items()}
extra = {n: [] for n in part}; done = 0; kept_flush = []
for mk in kd["markers"]:
    if mk["geometry"] or mk["a"] in snap_only: continue
    ch, pa = mk["a"], mk["b"]
    if ch not in part or pa not in part: continue
    pos = np.array(mk["p"]); ax = np.array(mk["d"]); ax = ax / np.linalg.norm(ax); r0 = float(mk["r"]); side_, up_ = frame_of(ax); sol = None
    for rm_ in (1.0, 0.8, 0.65, 0.5, 0.4):
        rr = float(min(max(r0 * 1.6, PEG_R[0]), PEG_R[1])) * rm_
        for dm_ in (2.4, 1.8, 1.3, 1.05):
            tip = pos + ax * (dm_ * rr); ring = lambda t_, k_: [t_ + (side_ * math.cos(a) + up_ * math.sin(a)) * k_ * rr for a in np.linspace(0, 2 * math.pi, 8, endpoint=False)]
            base = [pos - ax * 0.5 * rr + (side_ * math.cos(a) + up_ * math.sin(a)) * f_ * rr for f_ in (0.0, 0.8) for a in np.linspace(0, 2 * math.pi, 8, endpoint=False)]
            g1 = float(np.mean([enclosed(x, BV[ch]) >= 3 for x in base])); g2 = open_near(ch, pos, 1.8 * rr); g3 = enclosed(tip, BV[pa]); g4 = float(np.mean([enclosed(x, BV[pa]) >= 3 for x in ring(tip, 1.6)]))
            if DEBUG and rm_ == 1.0 and dm_ == 2.4: print("GATE", ch, "->", pa, "r", round(rr, 3), "base_solid", round(g1, 2), "open_near", g2, "tip_enc", g3, "ring_in_parent", round(g4, 2))
            if g1 < 0.75 or g2 >= OPEN_MAX: continue
            if not (g3 >= 4 and g4 >= 0.75): continue
            cup = [pos + ax * (f_ * dm_ * rr) + (side_ * math.cos(a) + up_ * math.sin(a)) * 1.7 * rr for f_ in (0.0, 0.5, 1.0, 1.2) for a in np.linspace(0, 2 * math.pi, 8, endpoint=False)]
            if np.mean([enclosed(x, BV[pa]) >= 3 for x in cup]) < 0.9: continue
            sol = (rr, dm_); break
        if sol: break
    if not sol: kept_flush.append(ch); continue
    rr, dm_ = sol; male, female = build(pos, ax, rr, -0.25 * rr, 0.0, dm_ * rr)
    extra[ch].append(male); extra[pa].append(female)
    mk.update(type="keyed", geometry=True, valid=False, r=round(rr, 3), p=[round(float(x), 4) for x in pos], tip=[round(float(x), 4) for x in pos + ax * dm_ * rr], base=[round(float(x), 4) for x in pos - ax * 0.25 * rr]); done += 1
print("PEGS added", done, "kept flush", len(kept_flush), kept_flush)

def join_part(n):
    ob = part[n]
    if not extra[n]: return
    nrm = corner_normals(ob.data); mat = ob.data.materials[0] if len(ob.data.materials) else None
    for e in extra[n]:
        if mat is not None: e.data.materials.clear(); e.data.materials.append(mat)
        for poly in e.data.polygons: nrm += [tuple(poly.normal)] * poly.loop_total
    bpy.ops.object.select_all(action="DESELECT")
    for e in [ob] + extra[n]: e.select_set(True)
    bpy.context.view_layer.objects.active = ob; bpy.ops.object.join(); set_normals(ob, nrm)
for n in part: join_part(n)

# flat layout: same mesh, own node transform
for n, fo in flat.items():
    fo.data = part[n].data.copy(); fo.data.name = n
def export(path, objs):
    for o in bpy.data.objects: o.select_set(False)
    for o in objs: o.select_set(True)
    bpy.ops.export_scene.gltf(filepath=path, use_selection=True, export_format="GLB", export_image_format="NONE", export_apply=False, export_yup=True, export_vertex_color="NONE")
export(os.path.join(OUT, f"{KIT}_parts_flat.glb"), list(flat.values()))                       # part objects are still named "B|<name>", flat ones "<name>"
for n, o in flat.items(): o.name = n + "_f"
for n, o in part.items(): o.name = n
export(os.path.join(OUT, f"{KIT}_blockout.glb"), list(part.values()))

# kit data: markers + manual lines
num = kd["numbers"]
for st in kd["steps"]:
    for i, t in enumerate(st["text"]):
        mm = re.match(r"Seat (\w+) flush on (\w+) \(surface fit, no pin\)\.", t)
        if mm:
            na, nb = mm.group(1), mm.group(2); inv = {v: k for k, v in num.items()}
            if any(m["a"] == inv.get(na) and m["b"] == inv.get(nb) and m["geometry"] for m in kd["markers"]): st["text"][i] = f"Plug {na} into {nb} (keyed pin - line up the key)."
text = json.dumps(kd, separators=(",", ":")); assert '"""' not in text
cls = "".join(w.capitalize() for w in KIT.split("_")) + "KitData"
open(os.path.join(OUT, f"{KIT}_kitdata.gd"), "w", encoding="utf-8").write(f'class_name {cls}\nextends RefCounted\n## Generated by tools/kitpipe/kit_export_game.py - do not edit by hand.\n\nconst JSON_TEXT := """{text}"""\n')
print("DONE", KIT, "geometry joints", sum(1 for m in kd["markers"] if m["geometry"]), "of", len(kd["markers"]))
