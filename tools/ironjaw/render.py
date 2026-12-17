"""Pictures of the cut Ironjaw.  blender -b source/ironjaw/ironjaw.blend -P tools/ironjaw/render.py -- <out dir> <report.json>"""
import bpy, sys, os, json
from mathutils import Vector, Matrix
from bpy_extras.object_utils import world_to_camera_view as w2c
out, rep = sys.argv[sys.argv.index("--") + 1:][:2]; os.makedirs(out, exist_ok=True); R = json.load(open(rep))
SC = bpy.context.scene; SC.render.engine = "BLENDER_WORKBENCH"; sh = SC.display.shading; sh.light = "STUDIO"; sh.show_cavity = True
SC.world = SC.world or bpy.data.worlds.new("w"); SC.world.color = (0.3, 0.32, 0.35)
objs = {o.name: o for o in SC.collection.objects if o.type == "MESH"}
def shot(name, view, color, w=1600, h=1100, labels=None):
    sh.color_type = color; bpy.context.view_layer.update()
    pts = [o.matrix_world @ Vector(c) for o in objs.values() for c in o.bound_box]
    lo = Vector(min(p[d] for p in pts) for d in range(3)); hi = Vector(max(p[d] for p in pts) for d in range(3)); c = (lo + hi) / 2
    cam = bpy.data.cameras.new("c"); cam.type = "ORTHO"; co = bpy.data.objects.new("c", cam); SC.collection.objects.link(co); SC.camera = co
    v = Vector(view).normalized(); co.location = c + v * 20; co.rotation_euler = v.to_track_quat("Z", "Y").to_euler(); cam.clip_end = 100
    SC.render.resolution_x = w; SC.render.resolution_y = h; bpy.context.view_layer.update()
    inv = co.matrix_world.inverted(); q = [inv @ p for p in pts]
    ex = max(p.x for p in q) - min(p.x for p in q); ey = max(p.y for p in q) - min(p.y for p in q)
    cx = (max(p.x for p in q) + min(p.x for p in q)) / 2; cy = (max(p.y for p in q) + min(p.y for p in q)) / 2
    co.location += co.matrix_world.to_3x3() @ Vector((cx, cy, 0)); cam.ortho_scale = max(ex, ey * w / h) * 1.06
    SC.render.filepath = os.path.abspath(os.path.join(out, name + ".png")); bpy.ops.render.render(write_still=True)
    if labels:
        bpy.context.view_layer.update()
        L = [(t, (lambda r: (r.x * w, (1 - r.y) * h))(w2c(SC, co, Vector(p)))) for t, p in labels]
        json.dump(L, open(os.path.join(out, name + ".json"), "w"))
    bpy.data.objects.remove(co)
shot("assembled", (0.8, -0.8, 0.55), "TEXTURE")
shot("assembled_rear", (-0.7, 0.8, 0.55), "TEXTURE")
# exploded along each part's own insertion axis, accumulated down the joint tree
J = {j["child"]: j for j in R["joints"]}
def centre(o): return sum((v.co for v in o.data.vertices), Vector()) / len(o.data.vertices)
off = {}
def offset(n):
    if n in off: return off[n]
    if n not in J: off[n] = Vector(); return off[n]
    j = J[n]; d = -Vector(j["peg"]["axis"]) if j["peg"] else (centre(objs[n]) - centre(objs[j["parent"]])).normalized()
    off[n] = offset(j["parent"]) + d * (0.09 if not n.startswith("Tail") else 0.06); return off[n]
for n, o in objs.items(): o.location = offset(n)
shot("exploded", (0.75, -0.55, 0.75), "TEXTURE", 1800, 1350)
import colorsys
for i, n in enumerate(sorted(objs)): objs[n].color = colorsys.hsv_to_rgb((i * 0.381) % 1, 0.6, 0.85) + (1,)
shot("exploded_colour", (0.75, -0.55, 0.75), "OBJECT", 1800, 1350)
# all parts laid out, each turned flat, with its name
order = [p for p in R["parts"]]
groups = [["Chassis_Front", "Chassis_Rear", "Armour_Front", "Armour_Rear", "Flank_L", "Flank_R", "Head", "Jaw"], ["Cockpit", "Neck"] + ["Tail_%d" % i for i in range(1, 7)]]
for t in ("Front_L", "Front_R", "Rear_L", "Rear_R"): pass
groups += [["%s_%s" % (t, p) for t in ("Front_L", "Front_R") for p in ("Hip", "Upper", "Lower", "Foot")], ["%s_%s" % (t, p) for t in ("Rear_L", "Rear_R") for p in ("Hip", "Upper", "Lower", "Foot")]]
labels = []
for r, row in enumerate(groups):
    for c, n in enumerate(row):
        o = objs[n]; o.location = Vector(); o.location = Vector((c * 0.5, -r * 0.52, 0)) - centre(o)
        labels.append((n, (c * 0.5, -r * 0.52 - 0.24, 0)))
shot("parts", (0.25, -0.45, 1), "TEXTURE", 2000, 1150, labels)
