"""Stage 4: textured previews of the proposed kit (read-only on the GLB).
  python kit_preview.py -- model.glb work/NAME out_prefix
Outputs: <out>_cuts_{side,q}.png (original texture + part boundaries + numbers), <out>_exploded_{side,q}.png (numbered, arrows, low-confidence rings),
<out>_connectors.png (male/female close-ups), and writes clearance back into kit.config.json. Prints timings.
"""
import sys, os, json, time, math, colorsys
import numpy as np
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import bpy, bmesh
from mathutils import Vector
from bpy_extras.object_utils import world_to_camera_view
from mathutils.bvhtree import BVHTree
from PIL import Image, ImageDraw
import kitpipe

T0 = time.time(); TM = {}
def lap(k): TM[k] = round(time.time() - T0 - sum(TM.values()), 1)
glb, work, out = sys.argv[sys.argv.index("--") + 1:][:3]
cfg = json.load(open(os.path.join(work, "kit.config.json"))); an = json.load(open(os.path.join(work, "analysis.json")))
bpy.ops.wm.read_factory_settings(use_empty=True); bpy.ops.import_scene.gltf(filepath=glb)
o = [x for x in bpy.data.objects if x.type == "MESH"][0]
lap("load+weld")
diag = float(np.linalg.norm(np.array(an["bbox"][1]) - np.array(an["bbox"][0])))
P_ = cfg["parts"]; island_part = {}
for p, d in P_.items():
    for i in d["islands"]: island_part[i] = int(p)
isl = {d["id"]: d for d in an["islands"]}; info = {int(k): v for k, v in cfg["island_info"].items()}
necks = {int(k): v for k, v in cfg.get("necks", {}).items() if v}
poly_part, _pc, _lab, _il = kitpipe.polygon_parts(o.data, an, cfg)       # same polygon->part map every stage uses (includes executed plane cuts)
bm = bmesh.new(); bm.from_mesh(o.data); bm.faces.ensure_lookup_table()
face_part = {f.index: int(poly_part[f.index]) for f in bm.faces}
bmesh.ops.split_edges(bm, edges=[e for e in bm.edges if len(e.link_faces) == 2 and face_part[e.link_faces[0].index] != face_part[e.link_faces[1].index]])   # parts get their own vertices (UVs untouched) so they can move apart
bm.verts.ensure_lookup_table(); bm.faces.ensure_lookup_table()
face_part = {f.index: int(poly_part[f.index]) for f in bm.faces} if len(bm.faces) == len(poly_part) else face_part
parts = sorted(P_, key=int); pidx = {int(p): n + 1 for n, p in enumerate(sorted(parts, key=lambda p: (P_[p]["module"], P_[p]["name"])))}   # stable numbers
MODS = sorted({d["module"] for d in P_.values()})
# ---- geometry copies: textured (original UVs/material kept) and per-part ID colours
me = bpy.data.meshes.new("w"); bm.to_mesh(me); me.update()
ob = bpy.data.objects.new("w", me); bpy.context.scene.collection.objects.link(ob)
src_mat = o.data.materials[0]; nt = src_mat.node_tree
bs = [n for n in nt.nodes if n.type == "BSDF_PRINCIPLED"][0]; tex = bs.inputs["Base Color"].links[0].from_socket
em = nt.nodes.new("ShaderNodeEmission"); nt.links.new(tex, em.inputs["Color"]); outn = [n for n in nt.nodes if n.type == "OUTPUT_MATERIAL"][0]; nt.links.new(em.outputs[0], outn.inputs["Surface"])
me.materials.clear(); me.materials.append(src_mat)
o.hide_render = True
sc = bpy.context.scene; sc.render.engine = "CYCLES"; sc.cycles.device = "CPU"; sc.view_settings.view_transform = "Standard"
sc.render.resolution_x, sc.render.resolution_y = 1400, 760
w = bpy.data.worlds.new("w"); w.use_nodes = True; w.node_tree.nodes["Background"].inputs[0].default_value = (0.1, 0.11, 0.14, 1); sc.world = w
cam = bpy.data.objects.new("cam", bpy.data.cameras.new("cam")); sc.collection.objects.link(cam); sc.camera = cam
verts_of = {}                                           # part -> vertex indices (welded, so each vert belongs to one island, hence one part except at neck cuts)
vp = {}
for f in bm.faces:
    for v in f.verts: vp.setdefault(v.index, face_part[f.index])
