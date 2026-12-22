"""Text-free painted backdrop for a retail box, drawn procedurally (nothing generated, no assets needed).
  python -I tools/humanoid/box_backdrop.py seraph|ronin OUT.jpg
seraph: pearl dawn sky above floating islands with a small city; ronin: indigo mountain pass at sunset with lantern lights and drifting maple leaves."""
import sys, numpy as np
from PIL import Image, ImageFilter, ImageDraw
theme, out = sys.argv[1], sys.argv[2]; W, H = 2800, 1632; rng = np.random.default_rng(11 if theme == "seraph" else 5)
yy = np.linspace(0, 1, H)[:, None]; xx = np.linspace(0, 1, W)[None, :]
def fractal(w, h, octaves=6, base=3, seed=0):
    r = np.random.default_rng(seed); o_ = np.zeros((h, w)); amp = 1.0; tot = 0
    for o in range(octaves):
        n = base * 2 ** o; g = r.random((max(2, n * h // w + 2), n + 2))
        o_ += amp * np.asarray(Image.fromarray((g * 255).astype(np.uint8)).resize((w, h), Image.BICUBIC)) / 255.0; tot += amp; amp *= 0.5
    return o_ / tot
def lerp(stops, t):
    t = np.clip(t, 0, 1); out_ = np.zeros(t.shape + (3,))
    for (p0, c0), (p1, c1) in zip(stops[:-1], stops[1:]):
        m = (t >= p0) & (t <= p1); k = ((t - p0) / (p1 - p0))[..., None]; out_ = np.where(m[..., None], np.array(c0) + (np.array(c1) - np.array(c0)) * k, out_)
    return out_
def ridge(base_y, amp, seed, base=5):
    r = np.random.default_rng(seed); xs = np.linspace(0, 1, W); n = np.zeros(W)
    for o in range(7): n += (0.5 ** o) * np.interp(xs, np.linspace(0, 1, base * 2 ** o), r.random(base * 2 ** o))
    return np.arange(H)[:, None] >= ((base_y - amp * (n / n.max())) * H)[None, :]
if theme == "seraph":
    sky = lerp([(0.0, (22, 48, 112)), (0.35, (70, 120, 190)), (0.62, (190, 205, 235)), (0.8, (250, 226, 214)), (1.0, (255, 238, 214))], np.broadcast_to(yy, (H, W)))
    sx, sy = 0.68, 0.70; d = np.sqrt(((xx - sx) * 1.4) ** 2 + (yy - sy) ** 2); sky += (np.array([255, 240, 205]) - sky) * np.clip(1 - d / 0.5, 0, 1)[..., None] ** 2 * 0.8
    cl = fractal(W, H, 6, 3, 4); band = np.clip((cl - 0.5) * 3.0, 0, 1) * (0.4 + 0.6 * np.clip(yy * 1.3, 0, 1))
    sky = sky * (1 - band[..., None] * 0.8) + np.array([250, 246, 244]) * band[..., None] * 0.8
    img = Image.fromarray(np.clip(sky, 0, 255).astype(np.uint8)); d_ = ImageDraw.Draw(img, "RGBA")
    for cx, cy, w_, tone, tw in ((0.12, 0.66, 0.30, 0.62, 5), (0.86, 0.60, 0.26, 0.58, 4), (0.50, 0.80, 0.34, 0.50, 6), (0.30, 0.40, 0.12, 0.7, 2), (0.80, 0.30, 0.10, 0.72, 2)):          # floating islands with towers
        X, Y, Wd = cx * W, cy * H, w_ * W; col = (int(110 * tone + 30), int(128 * tone + 40), int(170 * tone + 40), 255)
        d_.polygon([(X - Wd / 2, Y), (X + Wd / 2, Y), (X + Wd * 0.28, Y + Wd * 0.22), (X + Wd * 0.05, Y + Wd * 0.34), (X - Wd * 0.2, Y + Wd * 0.25)], fill=col)
        d_.ellipse([X - Wd / 2, Y - Wd * 0.04, X + Wd / 2, Y + Wd * 0.05], fill=(int(150 * tone + 40), int(170 * tone + 40), int(200 * tone + 30), 255))
        for k in range(tw):
            bx = X + (k - tw / 2) * Wd / (tw + 1); bh = Wd * (0.08 + 0.1 * rng.random()); bw = Wd * 0.035
            d_.rectangle([bx - bw / 2, Y - bh, bx + bw / 2, Y], fill=(int(235 * tone + 10), int(238 * tone + 10), int(248 * tone), 255)); d_.polygon([(bx - bw / 2, Y - bh), (bx, Y - bh - bw * 1.6), (bx + bw / 2, Y - bh)], fill=(230, 196, 120, 255))
    img = img.filter(ImageFilter.GaussianBlur(2.0)); arr = np.asarray(img).astype(float)
    arr += (np.array([255, 236, 210]) - arr) * np.clip(1 - d / 0.62, 0, 1)[..., None] ** 3 * 0.25
else:
    sky = lerp([(0.0, (14, 16, 56)), (0.35, (52, 40, 112)), (0.6, (170, 76, 110)), (0.78, (250, 150, 96)), (1.0, (255, 196, 120))], np.broadcast_to(yy, (H, W)))
    sx, sy = 0.62, 0.64; d = np.sqrt(((xx - sx) * 1.5) ** 2 + (yy - sy) ** 2); sky += (np.array([255, 214, 150]) - sky) * np.clip(1 - d / 0.42, 0, 1)[..., None] ** 2 * 0.9
    disc = (np.sqrt(((xx - sx) * W) ** 2 + ((yy - sy) * H) ** 2) < 150)[..., None]; sky = np.where(disc, np.array([255, 232, 188]), sky)
    cl = fractal(W, H, 6, 3, 8); band = np.clip((cl - 0.55) * 3.0, 0, 1) * np.clip(1.3 - yy * 1.2, 0, 1) * 0.6
    sky = sky * (1 - band[..., None]) + np.array([210, 120, 140]) * band[..., None]
    for base, amp, seed, col in ((0.74, 0.30, 3, (120, 70, 120)), (0.80, 0.26, 7, (84, 54, 108)), (0.86, 0.22, 12, (50, 38, 86)), (0.93, 0.16, 18, (26, 24, 56))):
        m = ridge(base, amp, seed); haze = (1 - (base - 0.74) / 0.2) * 0.35
        sky = np.where(m[..., None], np.array(col, float) * (1 - haze * 0.4) + np.array([240, 150, 110]) * haze * 0.25, sky)
    img = Image.fromarray(np.clip(sky, 0, 255).astype(np.uint8)); d_ = ImageDraw.Draw(img, "RGBA")
    for _ in range(46):                                                                      # lantern lights along the pass
        x = rng.uniform(0.08, 0.92) * W; y = rng.uniform(0.82, 0.95) * H; r = rng.uniform(4, 9)
        d_.ellipse([x - r * 3, y - r * 3, x + r * 3, y + r * 3], fill=(255, 150, 70, 36)); d_.ellipse([x - r, y - r, x + r, y + r], fill=(255, 196, 110, 255))
    for _ in range(70):                                                                      # drifting maple leaves, small and out of focus
        x = rng.uniform(0, W); y = rng.uniform(0.1, 0.95) * H; s = rng.uniform(6, 16); a = rng.uniform(0, 6.28)
        pts = [(x + s * np.cos(a + k * 1.256) * (1 if k % 2 == 0 else 0.45), y + s * np.sin(a + k * 1.256) * (1 if k % 2 == 0 else 0.45)) for k in range(10)]
        d_.polygon(pts, fill=(int(190 + 50 * rng.random()), int(60 + 50 * rng.random()), 40, 170))
    img = img.filter(ImageFilter.GaussianBlur(1.6)); arr = np.asarray(img).astype(float)
arr += rng.normal(0, 2.5, (H, W, 1)); vig = 1.0 - 0.30 * (((xx - 0.5) * 1.4) ** 2 + ((yy - 0.5) * 1.2) ** 2)
arr = arr * np.clip(vig, 0.6, 1.0)[..., None]
Image.fromarray(np.clip(arr, 0, 255).astype(np.uint8)).filter(ImageFilter.UnsharpMask(radius=2, percent=30, threshold=3)).save(out, quality=94, subsampling=0); print("PAINTED", W, H)
