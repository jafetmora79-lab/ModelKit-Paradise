"""Verify + render the 3-connection prototype.  python kit_proto_render.py -- model.glb work/NAME protodir out_prefix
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
cfg = json.load(open(os.path.join(work, "kit.config.json"))); an = json.load(open(os.path.join(work, "analysis.json"))); proto = json.load(open(os.path.join(pdir, "proto.json")))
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
# ---- import the exported kit parts
before = set(bpy.data.objects); parts = {}; conn = []
for f in proto["files"]:
    bpy.ops.import_scene.gltf(filepath=os.path.join(pdir, f))
new = [o for o in bpy.data.objects if o not in before and o.type == "MESH"]
body = [o for o in new if "__male_" not in o.name and "__female_" not in o.name]; conn = [o for o in new if o not in body]
# ---- 1. reassembly == original (every original polygon present once, same position, same UV)
cc, cuv = [], []
for o in body:
    c, u, _ = poly_data(o); cc.append(c); cuv.append(u)
cc = np.vstack(cc); cuv = np.vstack(cuv)
d, ix = cKDTree(cc).query(oc); uvd = np.abs(cuv[ix] - ouv).max()
res = dict(original_polygons=len(oc), reassembled_polygons=len(cc), max_position_error=float(d.max()), max_uv_error=float(uvd), uv_mismatch_polygons=int((np.abs(cuv[ix] - ouv).max(1) > 1e-4).sum()), unmatched=int((d > 1e-5).sum()))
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
# ---- 3. separated: pull the six involved parts out along their insertion axes
show(False, True, True)
name_of = {p: P_[str(p)]["name"] for p in map(int, P_)}
byname = {o.name.split(".")[0]: o for o in body}
conns = proto["sel"]; gap = 0.10 * diag; moved = []
for c in conns:
    ax = np.array(c["axis"]); ch = byname[name_of[c["child"]]]; ch.location = Vector(-ax * gap)
    for o in conn:
        if o.name.startswith(name_of[c["child"]] + "__male"): o.location = Vector(-ax * gap)
    moved.append(ch)
view("q"); shot(f"{out}_separated_q.png", s=8); view("side"); shot(f"{out}_separated_side.png", s=8)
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
for o in conn: o.data.materials.clear(); o.data.materials.append(MALE if "__male_" in o.name else FEM)
tiles = []
for c in conns:
    ax = np.array(c["axis"]); pos = np.array(c["pos"]); r = c["radius"]; L = c["length"]
    side = np.cross(ax, [0, 0, 1]); side = side / np.linalg.norm(side) if np.linalg.norm(side) > 1e-6 else np.array([1, 0, 0])
    row = []
    for state in ("separated", "inserted"):
        off = -ax * (gap if state == "separated" else 0)
        ch = byname[name_of[c["child"]]]; ch.location = Vector(off)
        for o in conn:
            if o.name.startswith(name_of[c["child"]] + "__male"): o.location = Vector(off)
        for o in conn: o.show_in_front = True
        cam.data.type = "ORTHO"; cam.data.ortho_scale = (0.13 if state == "inserted" else 0.22) * diag; mid = pos - ax * (gap * 0.45 if state == "separated" else 0)
        cam.location = Vector(mid + side * 3); cam.rotation_euler = (Vector(mid) - cam.location).to_track_quat("-Z", "Y").to_euler()
        # inserted view: hide the shells of the two parts so the joint itself can be seen (x-ray look)
        pair = (name_of[c["child"]], name_of[c["parent"]])      # x-ray: only the two connected parts, ghosted, so the hidden connector is visible
        for o in body:
            o.hide_render = o.name.split(".")[0] not in pair
            o.data.materials.clear(); o.data.materials.append(ghost)
        row.append(shot(f"{out}_tmp.png", 640, 640, 12))
        for o in body: o.hide_render = False; o.data.materials.clear(); o.data.materials.append(mat)
    ch.location = Vector((0, 0, 0))
    for o in conn: o.location = Vector((0, 0, 0))
    tiles.append(np.hstack(row))
sheet = Image.fromarray(np.vstack(tiles).astype(np.uint8)); d_ = ImageDraw.Draw(sheet)
for i, c in enumerate(conns):
    d_.text((8, 8 + i * 640), f"{c['role']}: {name_of[c['child']]} -> {name_of[c['parent']]}   type={c['type']}  r={c['radius']:.4f}   LEFT: separated   RIGHT: inserted (yellow = male on child, cyan = female socket on parent)", fill=(255, 255, 255))
sheet.save(f"{out}_closeups.png"); os.remove(f"{out}_tmp.png")
cfg["prototype"]["reassembly"] = res; cfg["prototype"]["assembled_vs_original"] = diffs; cfg["prototype"]["render_s"] = round(time.time() - T0, 1)
json.dump(cfg, open(os.path.join(work, "kit.config.json"), "w"), indent=1)
print("render time", round(time.time() - T0, 1))
