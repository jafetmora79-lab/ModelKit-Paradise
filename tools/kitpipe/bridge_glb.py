"""Make every part of an already-built kit one connected piece of plastic.
  python3 -I tools/kitpipe/bridge_glb.py <kit id> [--apply] [project root]
Reads assets/kits/<id>/<id>_blockout.glb and _parts_flat.glb.  A part's surface islands are chained by contact (0.45 % of the
assembled diagonal, same rule as blueprint.py Kit.bridge).  An island that touches nothing of its part gets a printed support
stem (a real cylinder, neutral plastic texel) from its nearest point to the part's main body.  Existing vertices, UVs, normals and
the texture are not changed; nothing is moved, hidden or remeshed.  Without --apply it only reports (gap and part size)."""
import sys, os, json
import numpy as np, trimesh
from PIL import Image
from scipy.spatial import cKDTree
from scipy.sparse import coo_matrix
from scipy.sparse.csgraph import connected_components
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from blueprint import cyl_tris

kit = sys.argv[1]; apply = "--apply" in sys.argv; rest = [a for a in sys.argv[2:] if not a.startswith("--")]
proj = rest[0] if rest else os.path.normpath(os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", ".."))
d = os.path.join(proj, "assets", "kits", kit); paths = {k: os.path.join(d, f"{kit}_{k}.glb") for k in ("blockout", "parts_flat")}
scenes = {k: trimesh.load(p, force="scene") for k, p in paths.items()}
bo = scenes["blockout"]; diag = float(np.linalg.norm(bo.bounds[1] - bo.bounds[0])); tol = 0.0045 * diag
img = np.array(Image.open(os.path.join(d, f"{kit}_albedo.png")).convert("RGB")); H, W, _ = img.shape
SAMP = lambda c: np.vstack([c.vertices, c.sample(max(50, min(800, len(c.faces) * 3)))])

def islands(g):
    t = trimesh.Trimesh(g.vertices, g.faces, process=False); t.merge_vertices(digits_vertex=5); cs = t.split(only_watertight=False)
    if len(cs) < 2: return None
    pts = [SAMP(c) for c in cs]; tr = [cKDTree(p) for p in pts]; n = len(cs); r, c_ = [], []
    for i in range(n):
        for j in range(i + 1, n):
            if tr[j].query(pts[i])[0].min() <= tol: r.append(i); c_.append(j)
    k, lab = connected_components(coo_matrix((np.ones(len(r)), (r, c_)), shape=(n, n)), directed=False) if r else (n, np.arange(n))
    if k < 2: return None
    fc = [sum(len(cs[i].faces) for i in range(n) if lab[i] == q) for q in range(k)]; m = int(np.argmax(fc))
    A = np.vstack([pts[i] for i in range(n) if lab[i] == m]); ta = cKDTree(A); out = []
    for q in range(k):
        if q == m: continue
        B = np.vstack([pts[i] for i in range(n) if lab[i] == q]); dd, ii = ta.query(B); j = int(np.argmin(dd)); out.append((A[ii[j]], B[j], fc[q]))
    return out

new = {}; rows = []
for nm, g in bo.geometry.items():
    for _ in range(16):
        isl = islands(g)
        if not isl: break
        pa, pb, nf = isl[0]; v = pa - pb; L = float(np.linalg.norm(v))
        if L < 1e-9: break
        rows.append((nm, round(L, 3), nf, round(float(np.linalg.norm(g.extents)), 3)))
        if not apply: break
        u = v / L; ev, ef = cyl_tris(pb - u * 0.003 * diag * 0.7, u, 0.0035 * diag, L + 0.0042 * diag, 0.0, cap_far=True, cap_near=True)
        tri = ev[ef]; fn = np.cross(tri[:, 1] - tri[:, 0], tri[:, 2] - tri[:, 0]); fn /= (np.linalg.norm(fn, axis=1, keepdims=True) + 1e-12)
        nrm = np.zeros_like(ev)
        for kk in range(3): np.add.at(nrm, ef[:, kk], fn)
        nrm /= (np.linalg.norm(nrm, axis=1, keepdims=True) + 1e-12)
        uv = np.asarray(g.visual.uv, float); px = img[np.clip(((1 - uv[:, 1]) * (H - 1)).astype(int), 0, H - 1), np.clip((uv[:, 0] * (W - 1)).astype(int), 0, W - 1)].astype(float)
        neutral = uv[int(np.argmin(np.linalg.norm(px - np.median(px, axis=0), axis=1)))]
        vis = g.visual; mat = vis.material; n0 = len(g.vertices)
        vn = np.vstack([g.vertex_normals, nrm]); nv = np.vstack([g.vertices, ev]); nf_ = np.vstack([g.faces, ef + n0]); nuv = np.vstack([uv, np.tile(neutral, (len(ev), 1))])
        g2 = trimesh.Trimesh(nv, nf_, vertex_normals=vn, process=False); g2.visual = trimesh.visual.TextureVisuals(uv=nuv, material=mat); g2.metadata = dict(g.metadata)
        g = g2
    new[nm] = g
print(kit, "diag", round(diag, 2), "stems", len(rows)); [print("  ", r) for r in rows[:40]]
if apply:
    for k, sc in scenes.items():
        for nm in sc.geometry: sc.geometry[nm] = new[nm] if nm in new else sc.geometry[nm]
        sc.export(paths[k]); print("wrote", paths[k])
