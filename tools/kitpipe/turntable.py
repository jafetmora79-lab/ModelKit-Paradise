"""Turntable frames of selected parts (original texture). blender -b -P turntable.py -- <repo> <kit dir> <name prefix> <out dir> [frames]"""
import bpy, sys, os, math
from mathutils import Vector
repo, kdir, prefix, out = sys.argv[-4:-0] if sys.argv[-1] != "x" else sys.argv[-5:-1]; N = 24; os.makedirs(out, exist_ok=True)
bpy.ops.wm.read_factory_settings(use_empty=True); bpy.ops.import_scene.gltf(filepath=kdir + "/lion_blockout.glb")
img = bpy.data.images.load(repo + "/assets/kits/lion/lion_albedo.png")
for mat in bpy.data.materials:
    b = next((n for n in mat.node_tree.nodes if n.type == "BSDF_PRINCIPLED"), None) if mat.node_tree else None
    if b: tn = mat.node_tree.nodes.new("ShaderNodeTexImage"); tn.image = img; mat.node_tree.links.new(tn.outputs["Color"], b.inputs["Base Color"])
sc = bpy.context.scene; sc.render.engine = "BLENDER_WORKBENCH"; sh = sc.display.shading; sh.light = "STUDIO"; sh.color_type = "TEXTURE"; sh.show_object_outline = True
sc.world = bpy.data.worlds.new("w"); sc.world.color = (0.93, 0.94, 0.96); cam = bpy.data.objects.new("c", bpy.data.cameras.new("c")); sc.collection.objects.link(cam); cam.data.type = "ORTHO"; sc.camera = cam
sc.render.resolution_x = sc.render.resolution_y = 260
parts = sorted((o for o in bpy.data.objects if o.type == "MESH" and o.name.startswith(prefix)), key=lambda o: o.name)
for o in bpy.data.objects:
    if o.type == "MESH": o.hide_render = True
for o in parts:
    o.hide_render = False
    vs = [o.matrix_world @ v.co for v in o.data.vertices]; c = sum(vs, Vector()) / len(vs); r = max((v - c).length for v in vs); cam.data.ortho_scale = r * 2.3
    for i in range(N):
        a = 2 * math.pi * i / N; cam.location = c + Vector((math.cos(a) * 0.85, math.sin(a) * 0.85, 0.45)).normalized() * 40
        cam.rotation_euler = (c - cam.location).to_track_quat("-Z", "Y").to_euler(); sc.render.filepath = f"{out}/{o.name}_{i:02d}.png"; bpy.ops.render.render(write_still=True)
    o.hide_render = True
print("TURN", [o.name for o in parts])
