"""python arm_profile.py : geodesic parameter of the left arm from its root, perimeter profile and colour composition per slice"""
import numpy as np
from scipy.sparse import coo_matrix
from scipy.sparse.csgraph import dijkstra
z = np.load("build/p8/master.npz"); d = np.load("build/fused/eclipse/mesh.npz"); c = np.load("build/p8/classes.npz")
lab = z["lab"]; arm = c["arm"]; cls = c["cls"]; names = c["names"]; n = len(arm)
idx = -np.ones(len(lab), int); idx[arm] = np.arange(n); fa, fb, el = d["fa"], d["fb"], d["el"]
m = (idx[fa] >= 0) & (idx[fb] >= 0); ia, ib, w = idx[fa[m]], idx[fb[m]], el[m]
cen = d["cen"][arm]; area = d["area"][arm]
# root faces: arm faces that touch a non-arm face
touch = np.zeros(n, bool); mm = (idx[fa] >= 0) ^ (idx[fb] >= 0)
for a_, b_ in zip(fa[mm], fb[mm]): touch[idx[a_] if idx[a_] >= 0 else idx[b_]] = True
dist = np.linalg.norm(cen[ia] - cen[ib], axis=1)
G = coo_matrix((np.r_[dist, dist], (np.r_[ia, ib], np.r_[ib, ia])), shape=(n, n)).tocsr()
t = dijkstra(G, indices=np.nonzero(touch)[0], min_only=True); t[~np.isfinite(t)] = t[np.isfinite(t)].max()
print("root faces", int(touch.sum()), "t max", round(float(t.max()), 3), "faces", n)
B = 40; edges = np.linspace(0, t.max() + 1e-9, B + 1); bi = np.digitize(t, edges) - 1
print("bin  t0   area_per_len  centroid(x,y,z)           class shares (percent of slice area)")
for k in range(B):
    s = bi == k
    if not s.any(): continue
    A = area[s].sum(); bw = edges[1] - edges[0]; cc = (cen[s] * area[s, None]).sum(0) / A
    sh = {names[j] + str(j): round(100 * area[s & (cls == j)].sum() / A) for j in range(len(names)) if area[s & (cls == j)].sum() / A > 0.07}
    print(f"{k:2d} {edges[k]:.2f} {A / bw:7.2f}  ({cc[0]:.2f},{cc[1]:.2f},{cc[2]:.2f})  {sh}")
np.savez("build/p8/geo.npz", t=t, touch=touch)
