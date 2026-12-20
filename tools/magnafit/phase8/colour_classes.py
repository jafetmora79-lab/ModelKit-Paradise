"""python colour_classes.py <master.npz> <out.npz> : k-means of arm-L face colours (Lab, area weighted) -> named classes, majority-smoothed over face adjacency. Not pure per-pixel: islands are merged afterwards."""
import sys, os, numpy as np
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__))); import limb as LB
from scipy.sparse import coo_matrix
z = np.load(sys.argv[1]); d = np.load("build/fused/eclipse/mesh.npz")
lab = z["lab"]; arm = np.nonzero(lab == LB.LABEL)[0]; rgb = z["rgb"][arm]; area = d["area"][arm]
def to_lab(c):
    c = np.clip(c, 0, 1); lin = np.where(c <= 0.04045, c / 12.92, ((c + 0.055) / 1.055) ** 2.4)
    M = np.array([[0.4124, 0.3576, 0.1805], [0.2126, 0.7152, 0.0722], [0.0193, 0.1192, 0.9505]]); xyz = lin @ M.T / np.array([0.9505, 1, 1.089])
    f = np.where(xyz > 0.008856, np.cbrt(xyz), 7.787 * xyz + 16 / 116); return np.stack([116 * f[:, 1] - 16, 500 * (f[:, 0] - f[:, 1]), 200 * (f[:, 1] - f[:, 2])], 1)
L = to_lab(rgb); rng = np.random.default_rng(3); K = 7
C = L[rng.choice(len(L), K, replace=False, p=area / area.sum())]
for _ in range(40):
    a = ((L[:, None] - C[None]) ** 2).sum(2).argmin(1)
    for k in range(K):
        m = a == k
        if m.any(): C[k] = (L[m] * area[m, None]).sum(0) / area[m].sum()
a = ((L[:, None] - C[None]) ** 2).sum(2).argmin(1)
mean_rgb = np.array([(rgb[a == k] * area[a == k, None]).sum(0) / max(area[a == k].sum(), 1e-9) for k in range(K)])
import colorsys
names = []
for k in range(K):
    r, g, b = mean_rgb[k]; h, s, v = colorsys.rgb_to_hsv(r, g, b); l = C[k][0]
    if v > 0.72 and s < 0.25: n = "white"
    elif s < 0.22 and v < 0.32: n = "black"
    elif s < 0.25: n = "grey"
    elif 0.08 < h < 0.2 and s > 0.4: n = "gold"
    elif (h > 0.7 or h < 0.02) and s > 0.25: n = "dark_purple" if v < 0.28 else "purple"
    else: n = "other"
    names.append(n)
print("classes:", [(k, names[k], [round(float(x), 2) for x in mean_rgb[k]], round(float(area[a == k].sum() / area.sum()), 3)) for k in range(K)])
# majority smoothing over face adjacency (restricted to arm faces)
idx = -np.ones(len(lab), int); idx[arm] = np.arange(len(arm)); fa, fb = d["fa"], d["fb"]; m = (idx[fa] >= 0) & (idx[fb] >= 0)
ia, ib = idx[fa[m]], idx[fb[m]]; n = len(arm)
for it in range(6):
    cnt = np.zeros((n, K)); np.add.at(cnt, (ia, a[ib]), area[ib]); np.add.at(cnt, (ib, a[ia]), area[ia]); cnt[np.arange(n), a] += area * 1.2
    a = cnt.argmax(1)
np.savez(sys.argv[2], arm=arm, cls=a, names=np.array(names), centers=mean_rgb)
print("smoothed class share:", {names[k] + str(k): round(float(area[a == k].sum() / area.sum()), 3) for k in range(K)})
