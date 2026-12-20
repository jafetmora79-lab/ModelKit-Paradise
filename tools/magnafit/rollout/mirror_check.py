"""How mirror-symmetric are the L/R limb modules of an installed kit? blender -b -P mirror_check.py -- <kit>
Reflects each left module across the model's symmetry plane and measures the surface distance to the right module (area-sampled points, mean and 95th percentile, as % of the model diagonal)."""
import sys, os, re, json
import bpy, numpy as np
from mathutils import Vector, kdtree
kit = sys.argv[sys.argv.index("--") + 1]
REPO = os.path.abspath(os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "..", ".."))
kd = json.loads(open(os.path.join(REPO, "scripts", kit + "_kitdata.gd")).read().split('"""')[1])
bpy.ops.wm.read_factory_settings(use_empty=True); bpy.ops.import_scene.gltf(filepath=os.path.join(REPO, "assets", "kits", kit, kit + "_blockout.glb"))
rng = np.random.default_rng(3); pts = {}; allp = []
for o in bpy.data.objects:
    nm = re.sub(r"\.\d+$", "", o.name)
    if o.type != 'MESH' or nm not in kd["modules"]: continue
    me = o.data; me.calc_loop_triangles(); v = np.array([(o.matrix_world @ x.co)[:] for x in me.vertices]); tri = np.array([t.vertices[:] for t in me.loop_triangles])
    a, b, c = v[tri[:, 0]], v[tri[:, 1]], v[tri[:, 2]]; ar = 0.5 * np.linalg.norm(np.cross(b - a, c - a), axis=1); k = 1500
    idx = rng.choice(len(tri), size=k, p=ar / ar.sum()); r1 = np.sqrt(rng.random(k)); r2 = rng.random(k)
    P = (1 - r1)[:, None] * a[idx] + (r1 * (1 - r2))[:, None] * b[idx] + (r1 * r2)[:, None] * c[idx]
    m = kd["modules"][nm]; pts.setdefault(m, []).append((P, ar.sum())); allp.append(v)
allv = np.vstack(allp); D = float(np.linalg.norm(allv.max(0) - allv.min(0)))
mods = {m: np.vstack([p for p, _ in v]) for m, v in pts.items()}
Ls = [m for m in mods if m.endswith(" L") and m[:-1] + "R" in mods]
cl = np.mean([mods[m].mean(0) for m in Ls], 0) - np.mean([mods[m[:-1] + "R"].mean(0) for m in Ls], 0); ax = int(np.abs(cl).argmax())
mid = (allv[:, ax].max() + allv[:, ax].min()) / 2
for m in Ls:
    L, R = mods[m].copy(), mods[m[:-1] + "R"]; L[:, ax] = 2 * mid - L[:, ax]
    def d(A, B):
        t = kdtree.KDTree(len(B))
        for i, p in enumerate(B): t.insert(Vector(p), i)
        t.balance(); return np.array([t.find(Vector(p))[2] for p in A])
    dd = np.concatenate([d(L, R), d(R, L)])
    print("MIRROR", kit, m, "parts L/R", len(pts[m]), len(pts[m[:-1] + "R"]), "mean %.2f%% p95 %.2f%% of D" % (100 * dd.mean() / D, 100 * np.percentile(dd, 95) / D))
