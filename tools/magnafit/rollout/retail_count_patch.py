"""Replaces only the printed part count ("NN PARTS") on the supplied retail textures; artwork untouched (digits painted over flat cream, redrawn in the Rajdhani Bold font).
python -I retail_count_patch.py kit=count ...   -> rewrites assets/kits/<kit>/retail/{cover,side,end}.jpg in place (originals kept as *.orig.jpg outside the repo is the caller's job)"""
import sys
import numpy as np
from PIL import Image, ImageDraw, ImageFont
WIN = {"cover": (1190, 870, 1420, 935), "side": (20, 455, 420, 505), "end": (20, 520, 420, 570)}
REF_H = {"side": 513, "end": 582}
FONT = "assets/ui/fonts/Rajdhani-Bold.ttf"

def patch(kit, count):
    for face, (x0, y0, x1, y1) in WIN.items():
        p = f"assets/kits/{kit}/retail/{face}.jpg"; im = Image.open(p).convert("RGB"); a = np.asarray(im).astype(int)
        if face != "cover": y0, y1 = im.height - 100, im.height - 4          # bottom band; the small "NN PARTS" line is the first block shorter than the big title
        w = a[y0:y1, x0:x1]; dark = (w[..., 0] < 90) & (w[..., 1] < 100) & (w[..., 2] < 140)
        rows = np.nonzero(dark.sum(1) > 0)[0]; blocks = []; st = rows[0]; pv = rows[0]
        for r in rows[1:]:
            if r - pv > 3: blocks.append((st, pv)); st = r
            pv = r
        blocks.append((st, pv))
        cand = [b for b in blocks if 9 <= b[1] - b[0] + 1 <= 44]; ry0, ry1 = cand[0] if face == "cover" else cand[-1]; line = dark[ry0:ry1 + 1]
        cols = np.nonzero(line.sum(0) > 0)[0]; clusters = []; s = cols[0]; prev = cols[0]
        for c in cols[1:]:
            if c - prev > 1: clusters.append((s, prev)); s = c
            prev = c
        clusters.append((s, prev))
        d0, d1 = clusters[0][0], clusters[1][1]                              # the two digit glyphs
        pad = 2; bx0, bx1, by0, by1 = x0 + d0 - pad, x0 + d1 + pad + 1, y0 + ry0 - pad, y0 + ry1 + pad + 1
        lt = (w[..., 0] > 235) & (w[..., 1] > 220) & (w[..., 2] > 190); bg = np.median(w[lt].reshape(-1, 3), axis=0)
        ink = np.median(w[ry0:ry1 + 1][line].reshape(-1, 3), axis=0)
        h = ry1 - ry0 + 1; wid = d1 - d0 + 1
        size = 10
        while True:                                                          # digit height matches the old digits
            f = ImageFont.truetype(FONT, size); bb = f.getbbox("0")
            if bb[3] - bb[1] >= h or size > 300: break
            size += 1
        S = 4; fb = ImageFont.truetype(FONT, size * S); t = str(count); bb = fb.getbbox(t)
        glyph = Image.new("L", (bb[2] - bb[0], bb[3] - bb[1]), 0); ImageDraw.Draw(glyph).text((-bb[0], -bb[1]), t, font=fb, fill=255)
        glyph = glyph.resize((wid, h), Image.LANCZOS)                     # same footprint as the old digits (width and height)
        mask = Image.new("L", (bx1 - bx0, by1 - by0), 0); mask.paste(glyph, (pad, pad))
        out = im.copy(); out.paste(Image.new("RGB", (bx1 - bx0, by1 - by0), tuple(int(v) for v in bg)), (bx0, by0))
        out.paste(Image.new("RGB", mask.size, tuple(int(v) for v in ink)), (bx0, by0), mask)
        out.save(p, quality=95, subsampling=0)
if __name__ == "__main__":
    for kv in sys.argv[1:]:
        k, n = kv.split("="); patch(k, int(n)); print("patched", k, n)
