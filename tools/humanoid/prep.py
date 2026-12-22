"""Reduce an untouched Meshy master to the gameplay triangle count (same method as tools/dragon/prep.py).
  blender -b --factory-startup -P tools/humanoid/prep.py -- KEY MASTER.glb TARGET_TRIS      -> source/KEY/low.blend"""
import bpy, bmesh, os, sys
key, master_path, TARGET = sys.argv[sys.argv.index("--") + 1:][0], sys.argv[sys.argv.index("--") + 2], int(sys.argv[sys.argv.index("--") + 3])
bpy.ops.wm.read_factory_settings(use_empty=True)
bpy.ops.import_scene.gltf(filepath=os.path.abspath(master_path))
meshes = [o for o in bpy.context.scene.objects if o.type == "MESH"]
for o in meshes: o.data.transform(o.matrix_world); o.matrix_world.identity(); o.parent = None
if len(meshes) > 1:
    bpy.ops.object.select_all(action="DESELECT")
    for o in meshes: o.select_set(True)
    bpy.context.view_layer.objects.active = meshes[0]; bpy.ops.object.join()
ob = bpy.context.view_layer.objects.active if len(meshes) > 1 else meshes[0]
def weld(me, dist):
    bm = bmesh.new(); bm.from_mesh(me); bmesh.ops.remove_doubles(bm, verts=bm.verts, dist=dist); bm.to_mesh(me); bm.free()
def report(me, label):
    bm = bmesh.new(); bm.from_mesh(me)
    print("INFO", label, "faces", len(bm.faces), "open", sum(1 for e in bm.edges if len(e.link_faces) == 1),
          "nonmanifold", sum(1 for e in bm.edges if len(e.link_faces) > 2), "volume", bm.calc_volume()); bm.free()
weld(ob.data, 1e-6); report(ob.data, "master")
master = ob.copy(); master.data = ob.data.copy(); bpy.context.scene.collection.objects.link(master)
if len(ob.data.polygons) > TARGET:
    m = ob.modifiers.new("d", "DECIMATE"); m.ratio = TARGET / len(ob.data.polygons); m.use_collapse_triangulate = True
    me = bpy.data.meshes.new_from_object(ob.evaluated_get(bpy.context.evaluated_depsgraph_get()))
    ob.modifiers.remove(m); ob.data = me
report(ob.data, "reduced")
bpy.context.view_layer.objects.active = ob; ob.select_set(True)
for p in ob.data.polygons: p.use_smooth = True
m = ob.modifiers.new("n", "DATA_TRANSFER"); m.object = master; m.use_loop_data = True
m.data_types_loops = {"CUSTOM_NORMAL"}; m.loop_mapping = "POLYINTERP_NEAREST"
bpy.ops.object.modifier_apply(modifier="n")
print("INFO uv", [u.name for u in ob.data.uv_layers], "custom normals", ob.data.has_custom_normals, "materials", len(ob.data.materials), [m.name for m in ob.data.materials])
ob.name = key
for o in list(bpy.context.scene.objects):
    if o is not ob: bpy.data.objects.remove(o)
os.makedirs("source/" + key, exist_ok=True)
bpy.ops.wm.save_as_mainfile(filepath=os.path.abspath("source/%s/low.blend" % key), compress=True)
