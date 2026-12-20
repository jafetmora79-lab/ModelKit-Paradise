"""Compact module-state renders (Blender Workbench): blender -b -P render_states.py -- <glb> <kitdata.json> <out.png> <state> [title]
state: 'final' (all parts, coloured by module) | 'unit:<Module>' (that module alone, as it is built on its pad: the stand-alone unit)
| 'installed:<Module>' (model installed before that module, in grey, plus the module in colour: the moment the player attaches it)"""
import sys, os, json, re, math, colorsys
import bpy
from mathutils import Vector
glb, kdp, out, state = sys.argv[sys.argv.index("--") + 1:][:4]
kd = json.load(open(kdp)); mod = kd["modules"]
bpy.ops.wm.read_factory_settings(use_empty=True); bpy.ops.import_scene.gltf(filepath=glb)
objs = {}
for o in bpy.data.objects:
    if o.type == 'MESH':
        nm = re.sub(r"\.\d+$", "", o.name)
        if nm in mod: objs[nm] = o
order = ["Chassis"] + [m for m in kd["assembly_order"] if m != "Chassis"]
cols = {m: colorsys.hsv_to_rgb(i / max(1, len(order)), 0.75, 0.95) for i, m in enumerate(order)}
kind, _, arg = state.partition(":")
if kind in ("unit", "parts"): show = {n for n in objs if mod[n] == arg}
elif kind == "installed":
    inst = set(order[:order.index(arg)]); show = {n for n in objs if mod[n] in inst or mod[n] == arg}
else: show = set(objs)
for n, o in objs.items():
    o.hide_render = n not in show; o.hide_viewport = n not in show
    mat = bpy.data.materials.new(n); mat.diffuse_color = (*cols[mod[n]], 1) if (kind != "installed" or mod[n] == arg) else (0.62, 0.62, 0.62, 1)
    o.data.materials.clear(); o.data.materials.append(mat)
if kind == "parts":      # exploded: every component its own colour, pushed 70% away from the module centre
    cs = {n: sum((objs[n].matrix_world @ Vector(c) for c in objs[n].bound_box), Vector()) / 8 for n in show}; mc = sum(cs.values(), Vector()) / len(cs)
    for i, n in enumerate(sorted(show)):
        objs[n].location += (cs[n] - mc) * 0.7; objs[n].data.materials[0].diffuse_color = (*colorsys.hsv_to_rgb(i / max(1, len(show)), 0.8, 0.95), 1)
vs = [o.matrix_world @ Vector(c) for n in show for o in [objs[n]] for c in o.bound_box]
lo = Vector((min(v.x for v in vs), min(v.y for v in vs), min(v.z for v in vs))); hi = Vector((max(v.x for v in vs), max(v.y for v in vs), max(v.z for v in vs)))
all_ = [o.matrix_world @ Vector(c) for o in objs.values() for c in o.bound_box]
alo = Vector((min(v.x for v in all_), min(v.y for v in all_), min(v.z for v in all_))); ahi = Vector((max(v.x for v in all_), max(v.y for v in all_), max(v.z for v in all_)))
ctr = (alo + ahi) / 2; size = max((ahi - alo)) * 1.15      # same framing for every state so before/after compare
cam = bpy.data.cameras.new("c"); cam.type = 'ORTHO'; cam.ortho_scale = size
co = bpy.data.objects.new("c", cam); bpy.context.scene.collection.objects.link(co); bpy.context.scene.camera = co
d = Vector((1.0, -1.0, 1.15)).normalized()
if os.environ.get('OUTSIDE_OF'):      # view a module from outside the model (so a left and a right limb are seen as mirror images)
    mm = [n for n in objs if mod[n] == os.environ['OUTSIDE_OF']]; mcx = sum((objs[n].matrix_world @ Vector(c) for n in mm for c in objs[n].bound_box), Vector()) / (8 * len(mm)); out_ = mcx - ctr
    d = Vector((0.0, 1.0 if out_.y > 0 else -1.0, 0.0)) + Vector((0.25, 0, 0.45)); d = d.normalized()           # glTF import is Z-up in Blender; 3/4 view from the front-left and above
co.location = ctr + d * size * 3; co.rotation_euler = (-d).to_track_quat('-Z', 'Y').to_euler()
sc = bpy.context.scene; sc.render.engine = 'BLENDER_WORKBENCH'; sc.render.resolution_x = 560; sc.render.resolution_y = 420
sc.display.shading.light = 'STUDIO'; sc.display.shading.color_type = 'MATERIAL'; sc.world = bpy.data.worlds.new("w"); sc.world.color = (0.92, 0.93, 0.95)
sc.render.filepath = out; bpy.ops.render.render(write_still=True); print("RENDERED", out, len(show))
