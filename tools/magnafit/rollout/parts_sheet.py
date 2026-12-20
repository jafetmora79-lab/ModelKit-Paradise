"""Compact loose-parts contact sheet: blender -b -P parts_sheet.py -- <blockout.glb> <out.png> [cols] [thumb px] [name-substring]
Every part alone (one 3/4 view, framed on the part), INT_ (generated interior) surfaces red, label = part name. One image per kit."""
import sys, os, re, math
import bpy
from mathutils import Vector
a = sys.argv[sys.argv.index("--") + 1:]; glb, out = a[0], a[1]; cols = int(a[2]) if len(a) > 2 else 8; T = int(a[3]) if len(a) > 3 else 220; flt = a[4] if len(a) > 4 else ""
bpy.ops.wm.read_factory_settings(use_empty=True); bpy.ops.import_scene.gltf(filepath=glb)
objs = sorted([o for o in bpy.data.objects if o.type == 'MESH' and flt in o.name], key=lambda o: o.name)
for o in objs:
    for i, s in enumerate(o.material_slots):
        if s.material and s.material.name.startswith("INT_"): s.material = s.material.copy(); s.material.diffuse_color = (0.85, 0.1, 0.1, 1)
sc = bpy.context.scene; sc.render.engine = 'BLENDER_WORKBENCH'; sc.render.resolution_x = T; sc.render.resolution_y = T
sh = sc.display.shading; sh.light = 'STUDIO'; sh.color_type = 'MATERIAL'; sh.show_cavity = False
sc.view_settings.view_transform = 'Standard'; sc.render.film_transparent = False; sc.world = bpy.data.worlds.new("w"); sc.world.color = (0.78, 0.78, 0.8)
cam = bpy.data.objects.new("c", bpy.data.cameras.new("c")); sc.collection.objects.link(cam); sc.camera = cam
d = Vector((1.0, -1.0, 0.8)).normalized(); tmp = os.path.join(os.path.dirname(out), "_ps"); os.makedirs(tmp, exist_ok=True); files = []
for i, o in enumerate(objs):
    for p in objs: p.hide_render = p is not o
    pts = [o.matrix_world @ Vector(c) for c in o.bound_box]; ctr = sum(pts, Vector()) / 8; r = max((p - ctr).length for p in pts)
    cam.data.type = 'ORTHO'; cam.data.ortho_scale = max(r * 2.1, 1e-3); cam.location = ctr + d * (r * 4 + 1); cam.rotation_euler = (ctr - cam.location).to_track_quat('-Z', 'Y').to_euler()
    f = os.path.join(tmp, "%03d.png" % i); sc.render.filepath = f; bpy.ops.render.render(write_still=True); files.append((o.name, f))
import json; json.dump(files, open(os.path.join(tmp, "files.json"), "w")); print("RENDERED", len(files), tmp)
