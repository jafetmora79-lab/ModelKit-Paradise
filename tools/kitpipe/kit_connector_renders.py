"""Close-up renders of REAL connectors from the exported part files - no debug markers, no colour coding, no ghosting.
  python kit_connector_renders.py -- work/NAME builddir out.png [n=5]
Per connector (left to right): separated + cut in half through the pin axis | inserted + cut in half | inserted, exterior (nothing visible = hidden).
Material = the game's: the original texture with the neutral texel on connector faces. Picks a spread of connector types (head/neck, axles, armor pegs)."""
import sys, os, json, math
import numpy as np
import bpy, bmesh
from mathutils import Vector
from PIL import Image, ImageDraw
work, pdir, out = sys.argv[sys.argv.index("--") + 1:][:3]; N = int(sys.argv[sys.argv.index("--") + 4]) if len(sys.argv) > sys.argv.index("--") + 4 else 5
cfg = json.load(open(os.path.join(work, "kit.config.json"))); bj = json.load(open(os.path.join(pdir, "build.json")))
aud = {(r["child"], r["parent"]): r for r in json.load(open(os.path.join(pdir, "audit.json")))["connectors"]} if os.path.exists(os.path.join(pdir, "audit.json")) else {}
geo = [c for c in bj["connectors"] if c["geometry"]]
def pick():
    sel = []; want = [lambda c: c["child"].startswith("Head_Neck"), lambda c: c["type"] == "axle", lambda c: c["child"].startswith("Front_Leg") and c["type"] == "peg", lambda c: c["child"].startswith("Head_Block") or c["child"].startswith("Head_Plate"), lambda c: c["child"].startswith("Hind_Leg") and c["type"] == "peg"]
    for w in want:
        for c in geo:
            if w(c) and c not in sel: sel.append(c); break
    for c in geo:
        if len(sel) >= N: break
        if c not in sel: sel.append(c)
    return sel[:N]
sel = pick()
bpy.ops.wm.read_factory_settings(use_empty=True)
bpy.ops.import_scene.gltf(filepath=os.path.join(pdir, "parts", sel[0]["child"] + ".glb"))
tex = [i for i in bpy.data.images if i.size[0] > 0]
tex = tex[0] if tex else bpy.data.images.load(os.path.join(pdir, "game", [f for f in os.listdir(os.path.join(pdir, "game")) if f.endswith("_albedo.png")][0]))
if tex.size[0] == 0 or tex.size[0] <= 8: tex = bpy.data.images.load(os.path.join(pdir, "game", [f for f in os.listdir(os.path.join(pdir, "game")) if f.endswith("_albedo.png")][0]))
for o in list(bpy.data.objects): bpy.data.objects.remove(o)
mat = bpy.data.materials.new("tex"); mat.use_nodes = True; nt = mat.node_tree; nt.nodes.clear(); tn = nt.nodes.new("ShaderNodeTexImage"); tn.image = tex; em = nt.nodes.new("ShaderNodeEmission"); oo = nt.nodes.new("ShaderNodeOutputMaterial")
nt.links.new(tn.outputs[0], em.inputs[0]); nt.links.new(em.outputs[0], oo.inputs[0])
sc = bpy.context.scene; sc.render.engine = "CYCLES"; sc.cycles.device = "CPU"; sc.cycles.samples = 10; sc.view_settings.view_transform = "Standard"
w = bpy.data.worlds.new("w"); w.use_nodes = True; w.node_tree.nodes["Background"].inputs[0].default_value = (0.09, 0.1, 0.13, 1); sc.world = w
cam = bpy.data.objects.new("cam", bpy.data.cameras.new("cam")); sc.collection.objects.link(cam); sc.camera = cam; cam.data.type = "ORTHO"
def load(name):
    bpy.ops.import_scene.gltf(filepath=os.path.join(pdir, "parts", name + ".glb")); o = [x for x in bpy.data.objects if x.type == "MESH" and x.name.split(".")[0] == name and not x.get("_used")][-1]; o["_used"] = 1
    o.data.materials.clear(); o.data.materials.append(mat); return o
