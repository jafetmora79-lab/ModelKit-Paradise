"""Gridded orthographic views of a mesh, for planning cuts.  blender -b FILE.blend -P tools/dragon/views.py -- OUTDIR [part colours]"""
import bpy, sys, math, os, colorsys
from mathutils import Vector
out = sys.argv[sys.argv.index("--") + 1]; os.makedirs(out, exist_ok=True)
SC = bpy.context.scene; SC.render.engine = "BLENDER_WORKBENCH"; SH = SC.display.shading
meshes = [o for o in SC.collection.objects if o.type == "MESH"]
SH.light = "STUDIO"; SH.color_type = "OBJECT" if len(meshes) > 1 else "SINGLE"; SH.single_color = (0.62, 0.64, 0.68); SH.show_cavity = True
for i, o in enumerate(sorted(meshes, key=lambda o: o.name)):
    o.color = (*colorsys.hsv_to_rgb((i * 0.381) % 1.0, 0.65, 0.9 if i % 2 else 0.65), 1)
SC.view_settings.view_transform = "Standard"; SC.world = bpy.data.worlds.new("w")
cam = bpy.data.cameras.new("c"); cam.type = "ORTHO"; co = bpy.data.objects.new("c", cam); SC.collection.objects.link(co); SC.camera = co
# name: (camera direction, up, width in model units, centre)
V = {"side": ((1, 0, 0), 2.0, (0, 0, 0), 1800, 1000), "side2": ((-1, 0, 0), 2.0, (0, 0, 0), 1800, 1000), "top": ((0, 0, 1), 2.0, (0, 0, 0), 1800, 620), "front": ((0, -1, 0), 1.0, (0, 0, 0), 900, 1000),
     "quarter": ((0.75, -0.65, 0.35), 1.9, (0, 0, 0), 1600, 1100)}
for name, (d, width, c, rx, ry) in V.items():
    d = Vector(d).normalized(); co.location = Vector(c) + d * 5
    co.rotation_euler = (-d).to_track_quat("-Z", "Y").to_euler()
    if name == "top": co.rotation_euler = (0, 0, math.radians(90))
    cam.ortho_scale = width; SC.render.resolution_x = rx; SC.render.resolution_y = ry
    SC.render.filepath = os.path.abspath(os.path.join(out, name + ".png")); bpy.ops.render.render(write_still=True)
