"""blender -b arm_bf.blend -P export_glb.py -- <out dir> : build/ only, never assets/. Writes arm_new.glb (10 pieces) and arm_orig.glb (untouched master arm)."""
import bpy, os, sys
out = sys.argv[sys.argv.index("--") + 1]; os.makedirs(out, exist_ok=True)
m = bpy.data.objects["ORIGINAL_MASTER_ARM"]; m.hide_viewport = False; m.hide_render = False
m.data.materials.clear(); m.data.materials.append(bpy.data.materials["kit"])
pieces = [o for o in bpy.data.objects if o.type == 'MESH' and o is not m]
for sel, name in ((pieces, "arm_new.glb"), ([m], "arm_orig.glb")):
    bpy.ops.object.select_all(action='DESELECT')
    for o in sel: o.hide_viewport = False; o.select_set(True)
    bpy.context.view_layer.objects.active = sel[0]
    bpy.ops.export_scene.gltf(filepath=os.path.join(out, name), export_format='GLB', use_selection=True, export_apply=True)
print("EXPORTED")
