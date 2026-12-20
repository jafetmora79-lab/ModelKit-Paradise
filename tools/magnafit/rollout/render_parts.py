"""Per-part inspection sheet (Blender Workbench): blender -b -P render_parts.py -- <glb> <out_dir> [part filter substring]
Each part alone, two opposite 3/4 views; INT_ (recessed cap) surfaces red, original surface grey. One png per part."""
import sys, os, re, math
import bpy
from mathutils import Vector
glb, out = sys.argv[sys.argv.index("--") + 1:][:2]; flt = (sys.argv[sys.argv.index("--") + 3:] or [""])[0]
os.makedirs(out, exist_ok=True)
bpy.ops.wm.read_factory_settings(use_empty=True); bpy.ops.import_scene.gltf(filepath=glb)
parts = [o for o in bpy.data.objects if o.type == 'MESH' and flt in o.name]
grey = bpy.data.materials.new("g"); grey.diffuse_color = (0.7, 0.7, 0.72, 1); red = bpy.data.materials.new("r"); red.diffuse_color = (0.9, 0.05, 0.05, 1)
for o in parts:
    ms = [m.name if m else "" for m in o.data.materials]; o.data.materials.clear(); o.data.materials.append(grey); o.data.materials.append(red)
    for p in o.data.polygons: p.material_index = 1 if (p.material_index < len(ms) and ms[p.material_index].startswith("INT_")) else 0
sc = bpy.context.scene; sc.render.engine = 'BLENDER_WORKBENCH'; sc.render.resolution_x = 360; sc.render.resolution_y = 360
sc.display.shading.light = 'STUDIO'; sc.display.shading.color_type = 'MATERIAL'; sc.world = bpy.data.worlds.new("w"); sc.world.color = (0.93, 0.94, 0.96)
cam = bpy.data.cameras.new("c"); cam.type = 'ORTHO'; co = bpy.data.objects.new("c", cam); sc.collection.objects.link(co); sc.camera = co
for o in parts:
    for q in parts: q.hide_render = q is not o
    vs = [o.matrix_world @ Vector(c) for c in o.bound_box]; lo = Vector(map(min, zip(*vs))); hi = Vector(map(max, zip(*vs))); ctr = (lo + hi) / 2; cam.ortho_scale = max(hi - lo) * 1.2
    nm = re.sub(r"\.\d+$", "", o.name)
    for i, d in enumerate((Vector((1, -1, 0.8)), Vector((-1, 1, -0.5)))):
        d = d.normalized(); co.location = ctr + d * 50; co.rotation_euler = (-d).to_track_quat('-Z', 'Y').to_euler()
        sc.render.filepath = os.path.join(out, f"{nm}_v{i}.png"); bpy.ops.render.render(write_still=True)
print("PARTS_DONE", len(parts))
