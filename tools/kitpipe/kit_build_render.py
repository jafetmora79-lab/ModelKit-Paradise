"""Verify + render the built kit.  python kit_build_render.py -- model.glb work/NAME builddir out_prefix
Checks: reassembled parts == original polygons (positions, UVs), connectors invisible in the assembled render (pixel diff vs original), separated view and
male/female close-ups. Prints numbers; images written to out_prefix_*.png."""
import sys, os, json, time, math
import numpy as np
import bpy, bmesh
from mathutils import Vector
from scipy.spatial import cKDTree
from PIL import Image, ImageDraw
glb, work, pdir, out = sys.argv[sys.argv.index("--") + 1:][:4]
T0 = time.time()
cfg = json.load(open(os.path.join(work, "kit.config.json"))); an = json.load(open(os.path.join(work, "analysis.json"))); proto = json.load(open(os.path.join(pdir, "build.json")))
P_ = cfg["parts"]; diag = float(np.linalg.norm(np.array(an["bbox"][1]) - np.array(an["bbox"][0])))
bpy.ops.wm.read_factory_settings(use_empty=True)
bpy.ops.import_scene.gltf(filepath=glb)
O = [x for x in bpy.data.objects if x.type == "MESH"][0]; tex = [i for i in bpy.data.images if i.size[0] > 0][0]
def poly_data(ob):
    m = ob.data; n = len(m.polygons); co = np.empty(len(m.vertices) * 3); m.vertices.foreach_get("co", co); co = co.reshape(-1, 3)
    lo = np.empty(len(m.loops), int); m.loops.foreach_get("vertex_index", lo); st = np.empty(n, int); tt = np.empty(n, int); m.polygons.foreach_get("loop_start", st); m.polygons.foreach_get("loop_total", tt)
    uv = np.empty(len(m.loops) * 2); m.uv_layers[0].data.foreach_get("uv", uv); uv = uv.reshape(-1, 2)
    return np.array([co[lo[s:s + t]].mean(0) for s, t in zip(st, tt)]), np.array([uv[s:s + t].mean(0) for s, t in zip(st, tt)]), tt
oc, ouv, _ = poly_data(O)
before = set(bpy.data.objects); body = []
for nm in proto["parts"]:
    bpy.ops.import_scene.gltf(filepath=os.path.join(pdir, "parts", nm + ".glb"))
body = [o for o in bpy.data.objects if o not in before and o.type == "MESH"]
for o in body: o.name = o.name.split(".")[0]
before = set(bpy.data.objects)
if os.path.exists(os.path.join(pdir, "connectors.glb")): bpy.ops.import_scene.gltf(filepath=os.path.join(pdir, "connectors.glb"))
conn = [o for o in bpy.data.objects if o not in before and o.type == "MESH"]
# ---- 1. reassembly == original: every ORIGINAL polygon is present exactly once in some part, same position, same UV (connector polygons are extra)
cc, cuv, owner = [], [], []
for o in body:
    c, u, _ = poly_data(o); cc.append(c); cuv.append(u); owner += [o.name] * len(c)
cc = np.vstack(cc); cuv = np.vstack(cuv)
d, ix = cKDTree(cc).query(oc); uvd = np.abs(cuv[ix] - ouv).max()
res = dict(original_polygons=len(oc), polygons_in_parts_incl_caps_and_connectors=len(cc), max_position_error=float(d.max()), max_uv_error=float(uvd), uv_mismatch_polygons=int((np.abs(cuv[ix] - ouv).max(1) > 1e-4).sum()), unmatched=int((d > 1e-5).sum()))
bad_ = np.where((np.abs(cuv[ix] - ouv).max(1) > 1e-4) | (d > 1e-5))[0]
res["changed_polygons_by_part"] = {k_: int(v_) for k_, v_ in sorted(__import__("collections").Counter(owner[ix[i]] for i in bad_).items(), key=lambda kv: -kv[1])}
print("REASSEMBLY", res)
# ---- render helpers
mat = bpy.data.materials.new("tex"); mat.use_nodes = True; nt = mat.node_tree; nt.nodes.clear(); tn = nt.nodes.new("ShaderNodeTexImage"); tn.image = tex; em = nt.nodes.new("ShaderNodeEmission"); oo = nt.nodes.new("ShaderNodeOutputMaterial")
nt.links.new(tn.outputs[0], em.inputs[0]); nt.links.new(em.outputs[0], oo.inputs[0])
O.data.materials.clear(); O.data.materials.append(mat)
for o in body + conn: o.data.materials.clear(); o.data.materials.append(mat)
def flat(color):
    m = bpy.data.materials.new("c"); m.use_nodes = True; t = m.node_tree; t.nodes.clear(); e = t.nodes.new("ShaderNodeEmission"); e.inputs[0].default_value = (*color, 1); k = t.nodes.new("ShaderNodeOutputMaterial"); t.links.new(e.outputs[0], k.inputs[0]); return m
