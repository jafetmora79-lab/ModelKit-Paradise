"""blender -b -P render_view.py -- <glb> <out.png> <mode: assembled|exploded> [size]  (Workbench, texture colour; markers hidden)"""
import sys, bpy, math
from mathutils import Vector
glb, out, mode = sys.argv[sys.argv.index("--") + 1:][:3]; S = 420
bpy.ops.wm.read_factory_settings(use_empty=True); bpy.ops.import_scene.gltf(filepath=glb)
ms = [o for o in bpy.data.objects if o.type == 'MESH' and len(o.data.polygons) > 0]
def bb(objs):
    pts = [o.matrix_world @ Vector(c) for o in objs for c in o.bound_box]; lo = Vector(map(min, zip(*pts))); hi = Vector(map(max, zip(*pts))); return lo, hi
lo, hi = bb(ms); cen = (lo + hi) / 2
if mode == "exploded":
    for o in ms:
        pts = [o.matrix_world @ Vector(c) for c in o.bound_box]; c = sum(pts, Vector()) / 8; d = c - cen
        o.location += d * 0.9
lo, hi = bb(ms); cen = (lo + hi) / 2; size = (hi - lo).length
sc = bpy.context.scene; sc.render.engine = 'BLENDER_WORKBENCH'; sc.render.resolution_x = S * (2 if mode == "exploded" else 1); sc.render.resolution_y = S
sc.display.shading.light = 'STUDIO'; sc.display.shading.color_type = 'TEXTURE'; sc.render.film_transparent = False
sc.world = bpy.data.worlds.new("w"); sc.world.color = (0.9, 0.9, 0.92)
cam = bpy.data.objects.new("c", bpy.data.cameras.new("c")); sc.collection.objects.link(cam); sc.camera = cam
cam.data.type = 'ORTHO'; cam.data.ortho_scale = size * (0.62 if mode == "assembled" else 0.95) * (1.0)
d = Vector((0.55, -1.0, 0.45)).normalized(); cam.location = cen + d * size * 3; cam.rotation_euler = (-d).to_track_quat('-Z', 'Y').to_euler()
sc.render.filepath = out; bpy.ops.render.render(write_still=True)
