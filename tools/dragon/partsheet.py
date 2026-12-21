"""Every part on its own, cut faces in grey, for eyeballing slivers and flaps.  blender -b source/dragon/parts.blend -P tools/dragon/partsheet.py -- OUTDIR"""
import bpy, sys, os
from mathutils import Vector
out = sys.argv[sys.argv.index("--") + 1]; os.makedirs(out, exist_ok=True)
SC = bpy.context.scene; SC.render.engine = "BLENDER_WORKBENCH"; SH = SC.display.shading; SH.light = "STUDIO"; SH.color_type = "MATERIAL"; SH.show_cavity = True
for m in bpy.data.materials: m.diffuse_color = (0.85, 0.45, 0.15, 1) if m.name == "cap" else (0.6, 0.65, 0.75, 1)
SC.view_settings.view_transform = "Standard"; SC.render.resolution_x = SC.render.resolution_y = 380
cam = bpy.data.cameras.new("c"); cam.type = "ORTHO"; co = bpy.data.objects.new("c", cam); SC.collection.objects.link(co); SC.camera = co
parts = [o for o in SC.collection.objects if o.type == "MESH"]
for o in parts:
    for q in parts: q.hide_render = q is not o
    pts = [Vector(c) for c in o.bound_box]; at = sum(pts, Vector()) / 8; cam.ortho_scale = max((p - at).length for p in pts) * 1.9
    for i, d in enumerate(((1, -0.15, 0.2), (-0.6, 0.6, 0.45))):
        v = Vector(d).normalized(); co.location = at + v * 5; co.rotation_euler = (-v).to_track_quat("-Z", "Y").to_euler()
        SC.render.filepath = os.path.abspath(os.path.join(out, f"{o.name}@{i}.png")); bpy.ops.render.render(write_still=True)