base_co = [v.co.copy() for v in bm.verts]
def set_offsets(offs):
    for v in me.vertices: v.co = base_co[v.index] + Vector(offs.get(vp.get(v.index, 0), (0, 0, 0)))
    me.update()
def idmat(colors):
    ms = []
    for c in colors:
        m = bpy.data.materials.new("i"); m.use_nodes = True; t = m.node_tree; t.nodes.clear(); e = t.nodes.new("ShaderNodeEmission"); e.inputs["Color"].default_value = (*c, 1)
        oo = t.nodes.new("ShaderNodeOutputMaterial"); t.links.new(e.outputs[0], oo.inputs[0]); ms.append(m)
    return ms
def cam_set(name, ortho=None):
    cx = (np.array(an["bbox"][0]) + np.array(an["bbox"][1])) / 2
    if name == "side": cam.location = Vector(cx + np.array([0, -3, 0])); cam.data.type = "ORTHO"; cam.data.ortho_scale = ortho or 1.15
    else: cam.location = Vector(cx + np.array([-1.3, -1.7, 0.75]) * diag * 0.9); cam.data.type = "PERSP"; cam.data.lens = 50
    cam.rotation_euler = (Vector(cx) - cam.location).to_track_quat("-Z", "Y").to_euler()
def render(path, samples):
    sc.cycles.samples = samples; sc.render.filepath = path; bpy.ops.render.render(write_still=True); return Image.open(path).convert("RGB")
def proj(p):
    q = world_to_camera_view(sc, cam, Vector(p)); return (q.x * sc.render.resolution_x, (1 - q.y) * sc.render.resolution_y)
cen = {int(p): np.array([sum(info[i]["c"][k] * info[i]["faces"] for i in d["islands"]) / sum(info[i]["faces"] for i in d["islands"]) for k in range(3)]) for p, d in P_.items()}
# ---- A) cuts overlay
ncol = len(parts); cols = []
for n in range(ncol):
    r, g, b = colorsys.hsv_to_rgb((n * 0.618) % 1, 0.7, 0.9); cols.append((r, g, b))
idm = idmat(cols)
order = {int(p): n for n, p in enumerate(parts)}
def paint_ids(on):
    me.materials.clear()
    if on:
        for m in idm: me.materials.append(m)
        for f in me.polygons: f.material_index = order[face_part[f.index]]
    else:
        me.materials.append(src_mat)
        for f in me.polygons: f.material_index = 0
neck_parts = {int(p) for p, d in P_.items() if any(i >= 1000 for i in d["islands"])}
for view in ("side", "q"):
    set_offsets({}); cam_set(view)
    paint_ids(False); tex_im = render(f"{out}_tmp.png", 8)
    paint_ids(True); id_im = render(f"{out}_tmpid.png", 1)
    a = np.array(id_im).astype(int); tex = np.array(tex_im)
    edge = np.zeros(a.shape[:2], bool)
    edge[:-1] |= (np.abs(a[:-1] - a[1:]).sum(2) > 40); edge[:, :-1] |= (np.abs(a[:, :-1] - a[:, 1:]).sum(2) > 40)
    tex[edge] = (255, 255, 255); im = Image.fromarray(tex); d = ImageDraw.Draw(im)
    for p in parts:
        x, y = proj(cen[int(p)]); d.text((x - 4, y - 5), str(pidx[int(p)]), fill=(0, 0, 0)); d.text((x - 5, y - 6), str(pidx[int(p)]), fill=(255, 255, 0))
    d.text((12, 10), "ORIGINAL TEXTURE + proposed part boundaries (white). Numbers = part index. Cuts inside fused islands: parts " + ",".join(str(pidx[p]) for p in sorted(neck_parts, key=lambda p: pidx[p])), fill=(255, 255, 255))
    im.save(f"{out}_cuts_{view}.png")