sc = bpy.context.scene; sc.render.engine = "CYCLES"; sc.cycles.device = "CPU"; sc.cycles.samples = 8; sc.view_settings.view_transform = "Standard"
w = bpy.data.worlds.new("w"); w.use_nodes = True; w.node_tree.nodes["Background"].inputs[0].default_value = (0.1, 0.11, 0.14, 1); sc.world = w
cam = bpy.data.objects.new("cam", bpy.data.cameras.new("cam")); sc.collection.objects.link(cam); sc.camera = cam
bb0, bb1 = np.array(an["bbox"][0]), np.array(an["bbox"][1]); cx = (bb0 + bb1) / 2
def view(name):
    if name == "side": cam.location = Vector(cx + np.array([0, -3, 0])); cam.data.type = "ORTHO"; cam.data.ortho_scale = 1.15
    else: cam.location = Vector(cx + np.array([-1.3, -1.7, 0.75]) * diag * 0.9); cam.data.type = "PERSP"; cam.data.lens = 50
    cam.rotation_euler = (Vector(cx) - cam.location).to_track_quat("-Z", "Y").to_euler()
def show(orig, assembled, connectors):
    O.hide_render = not orig
    for o in body: o.hide_render = not assembled
    for o in conn: o.hide_render = not (assembled and connectors)
def shot(path, w_=1400, h_=760, s=8):
    sc.render.resolution_x, sc.render.resolution_y = w_, h_; sc.cycles.samples = s; sc.render.filepath = path; bpy.ops.render.render(write_still=True); return np.array(Image.open(path).convert("RGB")).astype(float)
# ---- 2. assembled vs original (connectors present in the scene: they must be hidden)
diffs = {}
for v in ("side", "q"):
    view(v); show(True, False, False); A = shot(f"{out}_orig_{v}.png"); show(False, True, True); B = shot(f"{out}_assembled_{v}.png")
    D = np.abs(A - B).sum(2); diffs[v] = dict(mean_abs_diff_0_255=round(float(np.abs(A - B).mean()), 4), pixels_over_24=int((D > 24).sum()), pixels_over_24_pct=round(float((D > 24).mean() * 100), 4))
    dm = np.clip(D * 4, 0, 255).astype(np.uint8); Image.fromarray(np.dstack([dm, dm, dm])).save(f"{out}_diff_{v}.png")
print("ASSEMBLED vs ORIGINAL", diffs)
# ---- 3. separated: every module pulled out of the chassis along its module connector, parts of each module spread by their own connectors
byname = {o.name: o for o in body}; conns = proto["connectors"]; gap = 0.10 * diag
modof = {v["name"]: v["module"] for v in P_.values()}; mod_c = {}
for c in conns:
    if cfg["connectors"] and modof[c["child"]] != modof[c["parent"]]: mod_c.setdefault(modof[c["child"]], c)
show(False, True, True)
ctr_all = cx
for o in body:
    m = modof[o.name]; c = mod_c.get(m)
    if c is None: continue
    ax = np.array(c["axis"]); o.location = Vector(-ax * gap * 1.6)
for o in conn:
    ch = o.name.split("|")[1] if o.name.startswith("male") else o.name.split("|")[2]; c = mod_c.get(modof[ch])
    if c is not None: o.location = Vector(-np.array(c["axis"]) * gap * 1.6)
for c in conns:                                  # within a module: child part slides out along its own insertion axis
    if modof[c["child"]] == modof[c["parent"]] and c["geometry"]:
        ax = np.array(c["axis"]); o = byname[c["child"]]; o.location = o.location + Vector(-ax * gap * 0.7)
        for k in conn:
            if k.name.startswith("male|" + c["child"] + "|"): k.location = k.location + Vector(-ax * gap * 0.7)
view("q"); shot(f"{out}_separated_q.png", s=8); view("side"); shot(f"{out}_separated_side.png", s=8)
for o in body + conn: o.location = Vector((0, 0, 0))
# the connector polygons inside the part meshes are identical to the standalone connector objects: strip them from the render copies so the coloured male/female solids are not z-fighting with them
GREY = np.array(conn[0].data.uv_layers[0].data[0].uv); show(False, True, False)
for o in body:
    b_ = bmesh.new(); b_.from_mesh(o.data); uvl = b_.loops.layers.uv.active
    kill = [f for f in b_.faces if all(np.abs(np.array(l[uvl].uv) - GREY).max() < 1e-5 for l in f.loops)]
    bmesh.ops.delete(b_, geom=kill, context="FACES"); b_.to_mesh(o.data); b_.free()
# ---- 4. close-ups: connector parts coloured (male yellow, female cyan), separated vs inserted
MALE, FEM = flat((1, 0.85, 0.1)), flat((0.1, 0.9, 1))
def glassy(color, a=0.45):
    m = bpy.data.materials.new("g"); m.use_nodes = True; t = m.node_tree; t.nodes.clear(); e = t.nodes.new("ShaderNodeEmission"); e.inputs[0].default_value = (*color, 1)
    tr = t.nodes.new("ShaderNodeBsdfTransparent"); mx = t.nodes.new("ShaderNodeMixShader"); mx.inputs[0].default_value = a; k = t.nodes.new("ShaderNodeOutputMaterial")
    t.links.new(tr.outputs[0], mx.inputs[1]); t.links.new(e.outputs[0], mx.inputs[2]); t.links.new(mx.outputs[0], k.inputs[0]); return m
