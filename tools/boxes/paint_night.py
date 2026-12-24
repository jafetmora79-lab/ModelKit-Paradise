"""Moonlit violet night for the Reaper box: the desert diorama (box_scene.py, TRANSP=1) as dark canyon walls under a large moon.
python -I tools/boxes/paint_night.py SCENE_TRANSPARENT.png OUT.jpg"""
import sys, numpy as np
from PIL import Image, ImageFilter
tr = Image.open(sys.argv[1]).convert("RGBA"); W, H = tr.size


def cloud(octaves, base, seed):
    r = np.random.default_rng(seed); out = np.zeros((H, W)); amp = 1.0; tot = 0
    for o in range(octaves):
        n = base * 2 ** o; g = r.random((max(2, n * H // W + 2), n + 2))
        out += amp * np.asarray(Image.fromarray((g * 255).astype("u1")).resize((W, H), Image.BICUBIC)) / 255.0; tot += amp; amp *= 0.5
    return out / tot


yy = np.linspace(0, 1, H)[:, None]; xx = np.linspace(0, 1, W)[None, :]
stops = [(0.0, (12, 10, 38)), (0.35, (44, 28, 92)), (0.62, (124, 66, 150)), (0.80, (176, 104, 160)), (1.0, (190, 124, 160))]
sky = np.dstack([np.interp(yy[:, 0], [s[0] for s in stops], [s[1][i] for s in stops])[:, None].repeat(W, 1) for i in range(3)])
rng = np.random.default_rng(4)
star = np.zeros((H, W))
for _ in range(420):
    y, x = int(rng.random() ** 1.4 * H * 0.55), int(rng.random() * (W - 3)); star[y:y + 2, x:x + 2] = rng.uniform(60, 230)
sky += star[..., None] * np.array([0.92, 0.9, 1.0])
mx, my, mr = 0.47, 0.39, 0.33                                       # the moon stands behind the figure and gives it its outline
d = np.sqrt(((xx - mx) * W / H) ** 2 + (yy - my) ** 2)
sky += np.clip(1 - (d - mr) / 0.55, 0, 1)[..., None] ** 2.2 * np.array([78, 64, 104]) 
face = cloud(5, 7, 21); disc = np.clip((mr - d) * H / 5.0 + 0.5, 0, 1)[..., None]
moon = np.array([238, 224, 244]) * (0.80 + 0.30 * np.clip((face - 0.36) * 2.2, 0, 1))[..., None] * (1.0 - 0.16 * (d / mr) ** 3)[..., None]
sky = sky * (1 - disc) + np.clip(moon, 0, 255) * disc
band = np.clip((cloud(6, 3, 12) - 0.50) * 3.4, 0, 1) * np.exp(-((yy - 0.47) / 0.20) ** 2)
sky = sky * (1 - band[..., None] * 0.62) + np.array([92, 58, 128]) * band[..., None] * 0.62
a = np.asarray(tr.getchannel("A")).astype(float)[..., None] / 255
rgb = np.asarray(tr.convert("RGB").filter(ImageFilter.MedianFilter(5)).filter(ImageFilter.GaussianBlur(0.8))).astype(float)
lum = (rgb.mean(2, keepdims=True) / 255) ** 1.5
rock = np.array([15, 13, 36]) + lum * np.array([92, 74, 132])          # moonlit violet stone
haze = np.clip(1.0 - np.abs(yy - 0.66) / 0.24, 0, 1)[..., None] * 0.30
rock = rock * (1 - haze) + np.array([150, 96, 170]) * haze
img = sky * (1 - a) + rock * a
mist = np.clip((yy - 0.70) * 3.6, 0, 1) * (0.35 + 0.65 * cloud(5, 3, 31)) * 0.42
img = img * (1 - mist[..., None]) + np.array([142, 98, 176]) * mist[..., None]
for _ in range(90):                                                 # violet embers low over the ground
    y, x, r = rng.uniform(0.55, 0.97) * H, rng.random() * W, rng.uniform(1.2, 3.4)
    y0, x0 = int(max(0, y - 16)), int(max(0, x - 16)); py, px = np.mgrid[y0:min(H, y0 + 32), x0:min(W, x0 + 32)]
    g = np.exp(-((py - y) ** 2 + (px - x) ** 2) / (2 * r * r)) + 0.25 * np.exp(-((py - y) ** 2 + (px - x) ** 2) / 60)
    img[y0:y0 + g.shape[0], x0:x0 + g.shape[1]] += g[..., None] * np.array([190, 120, 240])
img += rng.normal(0, 2.6, (H, W, 1))
img *= np.clip(1.0 - 0.36 * (((xx - 0.5) * 1.5) ** 2 + ((yy - 0.5) * 1.3) ** 2), 0.5, 1)[..., None]
Image.fromarray(np.clip(img, 0, 255).astype("u1")).filter(ImageFilter.UnsharpMask(2, 40, 3)).save(sys.argv[2], quality=95, subsampling=0)