paint_ids(False); lap("cuts")
# ---- B) exploded textured
mc = {}
for m in MODS:
    ps = [int(p) for p, d in P_.items() if d["module"] == m]; mc[m] = np.mean([cen[p] for p in ps], axis=0)
chas = mc["Chassis"]; offs = {}
for p, d in P_.items():
    p = int(p); m = d["module"]
    dm = mc[m] - chas; dm = dm / (np.linalg.norm(dm) + 1e-9) * 0.10 * diag if m != "Chassis" else np.zeros(3)
    dp = cen[p] - mc[m]; dp = dp / (np.linalg.norm(dp) + 1e-9) * 0.035 * diag
    offs[p] = dm + dp
set_offsets(offs)
low = [c for c in cfg["connectors"] if c["confidence"] < 0.7]
for view in ("side", "q"):
    cam_set(view, 1.5); im = render(f"{out}_tmp.png", 8); d = ImageDraw.Draw(im)
    for c in cfg["connectors"]:
        if c.get("kind") != "module": continue
        ch = c["child"]; a_ = proj(np.array(c["pos"]) + offs[ch]); b_ = proj(np.array(c["pos"]))
        d.line([a_, b_], fill=(60, 255, 60), width=2); ang = math.atan2(b_[1] - a_[1], b_[0] - a_[0])
        for s in (-0.5, 0.5): d.line([b_, (b_[0] - 14 * math.cos(ang + s), b_[1] - 14 * math.sin(ang + s))], fill=(60, 255, 60), width=2)
    for p in parts:
        x, y = proj(cen[int(p)] + offs[int(p)]); d.text((x - 4, y - 5), str(pidx[int(p)]), fill=(0, 0, 0)); d.text((x - 5, y - 6), str(pidx[int(p)]), fill=(255, 255, 0))
    for c in low:
        x, y = proj(np.array(c["pos"]) + offs[c["child"]]); d.ellipse([x - 9, y - 9, x + 9, y + 9], outline=(255, 50, 50), width=3)
    d.text((12, 10), "EXPLODED (textured). Green arrows = module assembly direction. Red rings = low-confidence connections.", fill=(255, 255, 255))
    im.save(f"{out}_exploded_{view}.png")
lap("exploded")
# ---- C) connector close-ups + clearance
set_offsets({})
bvh = BVHTree.FromBMesh(bm)
for c in cfg["connectors"]:
    pos = np.array(c["pos"]); ax = np.array(c["axis"]); r = c["radius"]; L = c["length"]
    ds = []
    for sgn in (-1, 1):
        for lat in ((0, 0, 0), ):
            q = bvh.find_nearest(Vector(pos + sgn * ax * L * 0.5))
            ds.append(q[3] if q[3] is not None else 0)
    c["clearance"] = round(float(min(ds) / max(r, 1e-6)), 2)
    if c["clearance"] < 0.6 and c["confidence"] > 0.5: c["confidence"] = round(c["confidence"] * 0.7, 2); c["notes"].append("little wall around connector (may break the surface)")
pick = [c for c in cfg["connectors"] if c.get("kind") == "module"] + sorted([c for c in cfg["connectors"] if c.get("kind") != "module"], key=lambda c: c["confidence"])[:6]
TILE = 360; sheet = Image.new("RGB", (TILE * 4, TILE * math.ceil(len(pick) / 4)), (20, 20, 24))
def prim(kind, loc, rot_to, size, color):
    b = bmesh.new()
    if kind == "cyl": bmesh.ops.create_cone(b, cap_ends=True, segments=16, radius1=size[0], radius2=size[0], depth=size[1])
    elif kind == "cone": bmesh.ops.create_cone(b, cap_ends=True, segments=12, radius1=size[0], radius2=0, depth=size[1])
    else: bmesh.ops.create_cube(b, size=1.0); bmesh.ops.scale(b, vec=Vector(size), verts=b.verts)
    m = bpy.data.meshes.new("p"); b.to_mesh(m); obj = bpy.data.objects.new("p", m); sc.collection.objects.link(obj)
    obj.rotation_euler = Vector(rot_to).to_track_quat("Z", "Y").to_euler(); obj.location = Vector(loc)
    mt = idmat([color])[0]; m.materials.append(mt); obj.show_in_front = True; return obj
