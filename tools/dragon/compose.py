"""python -I tools/dragon/compose.py FRAMEDIR  -> docs/azure_emperor/{compare,exploded,loose}.jpg and compare.json"""
import sys, os, glob, json
import numpy as np
from PIL import Image, ImageDraw, ImageFont
d = sys.argv[1]; out = "docs/azure_emperor"; os.makedirs(out, exist_ok=True); open(out + "/.gdignore", "w").close()
BG = (52, 56, 64)
def font(s): return ImageFont.truetype("C:/Windows/Fonts/arialbd.ttf", s)
def flat(p):
    im = Image.open(p).convert("RGBA"); bg = Image.new("RGBA", im.size, BG + (255,)); bg.alpha_composite(im); return bg.convert("RGB"), np.asarray(im)
rows = []; stats = {}
for n in ("left", "right", "front", "back", "top", "quarter", "head"):
    a, ra = flat(f"{d}/orig_{n}.png"); b, rb = flat(f"{d}/kit_{n}.png")
    ma, mb = ra[..., 3] > 127, rb[..., 3] > 127; both = ma & mb
    diff = np.abs(ra[..., :3].astype(int) - rb[..., :3].astype(int)).mean(-1)
    stats[n] = dict(silhouette_differs_pct=round(100 * float((ma ^ mb).sum()) / max(int(ma.sum()), 1), 3), mean_colour_diff_of_255=round(float(diff[both].mean()), 2))
    heat = np.full(ra.shape[:2] + (3,), 30, np.uint8); heat[both] = np.clip(diff[both][:, None] * [4, 4, 4], 0, 255) * [0.3, 0.3, 0.3] + 40
    heat[both & (diff > 40)] = (255, 170, 0); heat[ma ^ mb] = (255, 40, 40)
    w, h = a.size; row = Image.new("RGB", (w * 3 + 20, h + 26), (20, 22, 26)); g = ImageDraw.Draw(row)
    for i, (im, t) in enumerate(((a, "original master"), (b, "assembled kit"), (Image.fromarray(heat), "difference (red outline, orange colour)"))):
        row.paste(im, (i * (w + 10), 26)); g.text((i * (w + 10) + 6, 4), f"{n}: {t}", font=font(16), fill=(255, 255, 255))
    rows.append(row)
W = max(r.width for r in rows); sheet = Image.new("RGB", (W, sum(r.height + 8 for r in rows)), (20, 22, 26)); y = 0
for r in rows: sheet.paste(r, ((W - r.width) // 2, y)); y += r.height + 8
sheet.save(out + "/compare.jpg", quality=86); json.dump(stats, open(out + "/compare.json", "w"), indent=1)
flat(f"{d}/exploded.png")[0].save(out + "/exploded.jpg", quality=90)
files = sorted(glob.glob(f"{d}/peg_*.png") + glob.glob(f"{d}/socket_*.png"), key=lambda p: (os.path.basename(p).split("_", 1)[1], os.path.basename(p)))
cols = 5; L = Image.new("RGB", (cols * 420, ((len(files) + cols - 1) // cols) * 420), BG); g = ImageDraw.Draw(L)
for i, p in enumerate(files):
    x, y = (i % cols) * 420, (i // cols) * 420; L.paste(flat(p)[0], (x, y)); kind, name = os.path.basename(p)[:-4].split("_", 1)
    g.text((x + 8, y + 6), f"{name}: {kind} side", font=font(16), fill=(255, 255, 255))
L.save(out + "/loose.jpg", quality=88)
print(json.dumps(stats))
