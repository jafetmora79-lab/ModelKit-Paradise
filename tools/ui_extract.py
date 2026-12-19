"""Cut the supplied UI sheets (magenta / purple chroma background) into transparent PNG sprites.
usage: python tools/ui_extract.py <sheet.webp> <out_dir> <prefix>
Writes <prefix>_NN.png in reading order (rows, then x) and <prefix>_index.png (numbered contact sheet)."""
import sys, os
import numpy as np
from PIL import Image, ImageDraw
from scipy import ndimage as ndi

src, out, pre = sys.argv[1:4]
os.makedirs(out, exist_ok=True)
im = Image.open(src).convert("RGB")
a = np.asarray(im).astype(np.float32)
r, g, b = a[..., 0], a[..., 1], a[..., 2]
# key colour = the dominant corner colour
key = np.median(np.stack([a[:8, :8].reshape(-1, 3), a[:8, -8:].reshape(-1, 3), a[-8:, :8].reshape(-1, 3), a[-8:, -8:].reshape(-1, 3)]).reshape(-1, 3), axis=0)
d = np.linalg.norm(a - key, axis=2)
alpha = np.clip((d - 90.0) / 60.0, 0.0, 1.0)             # soft edge between 40 and 110 colour distance
# despill: pull pixels that still lean towards the key colour back toward their neighbours' colour
rgba = np.dstack([a, alpha * 255.0])
fg = alpha > 0.5
lab, n = ndi.label(ndi.binary_dilation(fg, iterations=6))
objs = ndi.find_objects(lab)
items = []
for i, sl in enumerate(objs):
    h = sl[0].stop - sl[0].start; w = sl[1].stop - sl[1].start
    if h * w < 2500 or min(h, w) < 12:
        continue
    items.append((sl, (sl[0].start + sl[0].stop) // 2, sl[1].start))
# reading order: group rows by centre y
items.sort(key=lambda t: t[1])
rows, cur = [], [items[0]]
for t in items[1:]:
    if abs(t[1] - cur[-1][1]) < 60:
        cur.append(t)
    else:
        rows.append(cur); cur = [t]
rows.append(cur)
ordered = [t for rw in rows for t in sorted(rw, key=lambda t: t[2])]
cs = Image.new("RGBA", (im.width, im.height), (40, 60, 80, 255))
dr = ImageDraw.Draw(cs)
for k, (sl, _, _) in enumerate(ordered):
    sub = rgba[sl].copy()
    m = (lab[sl] > 0)
    # remove neighbouring sprites' bits: keep only this label's region (dilated)
    sub[..., 3] *= ndi.binary_dilation(lab[sl] == (lab[sl][lab[sl] > 0][0] if m.any() else 0), iterations=3)
    # de-fringe: replace colour of semi-transparent edge pixels by the nearest opaque pixel's colour
    soft = ~ndi.binary_erosion(sub[..., 3] >= 250, iterations=2)
    opaque = ndi.binary_erosion(sub[..., 3] >= 250, iterations=2)
    if soft.any() and opaque.any():
        idx = ndi.distance_transform_edt(~opaque, return_distances=False, return_indices=True)
        for c in range(3):
            ch = sub[..., c]; ch[soft] = ch[idx[0][soft], idx[1][soft]]
    img = Image.fromarray(sub.astype(np.uint8), "RGBA")
    img.save(os.path.join(out, "%s_%02d.png" % (pre, k)))
    cs.alpha_composite(img, (sl[1].start, sl[0].start))
    dr.text((sl[1].start + 4, sl[0].start + 2), str(k), fill=(255, 255, 0, 255))
cs.convert("RGB").save(os.path.join(out, pre + "_index.png"))
print(pre, len(ordered), "sprites")
