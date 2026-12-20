"""python transfer_seg.py (LIMB=arm_r|leg_r): copy the left limb's segmentation (colour classes and plate labels) onto the right limb by geometric correspondence (mirrored face centres, nearest neighbour).
The right limb keeps its own faces, UVs and texture; colours never decide the component structure."""
import os, sys, numpy as np
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__))); import limb as LB
from scipy.spatial import cKDTree
d = np.load("build/fused/eclipse/mesh.npz"); lab = np.load("build/fused/eclipse/labels.npy"); cen = d["cen"]
src = LB.C["src"]; D = LB.dir_of(src); cl = np.load(D + "/classes.npz"); pl = np.load(D + "/plate_labels.npz", allow_pickle=True)
a_l = cl["arm"]; a_r = np.nonzero(lab == LB.LABEL)[0]
tree = cKDTree(cen[a_l]); dist, nn = tree.query(LB.cen_m(cen[a_r]))
print("transfer", src, "->", LB.LIMB, "faces", len(a_r), "median dist", float(np.median(dist)), "p95", float(np.percentile(dist, 95)))
np.savez(LB.DIR + "/classes.npz", arm=a_r, cls=cl["cls"][nn], names=cl["names"], centers=cl["centers"])
np.savez(LB.DIR + "/plate_labels.npz", arm=a_r, lab=np.asarray(pl["lab"])[nn].astype(str))