def halve(o, pos, nrm):
    b = bmesh.new(); b.from_mesh(o.data); bmesh.ops.bisect_plane(b, geom=list(b.verts) + list(b.edges) + list(b.faces), plane_co=Vector(pos), plane_no=Vector(nrm), clear_inner=False, clear_outer=False)
    kill = [f for f in b.faces if (np.array(f.calc_center_median()[:]) - pos) @ nrm > 1e-9]; bmesh.ops.delete(b, geom=kill, context="FACES"); b.to_mesh(o.data); b.free()
def shot(path, o_list, pos, nrm, up, scale, px=520):
    cam.data.ortho_scale = scale; cam.location = Vector(pos + nrm * 5 * scale); cam.rotation_euler = (Vector(pos) - cam.location).to_track_quat("-Z", "Y").to_euler()
    sc.render.resolution_x = sc.render.resolution_y = px; sc.render.filepath = path; bpy.ops.render.render(write_still=True); return np.array(Image.open(path).convert("RGB"))
rows = []; labels = []
for c in sel:
    pos = np.array(c["pos"]); ax = np.array(c["axis"]); ax /= np.linalg.norm(ax); r = c["radius"]; f = c["fit"]
    side = np.cross(ax, [0, 0, 1]); side = side / np.linalg.norm(side) if np.linalg.norm(side) > 1e-6 else np.array([1, 0, 0]); nrm = side if c["type"] != "tabs" else np.cross(ax, side)   # cut plane contains the pin axis (for tabs: through both pins)
    nrm = np.cross(ax, nrm) if c["type"] == "tabs" else side
    nrm = np.cross(ax, side) if c["type"] != "tabs" else np.cross(ax, np.cross(ax, side))
    nrm = nrm / np.linalg.norm(nrm); up = ax
    for o in list(bpy.data.objects):
        if o.type == "MESH": bpy.data.objects.remove(o)
    ch = load(c["child"]); pa = load(c["parent"]); scale = 30 * r; gap = (f["depth"] + (f["tb"] - f["ta"]) + 3 * r)
    tiles = []
    for state in ("separated", "inserted"):
        ch.location = Vector(-ax * gap) if state == "separated" else Vector((0, 0, 0))
        for o in (ch, pa): o.data = o.data.copy()
        for o in (ch, pa): halve(o, pos if state == "inserted" else (pos - ax * 0 if o is pa else pos - ax * gap), nrm)
        tiles.append(shot(out + "_t.png", (ch, pa), pos - (ax * gap * 0.5 if state == "separated" else 0), nrm, up, scale * (1.35 if state == "separated" else 1.0)))
        ch.data = bpy.data.meshes.new("x"); 
        for o in list(bpy.data.objects):
            if o.type == "MESH": bpy.data.objects.remove(o)
        ch = load(c["child"]); pa = load(c["parent"])
    ch.location = Vector((0, 0, 0)); tiles.append(shot(out + "_t.png", (ch, pa), pos, -nrm, up, scale * 2.2))
    rows.append(np.hstack(tiles)); a = aud.get((c["child"], c["parent"]), {}); labels.append(f"{c['child']} -> {c['parent']}  type={c['type']}  pin r={r:.4f}  clearance={a.get('clearance_min_over_r','?')}r  audit={'PASS' if a.get('pass') else 'n/a'}")
sheet = Image.fromarray(np.vstack(rows)); d_ = ImageDraw.Draw(sheet)
for i, t in enumerate(labels): d_.text((8, 8 + i * 520), t + "    |  separated, cut in half   |   inserted, cut in half   |   inserted, outside view (hole hidden)", fill=(255, 255, 255))
sheet.save(out); os.remove(out + "_t.png"); print("wrote", out, labels)
