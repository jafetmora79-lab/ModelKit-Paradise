"""Pictures of a cut kit: every part alone in a grid, and an exploded view.  blender -b source/dino/<kit>/parts.blend -P tools/dino/sheet.py -- <out dir>"""
import bpy, sys, math
from mathutils import Vector
out = sys.argv[-1]; SC = bpy.context.scene; SC.render.engine = "BLENDER_WORKBENCH"; sh = SC.display.shading; sh.light = "STUDIO"; sh.color_type = "TEXTURE"; sh.show_cavity = True
ms = [o for o in SC.collection.objects if o.type == "MESH"]
def cen(o): p = [Vector(c) for c in o.bound_box]; return sum(p, Vector()) / 8
def size(o): p = [Vector(c) for c in o.bound_box]; return max(max(q[i] for q in p) - min(q[i] for q in p) for i in range(3))
def shot(path, v, W, H, scale, at):
    cam = bpy.data.cameras.new("c"); cam.type = "ORTHO"; cam.ortho_scale = scale; co = bpy.data.objects.new("c", cam); SC.collection.objects.link(co); SC.camera = co
    v = Vector(v).normalized(); co.location = at + v * 20; co.rotation_euler = v.to_track_quat("Z", "Y").to_euler()
    SC.render.resolution_x = W; SC.render.resolution_y = H; SC.render.filepath = path; bpy.ops.render.render(write_still=True); bpy.data.objects.remove(co)
home = {o: o.location.copy() for o in ms}
mid = sum((cen(o) for o in ms), Vector()) / len(ms)
for o in ms: c = cen(o) - mid; o.location = Vector((c.x * 2.2, c.y * 0.7, c.z * 1.0))
bpy.context.view_layer.update()
shot(out + "/explode.png", (1, -0.45, 0.35), 1600, 1100, 3.0, mid)
cols = 8; cell = 1.0; ms.sort(key=lambda o: o.name)
for k, o in enumerate(ms):
    s = 0.85 / size(o); o.scale = (s, s, s); c = cen(o) * s
    o.location = Vector((0, (k % cols) * cell, -(k // cols) * cell)) - c
rows = math.ceil(len(ms) / cols)
shot(out + "/parts.png", (1, -0.35, 0.3), cols * 220, rows * 220, cols * cell * 1.05, Vector((0, (cols - 1) / 2, -(rows - 1) / 2)))
print("ORDER", [o.name for o in ms])
