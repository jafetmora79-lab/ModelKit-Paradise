"""Colour-code the parts of a cut.blend (one flat colour each, mirrored pairs alike but alternating by tree order) -> source/<key>/colored.blend
  blender -b --factory-startup -P tools/humanoid/colorcuts.py -- <key>"""
import bpy, sys, colorsys, random
key = sys.argv[sys.argv.index("--") + 1]
bpy.ops.wm.open_mainfile(filepath="source/%s/cut.blend" % key)
objs = sorted([o for o in bpy.data.objects if o.type == "MESH"], key=lambda o: o.name)
random.seed(7)
for i, o in enumerate(objs):
    h = (i * 0.618034) % 1.0; c = colorsys.hsv_to_rgb(h, 0.65, 0.95 if i % 2 else 0.75)
    m = bpy.data.materials.new("c%d" % i); m.use_nodes = True; m.node_tree.nodes["Principled BSDF"].inputs["Base Color"].default_value = (*c, 1)
    o.data.materials.clear(); o.data.materials.append(m)
bpy.ops.wm.save_as_mainfile(filepath="source/%s/colored.blend" % key)
print("COLORED", len(objs))
