"""Transparent hero render of an assembled kit for the retail box.
KIT=ronin|seraph blender -b --factory-startup -P tools/humanoid/box_model.py -- OUT.png [AZIMUTH ELEVATION]   (azimuth 90 = looking at the front)
Production albedo, soft warm key from the upper left, cool rim from behind, no ground, no text, no burst."""
import bpy, os, math, sys
KIT = os.environ.get("KIT", "azure_emperor")
from mathutils import Vector
args = sys.argv[sys.argv.index("--") + 1:]; out = args[0]
az = float(args[1]) if len(args) > 1 else 24.0; el = float(args[2]) if len(args) > 2 else 7.0
bpy.ops.wm.read_factory_settings(use_empty=True); SC = bpy.context.scene
before = set(bpy.data.objects); bpy.ops.import_scene.gltf(filepath=os.path.abspath("assets/kits/%s/%s_blockout.glb" % (KIT, KIT)))
kit = [o for o in bpy.data.objects if o not in before and o.type == "MESH"]
img = bpy.data.images.load(os.path.abspath("assets/kits/%s/%s_albedo.png" % (KIT, KIT)))
mat = bpy.data.materials.new("kit"); mat.use_nodes = True; tn = mat.node_tree.nodes.new("ShaderNodeTexImage"); tn.image = img
b = mat.node_tree.nodes["Principled BSDF"]; mat.node_tree.links.new(tn.outputs["Color"], b.inputs["Base Color"])
b.inputs["Roughness"].default_value = 0.42; b.inputs["Specular IOR Level"].default_value = 0.6
for o in kit:
    o.data.materials.clear(); o.data.materials.append(mat)
    for p in o.data.polygons: p.material_index = 0
bpy.context.view_layer.update()
pts = [o.matrix_world @ Vector(c) for o in kit for c in o.bound_box]
c = sum(pts, Vector()) / len(pts); size = max((max(p[i] for p in pts) - min(p[i] for p in pts)) for i in range(3))
SC.render.engine = "BLENDER_EEVEE"; SC.eevee.taa_render_samples = 96
SC.render.film_transparent = True; SC.render.image_settings.file_format = "PNG"; SC.render.image_settings.color_mode = "RGBA"
SC.render.resolution_x = 4000; SC.render.resolution_y = 2250
SC.view_settings.view_transform = "AgX"; SC.view_settings.look = "AgX - Base Contrast"
w = bpy.data.worlds.new("w"); SC.world = w; w.use_nodes = True; bg = w.node_tree.nodes["Background"]; bg.inputs[0].default_value = (0.35, 0.5, 0.8, 1); bg.inputs[1].default_value = 0.55
def lamp(kind, e, loc, col, sz=6.0):
    l = bpy.data.lights.new(kind, kind); l.energy = e; l.color = col
    if kind == "AREA": l.size = sz
    o = bpy.data.objects.new(kind, l); SC.collection.objects.link(o); o.location = loc
    o.rotation_euler = (c - Vector(loc)).to_track_quat("-Z", "Y").to_euler()
lamp("AREA", 5200, c + Vector((-9, -10, 11)), (1.0, 0.93, 0.82), 9)      # key
lamp("AREA", 2600, c + Vector((10, 9, 5)), (0.62, 0.8, 1.0), 7)            # cool rim from behind
lamp("AREA", 900, c + Vector((6, -9, 2)), (0.8, 0.9, 1.0), 8)              # soft fill
cam = bpy.data.objects.new("cam", bpy.data.cameras.new("cam")); SC.collection.objects.link(cam); SC.camera = cam
cam.data.lens = 85; cam.data.sensor_width = 36
a = math.radians(az); e = math.radians(el); d = size * float(os.environ.get("DIST", "3.0"))
cam.location = c + Vector((math.sin(a) * math.cos(e), -math.cos(a) * math.cos(e), math.sin(e))) * d
cam.rotation_euler = (c - cam.location).to_track_quat("-Z", "Y").to_euler()
SC.render.filepath = out; bpy.ops.render.render(write_still=True); print("RENDERED")
