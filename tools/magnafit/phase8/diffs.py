"""python diffs.py <dir> : G_diff_<view>.png and stats between A_original_* and G_assembled_*"""
import sys, numpy as np
from PIL import Image
d = sys.argv[1]
for v in ("front", "outer", "back"):
    a = np.asarray(Image.open(f"{d}/A_original_{v}.png").convert("RGB")).astype(int); b = np.asarray(Image.open(f"{d}/G_assembled_{v}.png").convert("RGB")).astype(int)
    bg = a[2, 2]; ma = np.abs(a - bg).sum(2) > 12; mb = np.abs(b - bg).sum(2) > 12; fg = ma | mb; df = np.abs(a - b).sum(2) / 3
    print(v, "mean abs diff %.1f" % df[fg].mean(), "px>40: %.1f%%" % (100 * (df[fg] > 40).mean()), "silhouette XOR %.2f%%" % (100 * (ma ^ mb).sum() / ma.sum()))
    Image.fromarray(np.clip(df * 3, 0, 255).astype('uint8')).save(f"{d}/G_diff_{v}.png")
