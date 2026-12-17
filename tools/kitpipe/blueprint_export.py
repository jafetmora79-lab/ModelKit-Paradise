"""Install a blueprint kit into the Godot project.
  python3 -I tools/kitpipe/blueprint_export.py <work dir> <name in work dir> <kit id> <rot180: 0|1> [project root]
Writes assets/kits/<id>/{<id>_blockout.glb, <id>_parts_flat.glb (8x8 image stubs), <id>_albedo.png} and scripts/<id>_kitdata.gd.
Game space = source * 10, feet on y=0 (rot180 turns the model half a turn about the vertical axis, as the old scorpion kit was).
Modules, part numbers, runners, steps and connector markers all come from the verified blueprint tree (blueprint.json + verify.json)."""
import sys, os, json, re
import numpy as np, trimesh
from PIL import Image

work, name, kit, rot = sys.argv[1], sys.argv[2], sys.argv[3], bool(int(sys.argv[4]))
proj = sys.argv[5] if len(sys.argv) > 5 else os.path.normpath(os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", ".."))
S = 10.0; TRAY_W, GAP, RUN_W = 17.0, 0.6, 8.2
bp = json.load(open(os.path.join(work, "blueprint.json"))); sc = trimesh.load(os.path.join(work, f"{name}_blueprint.glb"))
parts = {n: sc.geometry[n].copy() for n in sc.geometry}
img_src = Image.open(os.path.join(work, "albedo.png")).convert("RGB")
R = np.diag([-1.0, 1, -1]) if rot else np.eye(3)
allv = np.vstack([g.vertices for g in parts.values()]) @ R.T; ymin = allv[:, 1].min()
def to_game(p): q = (np.asarray(p, float) @ R.T) * S; q[..., 1] -= ymin * S; return q
def dir_game(d): v = R @ np.asarray(d, float); return v / np.linalg.norm(v)
def blender(p): return [round(float(p[0]), 4), round(float(-p[2]), 4), round(float(p[1]), 4)]      # game glTF -> Blender axes (markers are stored this way)
def bdir(d): return [round(float(d[0]), 4), round(float(-d[2]), 4), round(float(d[1]), 4)]
for g in parts.values():
    g.vertices = to_game(g.vertices)
    g.vertex_normals = (np.asarray(g.vertex_normals) @ R.T)
    if rot: g.faces = g.faces[:, ::-1] if False else g.faces                         # a proper rotation keeps winding
stub = Image.new("RGB", (8, 8), (180, 180, 180)); mat = trimesh.visual.material.PBRMaterial(baseColorTexture=stub, metallicFactor=0.0, roughnessFactor=0.6)
def write(path, offs=None):
    s = trimesh.Scene()
    for n, g in sorted(parts.items()):
        T = np.eye(4); T[:3, 3] = (offs or {}).get(n, 0)      # shelf offset goes on the node: vertices stay in model space
        s.add_geometry(trimesh.Trimesh(g.vertices, g.faces, vertex_normals=g.vertex_normals, visual=trimesh.visual.TextureVisuals(uv=g.visual.uv, material=mat), process=False), node_name=n, geom_name=n, transform=T)
    s.export(path)
# ---- modules, runners, numbers
def module_of(p):
    t = p.split("_")
    if t[0] == "Chassis": return "Chassis"
    if t[0] == "Tail": return "Tail"
    if t[0] == "Pincer": return f"Pincer {t[1]}"
    return f"Leg {t[1]} {t[2]}"
mods = sorted({module_of(p) for p in parts}, key=lambda m: (0 if m == "Chassis" else 1 if m.startswith("Pincer") else 2 if m.startswith("Leg") else 3, m))
letters = "ABCDEFGHIJKLMNOPQRSTUVWXYZ"; runner = {m: letters[i] for i, m in enumerate(mods)}
BB = {p: g.bounds for p, g in parts.items()}
def shelf(items, width, size_of):
    x = y = rowh = 0.0; pos = {}; maxw = 0
    for it in items:
        w, h = size_of(it)
        if x + w > width and x > 0: x = 0; y += rowh + GAP; rowh = 0
        pos[it] = (x, y); x += w + GAP; rowh = max(rowh, h); maxw = max(maxw, x)
    return pos, maxw, y + rowh
rpos = {}
for m in mods:
    ps = sorted([p for p in parts if module_of(p) == m], key=lambda p: -(BB[p][1][1] - BB[p][0][1]))
    pos, w, h = shelf(ps, RUN_W, lambda p: (BB[p][1][0] - BB[p][0][0], BB[p][1][1] - BB[p][0][1])); rpos[m] = (pos, max(w - GAP, 1.0), h)
order_r = sorted(mods, key=lambda m: -rpos[m][2]); rp, tw, th = shelf(order_r, TRAY_W, lambda m: (rpos[m][1] + 0.8, rpos[m][2] + 0.8))
numbers = {}; runners = {}; offs = {}
for m in mods:
    ox, oy = rp[m]; pos, w, h = rpos[m]; runners[m] = dict(letter=runner[m], x=ox, y=-(oy + h + 0.8), w=w + 0.8, h=h + 0.8, parts=[])
    for n, p in enumerate(sorted(pos, key=lambda p: (pos[p][1], pos[p][0])), 1):
        px, py = pos[p]; numbers[p] = f"{runner[m]}{n:02d}"; runners[m]["parts"].append(p)
        lo, hi = BB[p]; topy = -(oy + 0.4 + py)
        offs[p] = np.array([ox + 0.4 + px - lo[0], topy - hi[1], -(lo[2] + hi[2]) / 2])
out = os.path.join(proj, "assets", "kits", kit); os.makedirs(out, exist_ok=True)
write(os.path.join(out, f"{kit}_blockout.glb")); write(os.path.join(out, f"{kit}_parts_flat.glb"), offs)
img_src.save(os.path.join(out, f"{kit}_albedo.png"), optimize=True)
# ---- markers (verified peg/socket connectors, Blender axes of game space)
markers = []; parent_of = {}
for j in bp["joints"]:
    base = to_game(j["point"]); d = dir_game(j["axis"]); tip = base + d * j["length"] * S
    markers.append(dict(a=j["child"], b=j["parent"], type="peg", valid=True, geometry=True, d=bdir(d), r=round(j["radius"] * S, 3), p=blender(to_game(j.get("socket", j["point"]))), tip=blender(tip), base=blender(base)))
    parent_of[j["child"]] = j["parent"]
# ---- steps from the tree: per module, parts clipped, then each part plugged into its parent; the module root fits onto the rest
def depth(p): return 0 if p not in parent_of else 1 + depth(parent_of[p])
steps = []
for m in mods:
    ps = sorted([p for p in parts if module_of(p) == m], key=lambda p: (depth(p), numbers[p]))
    lines = [f"Clip {', '.join(sorted(numbers[p] for p in ps))} from runner {runner[m]}."]; modline = ""
    for p in ps:
        q = parent_of.get(p)
        if q is None: continue
        if module_of(q) == m: lines.append(f"Plug {numbers[p]} into {numbers[q]} (round peg).")
        else: modline = f"Fit the finished {m} onto {numbers[q]} using {numbers[p]}'s round peg."
    if modline: lines.append(modline)
    steps.append(dict(module=m, runner=runner[m], parts=ps, text=lines))
kd = dict(kit=kit, scale=S, forward_in_game="+x", blueprint=True, modules={p: module_of(p) for p in parts}, numbers=numbers, runners=runners, assembly_order=mods, steps=steps, markers=markers)
text = json.dumps(kd, separators=(",", ":")); assert '"""' not in text
cls = "".join(w.capitalize() for w in kit.split("_")) + "KitData"
open(os.path.join(proj, "scripts", f"{kit}_kitdata.gd"), "w").write(f'class_name {cls}\nextends RefCounted\n## Generated by tools/kitpipe/blueprint_export.py (blueprint V2) - do not edit by hand.\n\nconst JSON_TEXT := """{text}"""\n')
print("exported", kit, len(parts), "parts,", len(markers), "markers, modules", mods)