FEM = glassy((0.1, 0.9, 1), 0.5)                      # socket is see-through so the inserted pin can be seen inside it
ghost = bpy.data.materials.new("ghost"); ghost.use_nodes = True; gt = ghost.node_tree; gt.nodes.clear(); gtn = gt.nodes.new("ShaderNodeTexImage"); gtn.image = tex; ge = gt.nodes.new("ShaderNodeEmission"); gtr = gt.nodes.new("ShaderNodeBsdfTransparent")
gmx = gt.nodes.new("ShaderNodeMixShader"); gmx.inputs[0].default_value = 0.35; gko = gt.nodes.new("ShaderNodeOutputMaterial")
gt.links.new(gtn.outputs[0], ge.inputs[0]); gt.links.new(gtr.outputs[0], gmx.inputs[1]); gt.links.new(ge.outputs[0], gmx.inputs[2]); gt.links.new(gmx.outputs[0], gko.inputs[0])
sc.cycles.transparent_max_bounces = 12
for o in conn: o.data.materials.clear(); o.data.materials.append(MALE if o.name.startswith("male") else FEM)
def pick(pred, key=lambda c: c["radius"]):
    L_ = [c for c in conns if c["geometry"] and pred(c)]; return max(L_, key=key) if L_ else None
keyc = [("head <-> neck/chassis", pick(lambda c: modof[c["child"]] == "Head" and modof[c["parent"]] == "Chassis")),
        ("leg axle (limb sections)", pick(lambda c: c["type"] == "axle" and modof[c["child"]] == modof[c["parent"]] and "Leg" in modof[c["child"]])),
        ("cannon -> mount", pick(lambda c: c["child"].startswith("Top_Mount_Cannon"))),
        ("mount -> chassis", pick(lambda c: c["parent"].startswith("Chassis") and modof[c["child"]] == "Top Mount"))]
keyc = [(n, dict(c, role=n)) for n, c in keyc if c]
conns_k = [c for _, c in keyc]
tiles = []
for c in conns_k:
    ax = np.array(c["axis"]); pos = np.array(c["pos"]); r = c["radius"]; L = c["length"]
    side = np.cross(ax, [0, 0, 1]); side = side / np.linalg.norm(side) if np.linalg.norm(side) > 1e-6 else np.array([1, 0, 0])
    row = []
    for state in ("separated", "inserted"):
        off = -ax * (gap if state == "separated" else 0)
        ch = byname[c["child"]]; ch.location = Vector(off)
        for o in conn:
            if o.name.startswith("male|" + c["child"] + "|"): o.location = Vector(off)
        for o in conn: o.show_in_front = True; o.hide_render = not (o.name.split("|")[1] == c["child"] and o.name.split("|")[2] == c["parent"])
        cam.data.type = "ORTHO"; cam.data.ortho_scale = (0.13 if state == "inserted" else 0.22) * diag; mid = pos - ax * (gap * 0.45 if state == "separated" else 0)
        cam.location = Vector(mid + side * 3); cam.rotation_euler = (Vector(mid) - cam.location).to_track_quat("-Z", "Y").to_euler()
        # inserted view: hide the shells of the two parts so the joint itself can be seen (x-ray look)
        pair = (c["child"], c["parent"])      # x-ray: only the two connected parts, ghosted, so the hidden connector is visible
        for o in body:
            o.hide_render = o.name not in pair
            o.data.materials.clear(); o.data.materials.append(ghost)
        row.append(shot(f"{out}_tmp.png", 640, 640, 12))
        for o in body: o.hide_render = False; o.data.materials.clear(); o.data.materials.append(mat)
    ch.location = Vector((0, 0, 0))
    for o in conn: o.location = Vector((0, 0, 0))
    tiles.append(np.hstack(row))
sheet = Image.fromarray(np.vstack(tiles).astype(np.uint8)); d_ = ImageDraw.Draw(sheet)
for i, c in enumerate(conns_k):
    d_.text((8, 8 + i * 640), f"{c['role']}: {c['child']} -> {c['parent']}   type={c['type']}  r={c['radius']:.4f}   LEFT: separated   RIGHT: inserted (yellow = male on child, cyan = female socket on parent)", fill=(255, 255, 255))
sheet.save(f"{out}_closeups.png"); os.remove(f"{out}_tmp.png")
cfg["build"]["reassembly"] = res; cfg["build"]["assembled_vs_original"] = diffs; cfg["build"]["render_s"] = round(time.time() - T0, 1); cfg["build"]["key_connections"] = [dict(role=c["role"], parent=c["parent"], child=c["child"], type=c["type"]) for c in conns_k]
json.dump(cfg, open(os.path.join(work, "kit.config.json"), "w"), indent=1)
print("render time", round(time.time() - T0, 1))
