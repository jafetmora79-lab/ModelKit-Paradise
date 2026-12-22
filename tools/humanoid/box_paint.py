"""Turns the raw diorama render into a painted catalogue backdrop (no text, clear centre).
python -I tools/humanoid/box_paint.py RAW_OPAQUE.png RAW_TRANSPARENT.png OUT.jpg"""
import sys, numpy as np
from PIL import Image, ImageFilter
raw = Image.open(sys.argv[1]).convert("RGB"); tr = Image.open(sys.argv[2]).convert("RGBA"); W, H = raw.size
rng = np.random.default_rng(7)
def fractal(w, h, octaves=6, base=3, seed=0):
    r = np.random.default_rng(seed); out = np.zeros((h, w)); amp = 1.0; tot = 0
    for o in range(octaves):
        n = base * 2 ** o; g = r.random((max(2, n * h // w + 2), n + 2))
        out += amp * np.asarray(Image.fromarray((g * 255).astype(np.uint8)).resize((w, h), Image.BICUBIC)) / 255.0; tot += amp; amp *= 0.5
    return out / tot
yy = np.linspace(0, 1, H)[:, None]; xx = np.linspace(0, 1, W)[None, :]
# ---- sky: deep sapphire to teal to a warm horizon glow, with soft cloud banks and a low sun behind the peaks
top = np.array([14, 28, 78]); mid = np.array([44, 104, 168]); low = np.array([240, 168, 120]); glow = np.array([255, 214, 150])
t = np.clip(yy / 0.62, 0, 1)
sky = np.where(t[..., None] < 0.55, top + (mid - top) * (t[..., None] / 0.55) ** 0.9, mid + (low - mid) * np.clip((t[..., None] - 0.55) / 0.45, 0, 1) ** 1.3).astype(float)
sky = np.broadcast_to(sky, (H, W, 3)).copy()
sx, sy = 0.30, 0.60; d = np.sqrt(((xx - sx) * 1.5) ** 2 + (yy - sy) ** 2)
sky += (glow - sky) * np.clip(1.0 - d / 0.55, 0, 1)[..., None] ** 2 * 0.85
cl = fractal(W, H, 6, 3, 11); cl2 = fractal(W, H, 5, 6, 5)
band = np.clip((cl - 0.52) * 3.2, 0, 1) * np.clip(1.2 - yy * 1.1, 0, 1) * (0.55 + 0.45 * cl2)
cloud_col = np.array([255, 226, 200]) * (1 - yy[..., None] * 0.2) + np.array([120, 150, 215]) * (yy[..., None] * 0.2)
sky = sky * (1 - band[..., None] * 0.75) + cloud_col * band[..., None] * 0.75
# ---- distant ridges in haze
def ridge(base_y, amp, seed, col, hz):
    r = np.random.default_rng(seed); xs = np.linspace(0, 1, W); n = np.zeros(W)
    for o in range(7): n += (0.5 ** o) * np.interp(xs, np.linspace(0, 1, 5 * 2 ** o), r.random(5 * 2 ** o))
    top_y = (base_y - amp * (n / n.max())) * H
    return (np.arange(H)[:, None] >= top_y[None, :]), np.array(col, float), hz
for base, amp, seed, col, hz in ((0.80, 0.32, 3, (120, 150, 200), 0.62), (0.84, 0.26, 8, (84, 118, 178), 0.45), (0.88, 0.20, 13, (58, 88, 150), 0.3)):
    m, c, h = ridge(base, amp, seed, col, hz); lit = np.clip(1.0 - np.abs(xx - sx) * 1.3, 0.35, 1.0)
    shade = c * (0.8 + 0.4 * lit[..., None])
    sky = np.where(m[..., None], sky * 0.0 + shade, sky)
# ---- the game's diorama, graded and painted
a = np.asarray(tr.getchannel("A")).astype(float) / 255.0
rgb = np.asarray(raw.filter(ImageFilter.MedianFilter(7)).filter(ImageFilter.GaussianBlur(1.1))).astype(float)
lum = rgb.mean(2, keepdims=True); rgb = lum + (rgb - lum) * 0.78                      # calmer colour
rgb = rgb * np.array([0.78, 0.9, 1.12]) + np.array([4, 10, 26])                         # cool shadows
side = np.clip(1.0 - np.abs(xx - sx) * 1.2, 0.0, 1.0)[..., None]
rgb += np.array([70, 38, 6]) * side * (lum / 255.0) ** 2 * 0.9                          # warm rim from the low sun
haze = np.clip((0.78 - yy) * 1.15, 0, 1)[..., None] * 0.55                               # atmospheric depth: far (high in frame) is lighter and bluer
rgb = rgb * (1 - haze) + np.array([150, 176, 222]) * haze
hole = np.exp(-(((xx - 0.5) / 0.30) ** 2 + ((yy - 0.46) / 0.32) ** 2))[..., None]        # restrained detail behind the silhouette
rgb = rgb * (1 - 0.35 * hole) + np.array([96, 132, 196]) * 0.35 * hole
img = sky * (1 - a[..., None]) + rgb * a[..., None]
# ---- mist along the snow, canvas grain, vignette
mist = np.clip((yy - 0.80) * 4.0, 0, 1) * (0.5 + 0.5 * fractal(W, H, 5, 4, 21))
img = img * (1 - mist[..., None] * 0.35) + np.array([190, 214, 244]) * mist[..., None] * 0.35
img += rng.normal(0, 3.0, (H, W, 1))
vig = 1.0 - 0.38 * (((xx - 0.5) * 1.5) ** 2 + ((yy - 0.5) * 1.3) ** 2)
img = img * np.clip(vig, 0.55, 1.0)[..., None]
out = Image.fromarray(np.clip(img, 0, 255).astype(np.uint8)).filter(ImageFilter.UnsharpMask(radius=2, percent=40, threshold=3))
out.save(sys.argv[3], quality=94, subsampling=0); print("PAINTED", out.size)
