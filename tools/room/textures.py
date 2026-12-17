# fabric textures for room batch 04: python -I tools/room/textures.py source/room
import math, sys
import numpy as np
from PIL import Image, ImageDraw, ImageFilter
out = sys.argv[1]
rng = np.random.default_rng(7)


def weave(w, h, pitch):
    """A plain weave height field, 0..1, tileable when w and h are multiples of 2*pitch."""
    x, y = np.meshgrid(np.arange(w), np.arange(h))
    over = ((x // pitch + y // pitch) % 2).astype(bool)
    a = np.abs(np.sin(math.pi * x / pitch))
    b = np.abs(np.sin(math.pi * y / pitch))
    return np.where(over, a, b) * 0.8 + rng.random((h, w)) * 0.2


def normal(height, strength):
    dx = (np.roll(height, -1, 1) - np.roll(height, 1, 1)) * strength
    dy = (np.roll(height, -1, 0) - np.roll(height, 1, 0)) * strength
    n = np.dstack([-dx, dy, np.ones_like(dx)])
    n /= np.linalg.norm(n, axis=2, keepdims=True)
    return Image.fromarray(((n * 0.5 + 0.5) * 255).astype(np.uint8))


normal(weave(256, 256, 4), 0.9).save(out + "/fabric_normal.png")

# ---- the rug: 278 x 230 cm, drawn at twice the size, mirrored so every corner matches
W, H, S = 2048, 1696, 2
base, panel, grey, pale, cyan = (44, 46, 52), (36, 38, 43), (82, 86, 94), (112, 117, 126), (0, 186, 204)
img = Image.new("RGB", (W * S, H * S), base)
d = ImageDraw.Draw(img)


def mirrored(kind, pts, colour, width=0):
    for fx in (False, True):
        for fy in (False, True):
            q = [((W - x if fx else x) * S, (H - y if fy else y) * S) for x, y in pts]
            if kind == "poly":
                d.polygon(q, fill=colour)
            else:
                d.line(q, fill=colour, width=width * S, joint="curve")


oct_pts = [(1024, 250), (400, 250), (250, 400), (250, 848), (1024, 848)]
mirrored("poly", oct_pts, panel)
mirrored("line", oct_pts[:4], grey, 7)
mirrored("line", [(1024, 214), (385, 214), (214, 385), (214, 848)], (60, 63, 70), 4)
mirrored("poly", [(70, 70), (330, 70), (262, 138), (190, 138), (138, 190), (138, 262), (70, 330)], grey)
mirrored("poly", [(90, 90), (240, 90), (90, 240)], pale)
mirrored("poly", [(640, 120), (800, 120), (840, 160), (1024, 160), (1024, 185), (815, 185), (775, 145), (640, 145)], (62, 66, 73))
mirrored("line", [(300, 160), (600, 160), (660, 118), (820, 118)], cyan, 17)
mirrored("line", [(128, 420), (128, 610), (165, 648), (165, 760)], cyan, 17)
for i in range(3):
    mirrored("poly", [(858 + i * 46, 135), (878 + i * 46, 135), (910 + i * 46, 98), (890 + i * 46, 98)], cyan)
mirrored("line", [(36, 848), (36, 36), (1024, 36)], (24, 25, 29), 40)                     # bound edge
for x in range(40, 1024, 26):                                                            # stitching
    mirrored("line", [(x, 54), (x + 14, 54)], pale, 4)
for y in range(64, 848, 26):
    mirrored("line", [(54, y), (54, y + 14)], pale, 4)
img = img.resize((W, H), Image.LANCZOS)
h = weave(W, H, 6)
grain = np.asarray(Image.fromarray((rng.random((H // 3, W // 3)) * 255).astype(np.uint8)).resize((W, H), Image.BILINEAR), dtype=np.float32) / 255
a = np.asarray(img, dtype=np.float32) * (0.93 + 0.14 * h[..., None]) * (0.95 + 0.10 * grain[..., None])
Image.fromarray(a.clip(0, 255).astype(np.uint8)).save(out + "/rug_albedo.jpg", quality=86)
normal(weave(1024, 848, 3), 0.55).save(out + "/rug_normal.jpg", quality=80)
