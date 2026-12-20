import sys, os, json
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import mlib as M, bmesh, numpy as np
ids = [int(x) for x in sys.argv[sys.argv.index("--")+1:]]
o = M.load_master("lion"); isl = M.welded_islands(o)
for i in ids:
    ob = M.extract(o, isl[i], "t%d" % i)
    bm = bmesh.new(); bm.from_mesh(ob.data)
    nm = [e for e in bm.edges if not e.is_manifold and not e.is_boundary]
    L = M.boundary_loops(bm)
    print("shell", i, "faces", len(bm.faces), "nm_edges", len(nm), "loops", len(L))
    allp = np.array([v.co[:] for v in bm.verts]); diag = np.linalg.norm(allp.max(0)-allp.min(0))
    for pts, closed in L:
        P = np.array([p[:] for p in pts]); c = P.mean(0)
        u, s, vt = np.linalg.svd(P - c); n = vt[2]
        rms = float(np.sqrt(np.mean(((P-c)@n)**2)))
        size = float(np.linalg.norm(P.max(0)-P.min(0)))
        print("  loop n=%d closed=%s size=%.4f (%.0f%% of part) planar_rms=%.5f (%.1f%% of size) centre=%s" % (len(pts), closed, size, 100*size/diag, rms, 100*rms/max(size,1e-9), np.round(c, 3).tolist()))
