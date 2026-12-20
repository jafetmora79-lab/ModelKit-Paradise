"""blender -b arm_pieces.blend -P finalize.py -- <out.blend> : add the untouched master arm (reference, hidden by default) and transfer the original custom normals onto every untouched exterior loop of each piece."""
import sys, os
HERE = os.path.dirname(os.path.abspath(__file__)); sys.path.insert(0, os.path.join(HERE, "..")); sys.path.insert(0, HERE)
import bpy, numpy as np
import mlib as M, limb as LB
out = sys.argv[sys.argv.index("--") + 1]
pieces = [o for o in bpy.data.objects if o.type == 'MESH']
for o in pieces: o["piece"] = 1
before = set(bpy.data.objects); bpy.ops.import_scene.gltf(filepath=os.path.join(M.REPO, "source", "meshy", "nf05_eclipse.glb"))
new = [x for x in bpy.data.objects if x not in before and x.type == 'MESH']; master = new[0]
if len(new) > 1:
    bpy.ops.object.select_all(action='DESELECT')
    for x in new: x.select_set(True)
    bpy.context.view_layer.objects.active = master; bpy.ops.object.join()
master.data.transform(master.matrix_world); master.matrix_world.identity(); master.name = "ORIGINAL_MASTER_ARM"
if LB.MIRROR:
    from mathutils import Matrix
    master.data.transform(Matrix.Scale(-1, 4, (1, 0, 0))); master.data.flip_normals()
arm = set(int(i) for i in np.load(LB.DIR + "/classes.npz")["arm"]); me = master.data
vg = master.vertex_groups.new(name="armv"); vi = set()
for p in me.polygons:
    if p.index in arm: vi.update(p.vertices)
vg.add(list(vi), 1.0, 'REPLACE'); md = master.modifiers.new("m", 'MASK'); md.vertex_group = "armv"
bpy.context.view_layer.objects.active = master; bpy.ops.object.modifier_apply(modifier="m")
alb = bpy.data.images.get("alb"); 
for o in pieces:
    me2 = o.data; ext = set()
    if not any(p.material_index == 0 for p in me2.polygons): continue
    for p in me2.polygons:
        if p.material_index == 0: ext.update(p.vertices)
    g = o.vertex_groups.new(name="ext"); g.add(list(ext), 1.0, 'REPLACE')
    m = o.modifiers.new("dt", 'DATA_TRANSFER'); m.object = master; m.use_loop_data = True; m.data_types_loops = {'CUSTOM_NORMAL'}; m.loop_mapping = 'POLYINTERP_NEAREST'; m.vertex_group = "ext"; m.mix_factor = 1.0
    bpy.context.view_layer.objects.active = o
    try: bpy.ops.object.modifier_apply(modifier="dt")
    except Exception as e: print("DT FAIL", o.name, e)
# reference material
for p in master.data.polygons: p.use_smooth = True
if not master.data.materials:
    master.data.materials.append(bpy.data.materials["kit"])
master.hide_render = True; master.hide_viewport = True
bpy.ops.wm.save_as_mainfile(filepath=os.path.abspath(out)); print("FINALIZED", len(pieces), "master faces", len(master.data.polygons), "custom normals on pieces", [o.data.has_custom_normals for o in pieces])
