"""List remaining open / non-manifold edges on welded copies. blender -b pilot.blend -P edge_report.py -- <outdir> part,part"""
import sys, os, json
HERE = os.path.dirname(os.path.abspath(__file__)); sys.path.insert(0, HERE)
import mlib as M, bpy, bmesh, numpy as np
out, plist = sys.argv[sys.argv.index("--")+1:][:2]; rep = {}
for n in plist.split(","):
    ob = bpy.data.objects[n]; w = M.welded_copy(ob); bm = bmesh.new(); bm.from_mesh(w.data); W = ob.matrix_world
    def info(e):
        a, b = [np.array((W @ v.co)[:]) for v in e.verts]; mat = sorted({f.material_index for f in e.link_faces})
        return dict(len=float(np.linalg.norm(a - b)), mid=[round(float(x), 4) for x in (a + b) / 2], faces=len(e.link_faces), mats=mat)
    op = [info(e) for e in bm.edges if len(e.link_faces) == 1]; nm = [info(e) for e in bm.edges if len(e.link_faces) > 2]
    rep[n] = dict(open=op, nonmanifold=nm)
    print(n, "open", len(op), "total len %.4f" % sum(x["len"] for x in op), "max %.4f" % max([x["len"] for x in op] or [0]), "mats", sorted({m for x in op for m in x["mats"]}),
          "| nonmanifold", len(nm), [(round(x["len"], 4), x["mid"], x["faces"], x["mats"]) for x in nm])
    bpy.data.objects.remove(w)
json.dump(rep, open(os.path.join(out, "edges.json"), "w"), indent=1)
