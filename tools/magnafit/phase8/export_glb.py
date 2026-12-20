"""blender -b arm_cf.blend -P export_glb.py -- <out dir> : build/ only, never assets/.
Writes arm_new.glb (10 pieces) and arm_orig.glb (untouched master arm), rotated so the arm hangs shoulder-up (Godot +Y up)."""
import bpy, os, sys
from mathutils import Vector, Matrix
out = sys.argv[sys.argv.index("--") + 1]; os.makedirs(out, exist_ok=True)
AX = Vector((0.30, -0.10, -0.67)).normalized()
R = AX.rotation_difference(Vector((0, 0, -1))).to_matrix().to_4x4()
m = bpy.data.objects["ORIGINAL_MASTER_ARM"]; m.hide_viewport = False; m.hide_render = False
m.data.materials.clear(); m.data.materials.append(bpy.data.materials["kit"])
pieces = [o for o in bpy.data.objects if o.type == 'MESH' and o is not m]
for o in pieces + [m]:
    o.data.transform(R @ o.matrix_world); o.matrix_world = Matrix.Identity(4); o.hide_viewport = False
for sel, name in ((pieces, "arm_new.glb"), ([m], "arm_orig.glb")):
    bpy.ops.object.select_all(action='DESELECT')
    for o in sel: o.select_set(True)
    bpy.context.view_layer.objects.active = sel[0]
    bpy.ops.export_scene.gltf(filepath=os.path.join(out, name), export_format='GLB', use_selection=True, export_apply=True)
print("EXPORTED")
