"""Review images for a cut kit: colour-coded cuts and two pulled-apart joints (peg and socket).
  blender -b --factory-startup -P tools/humanoid/review_sheets.py -- <key> <out dir>"""
import bpy, sys, json, math, os
from mathutils import Vector
key, out = sys.argv[sys.argv.index("--") + 1:][:2]; out = os.path.abspath(out); os.makedirs(out, exist_ok=True)
R = json.load(open("source/%s/report.json" % key))
def setup(w=1000, h=1000):
    SC = bpy.context.scene; SC.render.engine = "BLENDER_EEVEE"; SC.render.resolution_x = w; SC.render.resolution_y = h; SC.view_settings.view_transform = "Standard"
    wd = bpy.data.worlds.new("w"); SC.world = wd; wd.use_nodes = True; wd.node_tree.nodes["Background"].inputs[0].default_value = (0.3, 0.33, 0.4, 1)
    for loc, e in (((-1, -1.5, 1.2), 3.0), ((1.5, 1, 0.6), 1.5), ((0, -1, -1), 1.0)):
        l = bpy.data.lights.new("s", "SUN"); l.energy = e; o = bpy.data.objects.new("s", l); SC.collection.objects.link(o); o.rotation_euler = (-Vector(loc)).to_track_quat("-Z", "Y").to_euler()
    cam = bpy.data.objects.new("c", bpy.data.cameras.new("c")); SC.collection.objects.link(cam); SC.camera = cam; cam.data.type = "ORTHO"; cam.data.clip_end = 50
    return SC, cam
def shoot(SC, cam, c, d, scale, path):
    cam.data.ortho_scale = scale; cam.location = c + Vector(d).normalized() * 4; cam.rotation_euler = (c - cam.location).to_track_quat("-Z", "Y").to_euler()
    SC.render.filepath = path; bpy.ops.render.render(write_still=True)
# 1. coloured cuts
bpy.ops.wm.open_mainfile(filepath=os.path.abspath("source/%s/colored.blend" % key)); SC, cam = setup()
for o in bpy.data.objects:
    if o.type == "MESH" and o.name.startswith("ronin_source"): o.hide_render = True
for v, d in (("front", (0, -1, 0)), ("back", (0, 1, 0)), ("q1", (0.7, -0.7, 0.3))): shoot(SC, cam, Vector((0, 0, 0.28)), d, 2.2, "%s/cuts_%s.png" % (out, v))
# 2. two pulled-apart joints (largest contact first, a leg or arm joint and a torso joint)
J = sorted([j for j in R["joints"] if not j["peg"].get("virtual")], key=lambda j: -j["contact_area"])
picks = []
for j in J:
    if len(picks) < 3 and all(j["child"] != p["child"] and j["parent"] != p["parent"] for p in picks) and j["contact_area"] > 0.01: picks.append(j)
for i, j in enumerate(picks):
    bpy.ops.wm.open_mainfile(filepath=os.path.abspath("source/%s/parts.blend" % key)); SC, cam = setup()
    ch, pa = bpy.data.objects[j["child"]], bpy.data.objects[j["parent"]]
    for o in bpy.data.objects:
        if o.type == "MESH" and o not in (ch, pa): o.hide_render = True
    ax = Vector(j["peg"]["axis"]).normalized(); pt = Vector(j["peg"]["point"]); ch.location += ax * -0.0 + (-ax) * 0.0
    ch.location = ch.location + ax * 0.0
    # the peg points from the child into the parent: pull the child back along the axis
    ch.location += -ax * 0.18; bpy.context.view_layer.update()
    side = ax.cross(Vector((0, 0, 1))); side = side if side.length > 0.2 else Vector((1, 0, 0))
    shoot(SC, cam, pt + ax * -0.07, side + Vector((0, 0, 0.25)), 0.55, "%s/joint_%d_%s_%s.png" % (out, i + 1, j["child"], j["parent"]))
print("REVIEW DONE", [(j["child"], j["parent"]) for j in picks])
