"""Quick textured orthographic crop of the ORIGINAL GLB with part boundaries (for judging where a cut goes).  ~3 s.
  python kit_view.py -- model.glb work out.png view cx cy cz size [px]      view = side|top|front ; centre in glb Blender coords (Z up)"""
import sys, os, json, numpy as np
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import bpy, bmesh, kitpipe
from mathutils import Vector
from bpy_extras.object_utils import world_to_camera_view
from PIL import Image, ImageDraw
glb, work, out, view = sys.argv[sys.argv.index("--") + 1:][:4]; cx, cy, cz, size = [float(x) for x in sys.argv[sys.argv.index("--") + 5:][:4]]; rest = sys.argv[sys.argv.index("--") + 9:]; px = int(rest[0]) if rest else 900; IDS = len(rest) > 1 and rest[1] == "ids"
an = json.load(open(os.path.join(work, "analysis.json"))); cfg = json.load(open(os.path.join(work, "kit.config.json")))
bpy.ops.wm.read_factory_settings(use_empty=True); bpy.ops.import_scene.gltf(filepath=glb)
o = [x for x in bpy.data.objects if x.type == "MESH"][0]; pp = kitpipe.polygon_parts(o.data, an, cfg)[0]
import colorsys
PN = {int(k): v["name"] for k, v in cfg["parts"].items()}
if IDS:                                                     # flat ID colours per part + name labels
    ms = {}
    for p in PN:
        r, g, b = colorsys.hsv_to_rgb((p * 0.618) % 1, 0.55, 0.9); m = bpy.data.materials.new(str(p)); m.use_nodes = True; t = m.node_tree; t.nodes.clear()
        e = t.nodes.new("ShaderNodeEmission"); e.inputs[0].default_value = (r, g, b, 1); oo = t.nodes.new("ShaderNodeOutputMaterial"); t.links.new(e.outputs[0], oo.inputs[0]); o.data.materials.append(m); ms[p] = len(o.data.materials) - 1
    for i, pl in enumerate(o.data.polygons): pl.material_index = ms[int(pp[i])]
nt = o.data.materials[0].node_tree; bs = [n for n in nt.nodes if n.type == "BSDF_PRINCIPLED"][0]; tex = bs.inputs["Base Color"].links[0].from_socket
em = nt.nodes.new("ShaderNodeEmission"); nt.links.new(tex, em.inputs["Color"]); nt.links.new(em.outputs[0], [n for n in nt.nodes if n.type == "OUTPUT_MATERIAL"][0].inputs["Surface"])
sc = bpy.context.scene; sc.render.engine = "CYCLES"; sc.cycles.device = "CPU"; sc.cycles.samples = 6; sc.view_settings.view_transform = "Standard"; sc.render.resolution_x = sc.render.resolution_y = px
w = bpy.data.worlds.new("w"); w.use_nodes = True; w.node_tree.nodes["Background"].inputs[0].default_value = (0.1, 0.11, 0.14, 1); sc.world = w
cam = bpy.data.objects.new("c", bpy.data.cameras.new("c")); sc.collection.objects.link(cam); sc.camera = cam; cam.data.type = "ORTHO"; cam.data.ortho_scale = size
d = {"side": (0, -3, 0), "top": (0, 0, 3), "front": (-3, 0, 0)}[view]; cam.location = Vector((cx + d[0], cy + d[1], cz + d[2])); cam.rotation_euler = (Vector((cx, cy, cz)) - cam.location).to_track_quat("-Z", "Y" if view != "top" else "X").to_euler()
sc.render.filepath = out + ".tmp.png"; bpy.ops.render.render(write_still=True); im = Image.open(out + ".tmp.png").convert("RGB"); dr = ImageDraw.Draw(im)
def pr(p): q = world_to_camera_view(sc, cam, Vector(p)); return (q.x * px, (1 - q.y) * px)
for g in range(-10, 11):                                   # coordinate ticks every 0.05 (glb units)
    for ax, lab in ((0, "xyz"[{"side": 0, "top": 0, "front": 1}[view]]), ):
        pass
ticks = np.arange(np.floor((min(cx, cy, cz) - size) * 20) / 20, (max(cx, cy, cz) + size), 0.05)
hv = {"side": (0, 2), "top": (0, 1), "front": (1, 2)}[view]; cc = (cx, cy, cz)
for t in ticks:
    for k, a in enumerate(hv):
        if abs(t - cc[a]) < size / 2:
            q = list(cc); q[a] = t; x, y = pr(q)
            if k == 0: dr.line([(x, px - 12), (x, px)], fill=(255, 255, 255)); dr.text((x + 2, px - 24), f"{t:.2f}", fill=(255, 255, 255))
            else: dr.line([(0, y), (12, y)], fill=(255, 255, 255)); dr.text((14, y - 5), f"{t:.2f}", fill=(255, 255, 255))
if IDS:
    pcs = kitpipe.polygon_parts(o.data, an, cfg)[1]
    for p, nm in PN.items():
        m_ = pp == p; c_ = pcs[m_].mean(0); x, y = pr(c_)
        if -20 < x < px + 20 and -20 < y < px + 20: dr.text((x - 30, y), nm.replace("_", " ")[:22], fill=(255, 255, 255))
im.save(out); os.remove(out + ".tmp.png"); print("saved", out)