for n, c in enumerate(pick):
    pa, ch = P_[str(c["parent"])], P_[str(c["child"])]; ax = np.array(c["axis"]); pos = np.array(c["pos"]); r = c["radius"]; L = c["length"]
    gap = 0.07 * diag
    offs2 = {int(k): np.zeros(3) for k in P_}; offs2[c["child"]] = -ax * gap
    set_offsets(offs2)
    side = np.cross(ax, [0, 0, 1]); side = side / np.linalg.norm(side) if np.linalg.norm(side) > 1e-6 else np.array([1, 0, 0])
    cam.data.type = "ORTHO"; cam.data.ortho_scale = 0.3 * diag; cam.location = Vector(pos - ax * gap * 0.5 + side * 3); cam.rotation_euler = (Vector(pos - ax * gap * 0.5) - cam.location).to_track_quat("-Z", "Y").to_euler()
    sc.render.resolution_x = sc.render.resolution_y = TILE
    extra = []
    low_c = c["confidence"] < 0.7
    male = (1, 0.85, 0.1); female = (0.15, 0.9, 1.0)
    ctype = c["type"]
    if ctype in ("peg", "keyed", "axle"):
        extra.append(prim("cyl", pos - ax * gap + ax * L * 0.5, ax, (r, L), male))                     # male pin on the moving part
        extra.append(prim("cyl", pos + ax * L * 0.55, ax, (r * 1.18, L * 1.1), female))                  # female socket (bigger, cyan) in the parent
        if ctype == "keyed": extra.append(prim("box", pos - ax * gap + ax * L * 0.5 + side * r * 1.2, ax, (r * 0.5, r * 0.5, L), male))
    else:   # tabs: two small tabs + two slots
        for sg in (-1, 1):
            extra.append(prim("box", pos - ax * gap + ax * L * 0.4 + side * sg * r * 1.5, ax, (r * 0.5, r * 0.5, L * 0.8), male))
            extra.append(prim("box", pos + ax * L * 0.45 + side * sg * r * 1.5, ax, (r * 0.7, r * 0.7, L * 0.9), female))
    extra.append(prim("cone", pos - ax * gap * 0.5, -ax, (r * 0.9, gap * 0.4), (0.2, 1, 0.2)))        # insertion direction arrow (points toward the parent)
    im = render(f"{out}_tmp.png", 6)
    for e in extra: bpy.data.objects.remove(e)
    d = ImageDraw.Draw(im); pn, cn = P_[str(c["parent"])]["name"], P_[str(c["child"])]["name"]
    d.rectangle([0, 0, TILE - 1, TILE - 1], outline=(255, 60, 60) if low_c else (70, 70, 80), width=3)
    d.text((6, 4), f"{cn} -> {pn}", fill=(255, 255, 255)); d.text((6, 16), f"{ctype}  r={r:.3f}  conf={c['confidence']}  clear={c['clearance']}", fill=(255, 220, 120))
    d.text((6, TILE - 14), "yellow=male  cyan=female  green=insert dir" + ("   LOW CONFIDENCE" if low_c else ""), fill=(255, 255, 255))
    sheet.paste(im, ((n % 4) * TILE, (n // 4) * TILE))
sheet.save(f"{out}_connectors.png")
lap("connectors")
os.remove(f"{out}_tmp.png"); os.remove(f"{out}_tmpid.png")
cfg["timings_s"] = dict(TM, total=round(time.time() - T0, 1))
cfg["part_numbers"] = {str(p): pidx[int(p)] for p in P_}
json.dump(cfg, open(os.path.join(work, "kit.config.json"), "w"), indent=1)
print("timings", cfg["timings_s"])
