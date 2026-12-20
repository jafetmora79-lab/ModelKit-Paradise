"""textured assembled-vs-master difference over the 12 views: python tex_diff.py <diag_dir> -> prints and returns stats"""
import sys, json, numpy as np
from PIL import Image
d = sys.argv[1]; res = []
for k in range(12):
    a = np.array(Image.open("%s/asm_studio_tex_%02d.png" % (d, k)).convert("RGB")).astype(int); m = np.array(Image.open("%s/master_studio_tex_%02d.png" % (d, k)).convert("RGB")).astype(int)
    diff = np.abs(a - m).sum(2); bg = (np.abs(m - m[0, 0]).sum(2) < 8) & (np.abs(a - a[0, 0]).sum(2) < 8)
    res.append((float(diff[~bg].mean()), int((diff > 90).sum())))
print("mean abs diff per view", [round(x[0], 2) for x in res]); print("pixels with big diff per view", [x[1] for x in res], "total", sum(x[1] for x in res))
json.dump(res, open(d + "/tex_diff.json", "w"))
