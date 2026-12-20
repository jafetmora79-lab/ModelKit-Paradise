"""Contact sheet of every part of a kit (two views each, original texture) to check cut faces. blender -b -P parts_sheet.py -- <repo> <kit dir with lion_blockout.glb> <out.png>"""
import bpy, sys, os, math
from mathutils import Vector
repo, kdir, out = sys.argv[-3:]; KIT = "lion"; tmp = os.path.dirname(out) + "/_sheet"; os.makedirs(tmp, exist_ok=True)
bpy.ops.wm.read_factory_settings(use_empty=True); bpy.ops.import_scene.gltf(filepath=kdir + f"/{KIT}_blockout.glb")
img = bpy.data.images.load(repo + f"/assets/kits/{KIT}/{KIT}_albedo.png")
for mat in bpy.data.materials:
    if not mat.node_tree: continue
    b = next((n for n in mat.node_tree.nodes if n.type == "BSDF_PRINCIPLED"), None)
    if b: tn = mat.node_tree.nodes.new("ShaderNodeTexImage"); tn.image = img; mat.node_tree.links.new(tn.outputs["Color"], b.inputs["Base Color"])
sc = bpy.context.scene; sc.render.engine = "BLENDER_WORKBENCH"; sh = sc.display.shading; sh.light = "STUDIO"; sh.color_type = "TEXTURE"; sh.show_object_outline = True
sc.world = bpy.data.worlds.new("w"); sc.world.color = (0.93, 0.94, 0.96); cam = bpy.data.objects.new("c", bpy.data.cameras.new("c")); sc.collection.objects.link(cam); cam.data.type = "ORTHO"; sc.camera = cam
sc.render.resolution_x = sc.render.resolution_y = 240
parts = sorted((o for o in bpy.data.objects if o.type == "MESH"), key=lambda o: o.name); files = []
for o in parts:
    for x in parts: x.hide_render = x is not o
    vs = [o.matrix_world @ v.co for v in o.data.vertices]; c = sum(vs, Vector()) / len(vs); r = max((v - c).length for v in vs); cam.data.ortho_scale = r * 2.2
    for vi, view in enumerate(((-.6, -.8, .5), (.7, .6, -.6))):
        cam.location = c + Vector(view).normalized() * 40; cam.rotation_euler = (c - cam.location).to_track_quat("-Z", "Y").to_euler()
        f = f"{tmp}/{len(files):03d}.png"; sc.render.filepath = f; bpy.ops.render.render(write_still=True); files.append(f)
import json; json.dump([o.name for o in parts], open(tmp + "/names.json", "w"))
print("TILES", len(parts))
