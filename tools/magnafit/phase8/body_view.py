"""blender -b -P body_view.py -- <outdir> : textured master per label group (front/side), for planning the full-body split. Read only."""
import sys, os
HERE = os.path.dirname(os.path.abspath(__file__)); sys.path.insert(0, os.path.join(HERE, "..")); sys.path.insert(0, HERE)
import bpy, bmesh, numpy as np
import mlib as M, p8lib as L
out = sys.argv[sys.argv.index("--") + 1]; os.makedirs(out, exist_ok=True)
mo = M.load_master("nf05_eclipse"); lab = np.load("build/fused/eclipse/labels.npy"); me = mo.data
sc = L.setup(700)
groups = {"torso": [2], "head": [3], "legL": [4], "legR": [5], "full": [0, 1, 2, 3, 4, 5]}
for g, ids in groups.items():
    bm = bmesh.new(); bm.from_mesh(me); bm.faces.ensure_lookup_table()
    bmesh.ops.delete(bm, geom=[f for f in bm.faces if lab[f.index] not in ids], context='FACES')
    o = L.make_obj(bm, g); bm.free()
    for v in ("front", "back", "outer"):
        L.shoot([o], f"{out}/{g}_{v}.png", L.VIEWS[v], up=(0, 0, 1))
    for ob in [o]: ob.hide_render = True
print("BODYVIEW")
