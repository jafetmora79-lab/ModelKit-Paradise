import sys, json, os, math
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import mlib as M, bpy
a = sys.argv[sys.argv.index("--")+1:]
name, outdir = a[0], a[1]
o = M.load_master(name); isl = M.welded_islands(o)
M.paint_by_group(o, isl)
cs = [M.island_stats(o, f)["centroid"] for f in isl]
import bmesh
keep_left = os.environ.get("LEFT", "1") == "1"
if keep_left:
    drop = [fi for f, c in zip(isl, cs) if c[1] < 0.004 and not (abs(c[1]) < 0.004) for fi in f]
    bm = bmesh.new(); bm.from_mesh(o.data); bm.faces.ensure_lookup_table()
    bmesh.ops.delete(bm, geom=[bm.faces[i] for i in drop], context='FACES'); bm.to_mesh(o.data); bm.free()
    cs = [c if c[1] >= 0.004 or abs(c[1]) < 0.004 else (0, 99, 0) for c in cs]
R = {"head": ((-.33, 0, .1), .40), "knee": ((-.22, .12, -.11), .26), "paw": ((-.30, .13, -.19), .17)}
res = 600; meta = {}
for rn, (c, sz) in R.items():
    for vn, az, el in [("a", math.radians(90), math.radians(10)), ("b", math.radians(150), math.radians(25))]:
        cam = M.render_png(os.path.join(outdir, "z_%s_%s.png" % (rn, vn)), c, sz, az, el, res)
        meta["%s_%s" % (rn, vn)] = M.project(cam, cs, res)
json.dump(meta, open(os.path.join(outdir, "z_labels.json"), "w"))
