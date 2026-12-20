"""Compose per-part audit tiles into compact sheets. python compose_audit.py <audit_dir> <out_dir> [status.json]"""
import sys, os, json
from PIL import Image, ImageDraw
ad, out = sys.argv[1:3]; st = json.load(open(sys.argv[3])) if len(sys.argv) > 3 else {}
m = json.load(open(os.path.join(ad, "metrics.json"))); names = list(m)
T = 150; PER = 14; COL = {"PASS": (60, 170, 90), "REVIEW": (230, 170, 40), "FAIL": (220, 60, 60)}
for si in range(0, len(names), PER):
    chunk = names[si:si+PER]; rows = (len(chunk) + 1) // 2
    sh = Image.new("RGB", (2 * (4 * T + 6) + 6, rows * (T + 16) + 4), (28, 29, 34)); d = ImageDraw.Draw(sh)
    for i, n in enumerate(chunk):
        x0 = 6 + (i % 2) * (4 * T + 12); y0 = 4 + (i // 2) * (T + 16)
        s = st.get(n, {}).get("status", "")
        d.text((x0, y0), "%02d %s  %s" % (si + i + 1, n, s), fill=COL.get(s, (220, 220, 220)))
        for j, v in enumerate(("ext", "int", "under", "clay")):
            im = Image.open(os.path.join(ad, "%s_%s.png" % (n, v))).convert("RGB").resize((T, T))
            sh.paste(im, (x0 + j * T, y0 + 13))
        if s: d.rectangle([x0 - 2, y0 + 12, x0 + 4 * T, y0 + 13 + T], outline=COL[s], width=2)
    sh.save(os.path.join(out, "audit_sheet_%d.jpg" % (si // PER + 1)), quality=82)
print("sheets", (len(names) + PER - 1) // PER)
