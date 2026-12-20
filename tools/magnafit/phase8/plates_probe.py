"""python plates_probe.py : plate components (non-dark colour classes, blurred) per slab, by face centroid. Writes build/p8/plates.npz (comp id per arm face, -1 = core)"""
import numpy as np
from scipy.sparse import coo_matrix
from scipy.sparse.csgraph import connected_components
d = np.load("build/fused/eclipse/mesh.npz"); c = np.load("build/p8/classes.npz"); s = np.load("build/p8/s.npy")
arm = c["arm"]; cls = c["cls"]; names = [str(x) for x in c["names"]]; area = d["area"][arm]; n = len(arm)
idx = -np.ones(len(d["cen"]), int); idx[arm] = np.arange(n); fa, fb = d["fa"], d["fb"]; m = (idx[fa] >= 0) & (idx[fb] >= 0); ia, ib = idx[fa[m]], idx[fb[m]]
CUTS = [0.205, 0.275, 0.36, 0.555, 0.625]; slab = np.digitize(s, CUTS)
dark = np.isin(cls, [i for i, nm in enumerate(names) if nm in ("black", "grey")])
# class 2 'grey' (0.63,0.62,0.64) is light grey armour-ish only in forearm? treat class 2 as dark mech (hand/elbow)
I = (~dark).astype(float)
same = slab[ia] == slab[ib]; ia2, ib2 = ia[same], ib[same]
A = coo_matrix((np.ones(len(ia2) * 2), (np.r_[ia2, ib2], np.r_[ib2, ia2])), shape=(n, n)).tocsr(); deg = np.asarray(A.sum(1)).ravel() + 1e-9
J = I.copy()
for _ in range(14): J = 0.5 * J + 0.5 * (A @ J) / deg
P = J > 0.5
comp = -np.ones(n, int); out = []
for k in range(6):
    ids = np.nonzero((slab == k) & P)[0]
    if not len(ids): continue
    sub = A[ids][:, ids]; nc, lab = connected_components(sub, directed=False)
    tot = area[slab == k].sum()
    for q in range(nc):
        mem = ids[lab == q]; a = area[mem].sum()
        if a > 0.05 * tot: out.append((k, int(len(mem)), round(float(a / tot), 2), {names[j] + str(j): round(float(area[mem][cls[mem] == j].sum() / a), 2) for j in range(7) if area[mem][cls[mem] == j].sum() / a > .12}))
        comp[mem] = k * 100 + q if a > 0.05 * tot else -1
for o in out: print(o)
np.savez("build/p8/plates.npz", comp=comp, slab=slab, J=J)
