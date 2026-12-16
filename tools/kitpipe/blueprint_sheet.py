"""Visual review sheet for a blueprint kit (bpy workbench renders + PIL composition).

  python3 tools/kitpipe/blueprint_sheet.py <source.glb> <work dir with <name>_blueprint.glb + blueprint.json> <out.jpg> [name]
Six panels: original, all manufactured components, exploded limb, left/right limb comparison, connector + cut-surface close-up, reassembled.
"""
import sys, os, json, math
import numpy as np
import subprocess
from PIL import Image, ImageDraw, ImageFont

src, work, out = sys.argv[1:4]
name = sys.argv[4] if len(sys.argv) > 4 else "lobster_v2"
bp = json.load(open(os.path.join(work, "blueprint.json")))
GLB = os.path.join(work, f"{name}_blueprint.glb")
RES = (900, 680)


G = os.environ.get("GODOT", "godot")
SHOTS = []
def L(v): return [float(x) for x in v]
def add(out, glb, target, direction, size, offsets=None, hide=None, tint=False, w=None, h=None):
    SHOTS.append(dict(glb=glb, out=out, target=L(target), dir=L(direction), size=size, ortho=True, offsets={k: L(v) for k, v in (offsets or {}).items()}, hide=hide or [], tint=tint, w=w or RES[0], h=h or RES[1]))

import trimesh
_sc = trimesh.load(GLB); B = {n: _sc.geometry[n].bounds for n in _sc.geometry}; J = bp["joints"]
chain = {}
for j in J:
    if "Leg" in j["child"] or "Pincer" in j["child"]: chain[j["child"]] = np.array(j["axis"])
ORDER = ["Hip", "Arm", "Thigh", "Palm", "Foot", "Claw"]
def limb_parts(base): return sorted([p for p in B if p.startswith(base + "_")], key=lambda p: ORDER.index(p.rsplit("_", 1)[1]) if p.rsplit("_", 1)[1] in ORDER else 9)
def limb_axis(base):
    ps = [p for p in limb_parts(base) if p in chain]
    a = -np.mean([chain[p] for p in ps], axis=0) if ps else np.array([1.0, 0, 0]); return a / np.linalg.norm(a)    # root -> tip
def fit(ps, offs, pad=1.35):
    lo = np.min([B[p][0] + offs.get(p, 0) for p in ps], axis=0); hi = np.max([B[p][1] + offs.get(p, 0) for p in ps], axis=0); return (lo + hi) / 2, float(np.linalg.norm(hi - lo)) * 0.62 * pad
def side_view(a, lift=0.45):
    p = np.cross(a, [0, 1, 0]); p = p / np.linalg.norm(p); return p + np.array([0, lift, 0])
def centre(ps): lo = np.min([B[p][0] for p in ps], axis=0); hi = np.max([B[p][1] for p in ps], axis=0); return (lo + hi) / 2

tmp = os.path.join(work, "sheet"); os.makedirs(tmp, exist_ok=True); caps = {}
V3 = (0.9, 0.75, 1.1)
add(f"{tmp}/1.png", src, [0, 0, 0], V3, 1.35); caps[1] = "1  Original Meshy model"
add(f"{tmp}/6.png", GLB, [0, 0, 0], V3, 1.35); caps[6] = "6  Reassembled from the manufactured parts"
names = sorted(B); cols = 6 if len(B) <= 30 else 7; cell = 0.3 if len(B) <= 30 else 0.27; rows = -(-len(B) // cols); offs = {}
for i, n in enumerate(names):
    r, q = divmod(i, cols); c = (B[n][0] + B[n][1]) / 2; offs[n] = np.array([(q - (cols - 1) / 2) * cell, 0, -(r - (rows - 1) / 2) * cell * 0.9]) - c
add(f"{tmp}/2.png", GLB, [0, 0, 0], (0.0, 1.0, 0.05), max(1.55, rows * cell * 0.9 * 1.2), offs, tint=False); caps[2] = f"2  All {len(names)} manufactured components"
base = "Leg_2_L"; ps = limb_parts(base); a = limb_axis(base)
o3 = {p: a * 0.07 * i for i, p in enumerate(ps)}; c3, s3 = fit(ps, o3); add(f"{tmp}/3.png", GLB, c3, side_view(a), s3, o3, hide=[p for p in B if p not in ps]); caps[3] = "3  Exploded left middle leg: Hip, Thigh, Foot"
subs = []
for n_, b_ in enumerate(("Leg_2_L", "Leg_2_R", "Pincer_L", "Pincer_R")):
    ps = limb_parts(b_); a = limb_axis(b_); o4 = {p: a * 0.06 * i for i, p in enumerate(ps)}; c, s4 = fit(ps, o4)
    out_dir = side_view(a, 0.35) * (1 if b_.endswith("L") else -1) if b_.startswith("Leg") else np.array([-1.0 if b_.endswith("L") else 1.0, 0.45, 0.45])
    add(f"{tmp}/4_{n_}.png", GLB, c, out_dir, s4 * 1.05, o4, hide=[p for p in B if p not in ps], w=RES[0] // 2, h=RES[1] // 2); subs.append(f"{tmp}/4_{n_}.png")
caps[4] = "4  Left vs right: middle legs (top), pincers (bottom)"
base = "Leg_2_L"; ps = limb_parts(base); a = limb_axis(base); j = [x for x in J if x["child"] == ps[-1]][0]
o5 = {ps[-1]: a * 0.09}; c5, s5 = fit(ps[1:], o5, 1.1); add(f"{tmp}/5.png", GLB, c5, side_view(a, 0.5), s5, o5, hide=[p for p in B if p not in ps[1:]]); caps[5] = "5  Peg, socket tube and flat cut faces (Thigh | Foot)"
json.dump(SHOTS, open(f"{tmp}/shots.json", "w"))
subprocess.run(["xvfb-run", "-a", "-s", "-screen 0 1280x800x24", G, "--rendering-driver", "opengl3", "--path", os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", ".."), "-s", "tools/blueprint_render.gd", "--", f"{tmp}/shots.json"], check=True, capture_output=True)
W, H = RES; sheet = Image.new("RGB", (W * 3, (H + 44) * 2), (255, 255, 255)); d = ImageDraw.Draw(sheet)
try: f = ImageFont.truetype("/usr/share/fonts/truetype/dejavu/DejaVuSans-Bold.ttf", 28)
except Exception: f = ImageFont.load_default()
q4 = Image.new("RGB", RES, (236, 239, 244))
for n_, pth in enumerate(subs): q4.paste(Image.open(pth).convert("RGB"), ((n_ % 2) * (RES[0] // 2), (n_ // 2) * (RES[1] // 2)))
q4.save(f"{tmp}/4.png")
for i, k in enumerate(sorted(caps)):
    x, y = (i % 3) * W, (i // 3) * (H + 44); sheet.paste(Image.open(f"{tmp}/{k}.png").convert("RGB"), (x, y + 44)); d.text((x + 14, y + 8), caps[k], fill=(20, 20, 20), font=f)
sheet.thumbnail((2400, 1400)); sheet.save(out, quality=88); print("sheet", out, sheet.size)
