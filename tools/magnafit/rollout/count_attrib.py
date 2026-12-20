"""Count reconstructed-surface (magenta) pixels per part and view from diag/attrib/<part>__NN.png -> diag/magenta_attrib.json.
python -I count_attrib.py <work_dir>   (system python: needs PIL + numpy)"""
import sys, os, json, glob, re
import numpy as np
from PIL import Image
W = sys.argv[1]; parts = {}
for f in sorted(glob.glob(os.path.join(W, "diag", "attrib", "*__*.png"))):
    m = re.match(r"(.+)__(\d+)\.png$", os.path.basename(f)); a = np.asarray(Image.open(f).convert("RGB")).astype(int)
    n = int(((a[..., 0] - a[..., 1] > 60) & (a[..., 2] - a[..., 1] > 60)).sum()); parts.setdefault(m.group(1), {})[int(m.group(2))] = n
out = {k: [v.get(i, 0) for i in range(12)] for k, v in parts.items()}
json.dump({"per_view": [sum(v[i] for v in out.values()) for i in range(12)], "parts": out}, open(os.path.join(W, "diag", "magenta_attrib.json"), "w"))
print("counted", len(out), "parts, total px", sum(sum(v) for v in out.values()))
