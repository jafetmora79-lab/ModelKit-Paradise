"""Instruction page from OUR geometry + metadata (Manufacturing Standard V2.1). python -I tools/kitpipe/manual_page.py <outdir>
Reads <outdir>/manual_steps.json (renders + projected points made by v2_experiment.py), connections.json (part ids) and optionally synthetic_cap_step.*.
One operation per numbered step; camera chosen automatically from the connector axis; dashed line along the real insertion axis; part labels sit in a row above the
picture (no overlap by construction); 'check the shape' tile for keyed joints; 'previous assembly' thumbnail. No engineering table - that stays in connections.json."""
import sys, json, os, math
from PIL import Image, ImageDraw, ImageFont
out = sys.argv[1]; R = out + "/renders/"; MS = json.load(open(out + "/manual_steps.json")); CJ = json.load(open(out + "/connections.json")); IDS = CJ["part_ids"]
F = lambda s, b=False: ImageFont.truetype("C:/Windows/Fonts/arialbd.ttf" if b else "C:/Windows/Fonts/arial.ttf", s)
INK = (30, 30, 30); W, H = 1640, 1330; pg = Image.new("RGB", (W, H), (255, 255, 255)); d = ImageDraw.Draw(pg)
for x in range(0, W, 24): d.line([(x, 0), (x, H)], fill=(235, 238, 242))
for y in range(0, H, 24): d.line([(0, y), (W, y)], fill=(235, 238, 242))
d.text((40, 22), "LION  -  assembly sample", font=F(36, True), fill=INK); d.text((40, 70), "Original design. Generated from model geometry and connector data.", font=F(18), fill=(90, 90, 90))
def dashed(p, q, col=(190, 30, 30), seg=11, gap=7, w=3):
    L = math.dist(p, q)
    if L < 4: return
    ux, uy = (q[0] - p[0]) / L, (q[1] - p[1]) / L
    for i in range(int(L // (seg + gap)) + 1):
        a = i * (seg + gap); b = min(a + seg, L); d.line([(p[0] + ux * a, p[1] + uy * a), (p[0] + ux * b, p[1] + uy * b)], fill=col, width=w)
    d.polygon([q, (q[0] - ux * 17 + uy * 8, q[1] - uy * 17 - ux * 8), (q[0] - ux * 17 - uy * 8, q[1] - uy * 17 + ux * 8)], fill=col)
def panel(x0, y0, num, title, img, dashes, labels, orient=None, prev=None, sx=0.76, note=None):
    PW, PH = 790, 600; d.rounded_rectangle([x0, y0, x0 + PW, y0 + PH], 16, fill=(255, 255, 255), outline=(100, 100, 100), width=4)
    d.rounded_rectangle([x0 + 14, y0 + 12, x0 + 70, y0 + 68], 10, fill=INK); d.text((x0 + 42, y0 + 40), str(num), font=F(36, True), fill=(255, 255, 255), anchor="mm")
    d.text((x0 + 86, y0 + 26), title, font=F(23, True), fill=INK)
    iw, ih = int(img.width * sx), int(img.height * sx); ix, iy = x0 + 14, y0 + 128; pg.paste(img.convert("RGB").resize((iw, ih)), (ix, iy)); d.rectangle([ix, iy, ix + iw, iy + ih], outline=(150, 150, 150), width=1)
    P = lambda q: (ix + q[0] * sx, iy + q[1] * sx)
    for dd in dashes: dashed(P(dd["a"]), P(dd["b"]))
    labs = sorted(labels.items(), key=lambda kv: kv[1][0]); n = len(labs)
    for i, (txt, pt) in enumerate(labs):                                       # label row above the picture, evenly spaced = no overlap
        cx = ix + (i + 0.5) * iw / max(n, 1); tw = d.textlength(txt, font=F(22, True)) + 24
        d.rounded_rectangle([cx - tw / 2, y0 + 76, cx + tw / 2, y0 + 112], 8, fill=(255, 245, 200), outline=INK, width=2); d.text((cx, y0 + 94), txt, font=F(22, True), fill=INK, anchor="mm")
        px, py = P(pt); px = min(max(px, ix + 6), ix + iw - 6); py = min(max(py, iy + 6), iy + ih - 6); d.line([(cx, y0 + 112), (px, py)], fill=INK, width=2); d.ellipse([px - 5, py - 5, px + 5, py + 5], fill=INK)
    sx2 = x0 + 14 + iw + 12; sy = y0 + 128
    if orient is not None:
        d.text((sx2, sy), "Check the shape", font=F(18, True), fill=INK); o = Image.open(orient).convert("RGB").resize((150, 150)); pg.paste(o, (sx2, sy + 28)); d.rectangle([sx2, sy + 28, sx2 + 150, sy + 178], outline=(100, 100, 100), width=2)
        d.text((sx2, sy + 184), "flat side up", font=F(16), fill=(70, 70, 70)); sy += 220
    if prev is not None:
        d.text((sx2, sy), "Built earlier", font=F(18, True), fill=INK); o = Image.open(prev).convert("RGB").resize((150, 130)); pg.paste(o, (sx2, sy + 28)); d.rectangle([sx2, sy + 28, sx2 + 150, sy + 158], outline=(100, 100, 100), width=2)
    if note: d.text((x0 + 14, y0 + PH - 30), note, font=F(16), fill=(80, 80, 80))
pos = [(30, 110), (830, 110), (30, 730), (830, 730)]; steps = MS["steps"]; k = 0
for sid in sorted(steps, key=int):
    s = steps[sid]; img = Image.open(R + f"step_{sid}.png"); lab = {IDS.get(n, n): pt for n, pt in s["labels"].items()}
    tid = MS["tiles"].get(s["conn"], {}); orient = (R + tid["orient"] + ".png") if s["key"] == "D" and "orient" in tid else None
    prev = (R + "sub_limb.png") if s["conn"] == "C1" else None
    orient_note = True
    panel(*pos[k], int(sid), s["title"], img, s["dashes"], lab, orient=orient, prev=prev, note="Dashed line = insertion path"); k += 1
sj = out + "/synthetic_cap_step.json"
if os.path.exists(sj) and k < 4:
    sd = json.load(open(sj)); img = Image.open(out + "/synthetic_cap_step.png")
    panel(*pos[k], k + 1, "Press cap X03 onto the end of the axle", img, [sd["dash"]], sd["labels"], note="Sample on a block model: the lion's thin parts could not take an axle + cap.")
pg.save(out + "/manual_page_sample.png"); print("manual page saved", k + 1, "steps")
