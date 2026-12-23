#!/usr/bin/env python3
"""The app and tab icon, the start picture and the web loading screen's title, all made from assets/ui/title.png:

  python tools/web/make_art.py
"""
import os
from PIL import Image, ImageChops, ImageDraw, ImageFilter

root = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
at = lambda p: os.path.join(root, p)
title = Image.open(at("assets/ui/title.png")).convert("RGBA")
BACK, GLOW = (19, 26, 48), (44, 58, 100)          # the same two colours as in shell.html


def letter_m():
    """The M of MODELKIT without the runner pins and the O next to it."""
    m = title.crop((130, 50, 370, 300))
    keep = Image.new("L", (960, 1000), 0)
    ImageDraw.Draw(keep).polygon([(290, 240), (860, 240), (926, 352), (852, 745), (846, 830), (838, 1000), (44, 1000), (44, 890), (165, 350)], fill=255)
    r, g, b, a = m.split()
    red = ImageChops.subtract(r, g).point(lambda v: 0 if v > 60 else 255)
    m.putalpha(ImageChops.multiply(ImageChops.multiply(a, red), keep.resize(m.size, Image.LANCZOS)))
    return m.crop(m.getbbox())


def icon():
    n = 1024
    tile = Image.new("RGBA", (n, n))
    shape = Image.new("L", (n, n), 0)
    ImageDraw.Draw(shape).rounded_rectangle((16, 16, n - 17, n - 17), 210, fill=255)
    fill = Image.linear_gradient("L").resize((n, n))
    tile.paste(Image.composite(Image.new("RGB", (n, n), (240, 98, 16)), Image.new("RGB", (n, n), (255, 146, 44)), fill), (0, 0), shape)
    frame = ImageDraw.Draw(tile)                  # the runner frame, lit from above
    for inset, width, colour in ((16, 92, (150, 10, 12)), (22, 76, (218, 22, 22)), (38, 24, (246, 84, 72))):
        frame.rounded_rectangle((inset, inset, n - 1 - inset, n - 1 - inset), 210 - inset + 16, outline=colour, width=width)
    m = letter_m()
    m = m.resize((770, round(770 * m.height / m.width)), Image.LANCZOS)
    pos = ((n - m.width) // 2, (n - m.height) // 2 + 6)
    shadow = Image.new("RGBA", (n, n))
    shadow.paste((60, 10, 0, 150), (pos[0] + 10, pos[1] + 26), m.getchannel("A"))
    tile.alpha_composite(shadow.filter(ImageFilter.GaussianBlur(14)))
    tile.alpha_composite(m, pos)
    return tile


def splash():
    w, h = 1600, 900
    glow = ImageChops.invert(Image.radial_gradient("L")).point(lambda v: max(0, v - 75) * 255 // 180)
    size = (round(w * .95), round(h * .95))
    mask = Image.new("L", (w, h), 0)
    mask.paste(glow.resize(size, Image.BICUBIC), ((w - size[0]) // 2, (h - size[1]) // 2))
    s = Image.composite(Image.new("RGB", (w, h), GLOW), Image.new("RGB", (w, h), BACK), mask).convert("RGBA")
    t = title.resize((992, round(992 * title.height / title.width)), Image.LANCZOS)
    s.alpha_composite(t, ((w - t.width) // 2, (h - t.height) // 2))
    return s.convert("RGB")


big = icon()
big.resize((256, 256), Image.LANCZOS).save(at("assets/icon/icon.png"), optimize=True)
big.save(at("assets/icon/icon.ico"), sizes=[(s, s) for s in (16, 24, 32, 48, 64, 128, 256)])
splash().save(at("assets/icon/splash.png"), optimize=True)
title.save(at("tools/web/title.webp"), quality=88, method=6)
