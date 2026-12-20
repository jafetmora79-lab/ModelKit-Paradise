"""Plate labels per arm face (index into classes.npz['arm']): colour class (not dark), geodesic blur, connected comps, split by colour. Returns array of str ('' = core)."""
import numpy as np, os, sys
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__))); import limb as LB
from scipy.sparse import coo_matrix
from scipy.sparse.csgraph import connected_components
CUTS = LB.CUTS
def plate_labels():
    d = np.load("build/fused/eclipse/mesh.npz"); c = np.load(LB.DIR + "/classes.npz"); s = np.load(LB.DIR + "/s.npy")
    arm = c["arm"]; cls = c["cls"]; names = [str(x) for x in c["names"]]; area = d["area"][arm]; n = len(arm)
    idx = -np.ones(len(d["cen"]), int); idx[arm] = np.arange(n); fa, fb = d["fa"], d["fb"]; m = (idx[fa] >= 0) & (idx[fb] >= 0); ia, ib = idx[fa[m]], idx[fb[m]]
    slab = np.digitize(s, CUTS); dark = np.isin(cls, [i for i, nm in enumerate(names) if nm in ("black", "grey")]) if LB.C["kind"] == "arm" else ~np.isin(cls, sorted(LB.plate_ids(names, c["centers"])))
    same = slab[ia] == slab[ib]; a2, b2 = ia[same], ib[same]
    A = coo_matrix((np.ones(len(a2) * 2), (np.r_[a2, b2], np.r_[b2, a2])), shape=(n, n)).tocsr(); deg = np.asarray(A.sum(1)).ravel() + 1e-9
    J = (~dark).astype(float)
    for _ in range(14): J = 0.5 * J + 0.5 * (A @ J) / deg
    P = J > 0.5; lab = np.array([""] * n, dtype=object)
    white = cls == names.index("white") if "white" in names else np.zeros(n, bool)
    W = white.astype(float)
    for _ in range(10): W = 0.5 * W + 0.5 * (A @ W) / deg
    for k in range(6):
        ids = np.nonzero((slab == k) & P)[0]
        if not len(ids): continue
        nc, cl = connected_components(A[ids][:, ids], directed=False); tot = area[slab == k].sum()
        for q in range(nc):
            mem = ids[cl == q]; a = area[mem].sum()
            if a < 0.06 * tot: continue
            pur = area[mem][cls[mem] == names.index("purple")].sum() / a if "purple" in names else 0
            if k == 0 and a > 0.3 * tot: lab[mem] = "SHOULDER_ARMOR"
            elif k == 1: lab[mem] = "UPPER_PURPLE" if pur > 0.5 else "UPPER_GOLD"
            elif k == 3:
                lab[mem] = np.where(W[mem] > 0.5, "FOREARM_WHITE", "FOREARM_PURPLE")
            elif k == 4: lab[mem] = "CUFF"
    lab[(slab == 4)] = "CUFF"
    return arm, slab, lab, cls
if __name__ == "__main__":
    arm, slab, lab, cls = plate_labels(); np.savez(LB.DIR + "/plate_labels.npz", arm=arm, lab=lab.astype(str)); d = np.load("build/fused/eclipse/mesh.npz"); area = d["area"][arm]
    for u in sorted(set(lab)): print(repr(u), int((lab == u).sum()), round(float(area[lab == u].sum()), 3))
