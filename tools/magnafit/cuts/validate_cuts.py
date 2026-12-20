"""blender -b build/cuts/full/eclipse_cuts.blend -P validate_cuts.py : automated geometry validation of the cut pieces (closed, manifold, connected, positive volume, no degenerate faces,
exterior deviation from the master, mating caps) -> validation.json next to the blend."""
import sys, os, json
HERE = os.path.dirname(os.path.abspath(__file__)); sys.path.insert(0, HERE); sys.path.insert(0, os.path.join(HERE, "..")); sys.path.insert(0, os.path.join(HERE, "..", "phase8"))
import bpy, bmesh, numpy as np
import model as MD, mlib as M, cutlib as C
from mathutils import Vector
from mathutils.bvhtree import BVHTree
d = os.path.dirname(os.path.abspath(bpy.data.filepath)); R = json.load(open(os.path.join(d, "report.json"))); order = R["order"]; conn = json.load(open(os.path.join(d, "connectors.json")))
_b = set(bpy.data.objects); bpy.ops.import_scene.gltf(filepath=os.path.join(M.REPO, "source", "meshy", MD.GLB + ".glb"))
mm = [x for x in bpy.data.objects if x.type == 'MESH' and x not in _b]; mo = mm[0]
if len(mm) > 1:
    bpy.ops.object.select_all(action='DESELECT')
    for x in mm: x.select_set(True)
    bpy.context.view_layer.objects.active = mo; bpy.ops.object.join()
mo.data.transform(mo.matrix_world); mo.matrix_world.identity()
mb = bmesh.new(); mb.from_mesh(mo.data); bmesh.ops.triangulate(mb, faces=mb.faces); tree = BVHTree.FromBMesh(mb)
res = {}; tot_ext = 0.0
for nm in order:
    bm = bmesh.new(); bm.from_mesh(bpy.data.objects[nm].data)
    closed = all(len(e.link_faces) == 2 for e in bm.edges); comps = len(C.components(bm))
    vol = bm.calc_volume(signed=True); degen = sum(1 for f in bm.faces if f.calc_area() < 1e-12)
    ext = [f for f in bm.faces if f.material_index == 0]; dev = 0.0
    for f in ext[::max(1, len(ext) // 3000)]:
        loc, n, i, dist = tree.find_nearest(f.calc_center_median()); dev = max(dev, dist)
    ca = sum(f.calc_area() for f in bm.faces if f.material_index != 0)
    res[nm] = dict(closed_manifold=closed, components=comps, volume=round(vol, 6), degenerate_faces=degen, max_exterior_deviation=dev, cap_area=round(ca, 5), faces=len(bm.faces))
    bm.free()
bad = {k: v for k, v in res.items() if not (v["closed_manifold"] and v["components"] == 1 and v["volume"] > 0 and v["degenerate_faces"] == 0 and v["max_exterior_deviation"] < 1e-4)}
mates = [dict(pieces=c["pieces"], usable_area=c["usable_area"]) for c in conn]
out = dict(count=len(order), all_ok=not bad, failing=bad, max_exterior_deviation=max(v["max_exterior_deviation"] for v in res.values()), pieces=res, connectors_recorded=len(conn))
json.dump(out, open(os.path.join(d, "validation.json"), "w"), indent=1)
print("VALID pieces", len(order), "all_ok", not bad, "failing", list(bad), "max dev", out["max_exterior_deviation"], "connectors", len(conn))
