"""Sample instruction page from our own geometry + connections.json (Manufacturing Standard V2, section 5).
python -I tools/kitpipe/manual_page.py <outdir>   (outdir = leg_experiment.py output: renders/, connections.json, render_meta.json)
Layout: step badge, real exploded render, dashed insertion lines, part ids, 'check the shape' tile (D profile), close-up inset, 'parts assembled in step N' thumbnail."""
import sys, json, math
from PIL import Image, ImageDraw, ImageFont
out = sys.argv[1]; R = out + "/renders/"; C = json.load(open(out + "/connections.json")); M = json.load(open(out + "/render_meta.json"))["meta"]
def font(s, bold=False):
    for f in ("C:/Windows/Fonts/arialbd.ttf" if bold else "C:/Windows/Fonts/arial.ttf",): 
        try: return ImageFont.truetype(f, s)
        except Exception: pass
    return ImageFont.load_default()
W, H = 1600, 1130; pg = Image.new("RGB", (W, H), (255, 255, 255)); d = ImageDraw.Draw(pg)
INK = (30, 30, 30); GRID = (232, 236, 240)
for x in range(0, W, 24): d.line([(x, 0), (x, H)], fill=GRID)
for y in range(0, H, 24): d.line([(0, y), (W, y)], fill=GRID)
def box(x0, y0, x1, y1, w=4): d.rounded_rectangle([x0, y0, x1, y1], 18, fill=(255, 255, 255), outline=(90, 90, 90), width=w)
def badge(x, y, n): d.rounded_rectangle([x, y, x + 62, y + 62], 10, fill=INK); d.text((x + 31, y + 31), str(n), font=font(40, True), fill=(255, 255, 255), anchor="mm")
def dashed(p, q, seg=10, gap=7, w=3, col=(20, 20, 20)):
    L = math.dist(p, q); n = int(L // (seg + gap)) + 1; ux, uy = (q[0] - p[0]) / L, (q[1] - p[1]) / L
    for i in range(n):
        a = i * (seg + gap); b = min(a + seg, L); d.line([(p[0] + ux * a, p[1] + uy * a), (p[0] + ux * b, p[1] + uy * b)], fill=col, width=w)
    ax, ay = q[0], q[1]; d.polygon([(ax, ay), (ax - ux * 16 + uy * 8, ay - uy * 16 - ux * 8), (ax - ux * 16 - uy * 8, ay - uy * 16 + ux * 8)], fill=col)
ids = C["part_ids"]; conns = {c["id"]: c for c in C["connections"]}
d.text((40, 24), "LION  /  FRONT LEG (RIGHT)  -  assembly sample", font=font(34, True), fill=INK); d.text((40, 68), "Original design. Generated from model geometry + connections.json (Manufacturing Standard V2).", font=font(18), fill=(90, 90, 90))
# main panel: exploded view with insertion lines
box(30, 110, 1040, 1090); badge(48, 126, 1)
ex = Image.open(R + "after_exploded.png").convert("RGB"); sx = 980 / ex.width; ex = ex.resize((980, int(ex.height * sx))); ox, oy = 50, 190; pg.paste(ex, (ox, oy))
pts = M["after_exploded"]; sc = sx
def P(k): x, y = pts[k]; return (ox + x * sc, oy + y * sc)
for cid, col in (("C1", (200, 40, 40)), ("C2", (30, 90, 200)), ("C3", (20, 130, 60))):
    c = conns[cid]
    for k in range(len(c["pegs"])):
        t = P(f"{cid}.{k}.tip"); s = P(f"{cid}.{k}.socket"); dashed(t, s, col=col)
    t0 = P(f"{cid}.0.tip"); d.ellipse([t0[0] - 22, t0[1] - 22, t0[0] + 22, t0[1] + 22], outline=col, width=3)
    d.text((t0[0] + 26, t0[1] - 30), f'{cid}  {ids[c["child"]]} -> {ids[c["parent"]]}', font=font(22, True), fill=col)
d.text((60, 1050), "Dashed lines = insertion path (peg tip to socket). Colour = connection.  Parts shown pulled apart along their insertion axes.", font=font(17), fill=(70, 70, 70))
# right column: sequence + check-the-shape + close-ups + sub-assembly
box(1060, 110, 1570, 400); badge(1078, 126, 2)
d.text((1160, 134), "Build the limb first", font=font(26, True), fill=INK)
sub = Image.open(R + "sub_assembly.png").convert("RGB"); sub.thumbnail((300, 250)); pg.paste(sub, (1075, 195))
d.text((1385, 230), "Insert D02 and D03\ninto D01 (C2, C3),\nthen install the whole\nlimb on A01 (C1).", font=font(20), fill=INK, spacing=6)
d.text((1385, 330), "Parts assembled in step 1", font=font(15), fill=(90, 90, 90)); d.rectangle([1380, 322, 1384, 360], fill=(20, 20, 20))
# check the shape (D profile of C1)
box(1060, 420, 1570, 610); d.text((1080, 432), "Check the shape  (C1 key)", font=font(24, True), fill=INK)
cx, cy, r = 1190, 530, 58; a0 = math.acos(0.7); poly = [(cx + r * math.cos(a), cy + r * math.sin(a)) for a in [a0 + i * (2 * math.pi - 2 * a0) / 40 for i in range(41)]]
d.polygon(poly, fill=(235, 235, 235), outline=INK); d.line(poly + [poly[0]], fill=INK, width=4)
d.text((1290, 470), "Flat side of the\npeg goes to the flat\nside of the socket.\nIt only fits one way.", font=font(19), fill=INK, spacing=5)
# close-ups (x-ray) of the three joints
box(1060, 630, 1570, 1090); d.text((1080, 640), "Close-up: peg and socket (x-ray)", font=font(24, True), fill=INK)
for i, cid in enumerate(("C1", "C2", "C3")):
    im = Image.open(R + f"close_{cid}.png").convert("RGB").resize((150, 150)); pg.paste(im, (1076 + i * 160, 686)); d.rectangle([1076 + i * 160, 686, 1226 + i * 160, 836], outline=(90, 90, 90), width=2)
    c = conns[cid]; d.text((1076 + i * 160, 842), f'{cid} {c["type"]}', font=font(17, True), fill=INK)
rows = [(c["id"], ids[c["child"]], ids[c["parent"]], c["type"], f'd={c["spec"]["diameter"]}', f'depth={c["spec"]["depth"]}', "pivot" if c["articulated"] else "fixed", "needs " + ",".join(c["depends_on"]) if c["depends_on"] else "-") for c in C["connections"]]
y = 880; d.text((1076, y), "id   child  parent  type    size   depth   joint   order", font=font(16, True), fill=INK)
for r in rows: y += 30; d.text((1076, y), "   ".join(map(str, r)), font=font(16), fill=INK)
d.text((1076, y + 50), "Retaining cap (C2): small push-on cap, own part.", font=font(16), fill=INK)
d.text((1076, y + 76), "Runner: " + ", ".join(sorted(set(ids[c["child"]] for c in C["connections"]))) , font=font(16), fill=INK)
pg.save(out + "/manual_page_lion_front_leg_R.png"); print("saved")
