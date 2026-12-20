"""blender -b build/cuts/full/eclipse_cuts.blend -P render_full.py -- <outdir> : normals from the master, graphite flat caps, then assembled / original / diff / exploded / loose-piece renders and the GLB export."""
import sys, os, json
HERE = os.path.dirname(os.path.abspath(__file__)); sys.path.insert(0, HERE); sys.path.insert(0, os.path.join(HERE, "..")); sys.path.insert(0, os.path.join(HERE, "..", "phase8"))
import bpy, numpy as np
import model as MD, mlib as M, p8lib as L
from mathutils import Vector
out = sys.argv[sys.argv.index("--") + 1]; os.makedirs(out, exist_ok=True)
rep = json.load(open(os.path.join(os.path.dirname(os.path.abspath(bpy.data.filepath)), "report.json"))); order = rep["order"]
pieces = [bpy.data.objects[n] for n in order]
_before = set(bpy.data.objects); bpy.ops.import_scene.gltf(filepath=os.path.join(M.REPO, "source", "meshy", MD.GLB + ".glb"))
new = [x for x in bpy.data.objects if x.type == 'MESH' and x not in _before]; master = new[0]
if len(new) > 1:
    bpy.ops.object.select_all(action='DESELECT')
    for x in new: x.select_set(True)
    bpy.context.view_layer.objects.active = master; bpy.ops.object.join()
master.data.transform(master.matrix_world); master.matrix_world.identity(); master.name = "ORIGINAL"
for p in master.data.polygons: p.use_smooth = True
for o in pieces:
    for p in o.data.polygons:
        if p.material_index == 1: p.material_index = 2; p.use_smooth = False    # cut surfaces: flat graphite
    ext = {v for p in o.data.polygons if p.material_index == 0 for v in p.vertices}
    g = o.vertex_groups.new(name="ext"); g.add(list(ext), 1.0, 'REPLACE')
    m = o.modifiers.new("dt", 'DATA_TRANSFER'); m.object = master; m.use_loop_data = True; m.data_types_loops = {'CUSTOM_NORMAL'}; m.loop_mapping = 'POLYINTERP_NEAREST'; m.vertex_group = "ext"
    bpy.context.view_layer.objects.active = o; bpy.ops.object.modifier_apply(modifier="dt")
bpy.context.view_layer.update()
sc = L.setup(int(os.environ.get("RES", "900"))); UP = (0, 0, 1)
lo, hi = L.bbox(pieces); C = (lo + hi) / 2; EXT = float(hi[2] - lo[2]) * 1.1
def shot(objs, name, d, **k): L.shoot(objs, f"{out}/{name}.png", d, up=UP, **k)
for v, d in (("front", (0, -1, 0)), ("back", (0, 1, 0)), ("side", (-1, 0, 0))):
    shot([master], f"1_original_{v}", d, centre=C, extent=EXT); shot(pieces, f"4_assembled_{v}", d, centre=C, extent=EXT)
bc = Vector(C)
cen = {o.name: Vector(L.bbox([o])[0] + L.bbox([o])[1]) / 2 for o in pieces}
for o in pieces:
    dv = cen[o.name] - bc; dv.y *= 2.2; dv.x *= 1.7; dv.z *= 1.35; o.location = dv - (cen[o.name] - bc)
lo2, hi2 = L.bbox(pieces); C2 = (lo2 + hi2) / 2; E2 = float(max(hi2[2] - lo2[2], hi2[0] - lo2[0])) * 1.08
for v, d in (("front", (0, -1, 0)), ("side", (-1, 0, 0))): shot(pieces, f"2_exploded_{v}", d, centre=C2, extent=E2)
for o in pieces: o.location = (0, 0, 0)
# loose pieces: one tile each (oblique, cut surfaces visible) at tile resolution
sc.render.resolution_x = sc.render.resolution_y = 420
for o in pieces:
    lo1, hi1 = L.bbox([o]); ext = float(max(hi1 - lo1)) * 1.3
    shot([o], f"3_{o.name}", (0.55, -0.7, 0.55), extent=ext)
    shot([o], f"3b_{o.name}", (-0.55, 0.7, -0.55), extent=ext)
# GLB for the review viewer (pieces keep world positions; pivot handled by the viewer)
bpy.ops.object.select_all(action='DESELECT')
for o in pieces: o.select_set(True)
bpy.ops.export_scene.gltf(filepath=os.path.abspath(f"{out}/eclipse_cuts.glb"), use_selection=True, export_normals=True, export_texcoords=True, export_materials='EXPORT', export_yup=True)
print("RENDERFULL done")
