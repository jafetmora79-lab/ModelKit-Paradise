"""blender -b arm_pieces.blend -P render_pieces.py -- <outdir> [explode]  : renders each piece in 4 views plus the assembled arm."""
import sys, os
HERE = os.path.dirname(os.path.abspath(__file__)); sys.path.insert(0, HERE)
import bpy, numpy as np, p8lib as L
from mathutils import Vector
out = sys.argv[sys.argv.index("--") + 1]; os.makedirs(out, exist_ok=True); res = int(os.environ.get("RES", 560))
sc = L.setup(res); objs = [o for o in bpy.data.objects if o.type == 'MESH']
for o in objs:
    for p in o.data.polygons: p.use_smooth = True
only = os.environ.get("VIEWS", "front,back,outer,inner").split(",")
for o in objs:
    for v in only: L.shoot([o], f"{out}/{o.name}_{v}.png", L.VIEWS[v])
for v in only: L.shoot(objs, f"{out}/ALL_{v}.png", L.VIEWS[v])
print("RENDERED", len(objs))
