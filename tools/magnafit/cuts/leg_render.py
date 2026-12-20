"""blender -b build/cuts/leg_cuts_raw.blend -P leg_render.py -- <outdir> : transfer the master's shading normals onto the cut pieces, then render original / exploded / cut surfaces / reassembled."""
import sys, os
HERE = os.path.dirname(os.path.abspath(__file__)); sys.path.insert(0, os.path.join(HERE, "..")); sys.path.insert(0, os.path.join(HERE, "..", "phase8"))
import bpy, numpy as np
import mlib as M, p8lib as L
from mathutils import Vector
out = sys.argv[sys.argv.index("--") + 1]; os.makedirs(out, exist_ok=True)
AX = Vector((0.131, 0.065, -0.989)).normalized()
pieces = [o for o in bpy.data.objects if o.name.startswith("Leg_L_")]; pieces.sort(key=lambda o: o.name)
bpy.data.objects.remove(bpy.data.objects["ORIG_LEG"])
# untouched master leg with its own shading normals as the reference
_before = set(bpy.data.objects); bpy.ops.import_scene.gltf(filepath=os.path.join(M.REPO, "source", "meshy", "nf05_eclipse.glb"))
pre = set(bpy.data.objects)
bpy.ops.object.select_all(action='DESELECT')
new = [x for x in bpy.data.objects if x.type == 'MESH' and x not in _before]; print('LEGRENDER new objects', [(x.name, len(x.data.polygons)) for x in new]); master = new[0]
if len(new) > 1:
    bpy.ops.object.select_all(action='DESELECT')
    for x in new: x.select_set(True)
    bpy.context.view_layer.objects.active = master; bpy.ops.object.join()
master.data.transform(master.matrix_world); master.matrix_world.identity()
lab = np.load("build/fused/eclipse/labels.npy"); me = master.data
vg = master.vertex_groups.new(name="leg"); vi = set()
for p in me.polygons:
    if lab[p.index] == 4: vi.update(p.vertices)
vg.add(list(vi), 1.0, 'REPLACE'); md = master.modifiers.new("m", 'MASK'); md.vertex_group = "leg"
bpy.context.view_layer.objects.active = master; bpy.ops.object.modifier_apply(modifier="m"); master.name = "ORIGINAL_LEG"
if not master.data.materials: master.data.materials.append(bpy.data.materials["kit"])
for p in master.data.polygons: p.use_smooth = True
# normals transfer on exterior corners only
for o in pieces:
    ext = {v for p in o.data.polygons if p.material_index == 0 for v in p.vertices}
    g = o.vertex_groups.new(name="ext"); g.add(list(ext), 1.0, 'REPLACE')
    m = o.modifiers.new("dt", 'DATA_TRANSFER'); m.object = master; m.use_loop_data = True; m.data_types_loops = {'CUSTOM_NORMAL'}; m.loop_mapping = 'POLYINTERP_NEAREST'; m.vertex_group = "ext"
    bpy.context.view_layer.objects.active = o; bpy.ops.object.modifier_apply(modifier="dt")
sc = L.setup(int(os.environ.get("RES", "720")))
UP = (0, 0, 1)
def view(objs, name, d, **k): L.shoot(objs, f"{out}/{name}.png", d, up=UP, **k)
FR, OU = (0, -1, 0), (-1, 0, 0)
# 1 original
for v, d in (("front", FR), ("outer", OU)): view([master], f"1_original_{v}", d)
# bounding for consistent framing
lo, hi = L.bbox(pieces); C = (lo + hi) / 2; EXT = float(hi[2] - lo[2]) * 1.12
# 4 reassembled
for v, d in (("front", FR), ("outer", OU)): view(pieces, f"4_assembled_{v}", d, centre=C, extent=EXT); view([master], f"4_orig_ref_{v}", d, centre=C, extent=EXT)
# 2 exploded (offset along the leg axis, hip up)
for i, o in enumerate(pieces): o.location = (-AX) * 0.12 * (len(pieces) - 1 - i)
lo2, hi2 = L.bbox(pieces); C2 = (lo2 + hi2) / 2
for v, d in (("front", FR), ("outer", OU)): view(pieces, f"2_exploded_{v}", d, centre=C2, extent=float(hi2[2] - lo2[2]) * 1.12)
for o in pieces: o.location = (0, 0, 0)
# 3 cut surfaces: each piece seen from above (upper cap) and below (lower cap), plus oblique
for o in pieces:
    lo1, hi1 = L.bbox([o]); ext = float(max(hi1 - lo1)) * 1.25
    view([o], f"3_{o.name}_top", tuple(-AX), extent=ext); view([o], f"3_{o.name}_bottom", tuple(AX), extent=ext)
    view([o], f"3_{o.name}_oblique_top", tuple(-AX * 0.7 + Vector((0, -0.7, 0))), extent=ext); view([o], f"3_{o.name}_oblique_bottom", tuple(AX * 0.7 + Vector((0, -0.7, 0))), extent=ext)
print("LEGRENDER done")
