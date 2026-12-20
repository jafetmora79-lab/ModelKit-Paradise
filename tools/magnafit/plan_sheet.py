import sys, json, os
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import mlib as M, math
a = sys.argv[sys.argv.index("--")+1:]
name, out = a[0], a[1]
o = M.load_master(name); isl = M.welded_islands(o)
M.paint_by_group(o, isl)
stats = json.load(open(out + ".json")) if os.path.exists(out + ".json") else None
res = 900
import bpy
views = [("side_left", math.radians(90), math.radians(8)), ("front", math.radians(0), math.radians(8)), ("top", math.radians(90), math.radians(80))]
meta = {}
for vn, az, el in views:
    cam = M.render_png(out + "_%s.png" % vn, (0, 0, 0), 1.05, az, el, res)
    cs = [s for s in [M.island_stats(o, f) for f in isl[:60]]]
    pts = [c["centroid"] for c in cs]
    meta[vn] = M.project(cam, pts, res)
json.dump(meta, open(out + "_labels.json", "w"))
print("ok")
