"""assets/ui/title.png from the pair filmed by rec.gd (stage logo):  python tools/trailer/logo.py <shots dir> <out.png>"""
import sys, numpy as np
from PIL import Image
b, w = (np.asarray(Image.open("%s/logo_%s.png" % (sys.argv[1], n)).convert("RGB")).astype(float) for n in ("black", "white"))
b0, w0 = b[2, 2], w[2, 2]                                  # the bare backgrounds
a = np.clip(1 - ((w - b) / (w0 - b0)).mean(2), 0, 1); a[a < .02] = 0; a[a > .98] = 1
pre = np.clip(b - b0 * (1 - a[..., None]), 0, 255)         # colour times alpha
ys, xs = np.nonzero(a); y0, y1, x0, x1 = ys.min(), ys.max() + 1, xs.min(), xs.max() + 1
print("sign", x1 - x0, "x", y1 - y0, "of", a.shape[::-1], "touches edge:", x0 == 0 or y0 == 0 or x1 == a.shape[1] or y1 == a.shape[0])
size = (1280, round(1280 * (y1 - y0) / (x1 - x0)))
r = [np.asarray(Image.fromarray(c[y0:y1, x0:x1].astype(np.float32)).resize(size, Image.LANCZOS)) for c in (pre[..., 0], pre[..., 1], pre[..., 2], a * 255)]
al = np.clip(r[3], 0, 255); rgb = np.stack([np.clip(c / np.maximum(al, 1) * 255, 0, 255) for c in r[:3]] + [al], 2); rgb[al < 1] = 0
Image.fromarray(rgb.round().astype(np.uint8), "RGBA").save(sys.argv[2], optimize=True)
