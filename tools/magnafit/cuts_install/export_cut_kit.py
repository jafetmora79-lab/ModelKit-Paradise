"""Planar-cut humanoid kit -> game files (blockout GLB, parts_flat GLB, kitdata JSON).
blender -b <conn>/eclipse_cuts_conn.blend -P export_cut_kit.py -- <kit_id> <conn_dir> <repo_root> <out_dir>
Inputs: the cut pieces (closed meshes, original exterior + flat graphite caps + concealed pegs/sockets) from build/cuts/<model>/conn, assembly_manual.json, connectors_applied.json.
Geometry, UVs and normals are only transformed (scale of the kit's existing production data, 180 deg about Z like the old master import, feet on Z=0, centred in X/Y), never edited.
Existing scale / forward / module order are read from scripts/<kit>_kitdata.gd so the kit keeps its size and its place in the game."""
import sys, os, json, re, math
import bpy, numpy as np
from mathutils import Vector, Matrix
kit, conn, root, out = sys.argv[sys.argv.index("--") + 1:][:4]; os.makedirs(out, exist_ok=True)
old = json.loads(re.search(r'JSON_TEXT := """(.*)"""', open(os.path.join(root, "scripts", f"{kit}_kitdata.gd")).read(), re.S).group(1))
S = float(old["scale"]); ORDER = old["assembly_order"]
MAN = json.load(open(os.path.join(conn, "assembly_manual.json"))); APP = json.load(open(os.path.join(conn, "connectors_applied.json")))["applied"]
names = [s["piece"] for s in sorted(MAN["steps"], key=lambda s: s["step"])]
comps = {o.name: o for o in bpy.context.scene.objects if o.type == 'MESH' and o.name in set(names)}; assert set(names) == set(comps), (set(names) ^ set(comps))   # the blend also holds helper objects (reference mesh): not exported
for o in comps.values(): o.data.transform(o.matrix_world); o.matrix_world = Matrix.Identity(4)
allv = np.vstack([np.array([v.co[:] for v in c.data.vertices]) for c in comps.values()]); lo, hi = allv.min(0), allv.max(0); ctr = (lo + hi) / 2; ctr[2] = lo[2]
M = Matrix.Scale(S, 4) @ Matrix.Rotation(math.pi, 4, "Z") @ Matrix.Translation(-Vector(ctr))
def to_game(p): return [round(float(x), 4) for x in (M @ Vector(p))[:]]
def dir_game(d): return [round(float(x), 4) for x in (M.to_3x3() @ Vector(d)).normalized()[:]]
for c in comps.values(): c.data.transform(M)
def module_of(n):
    if n.startswith("Torso"): return "Chassis"
    if n.startswith("Head"): return "Head"
    return n.split("_")[0] + " " + n.split("_")[1]            # Arm_L_... -> "Arm L"
mod = {n: module_of(n) for n in names}; assert set(mod.values()) <= set(ORDER), (set(mod.values()), ORDER)
mods = [m for m in ORDER if m in set(mod.values())]
def BBox(o): co = np.array([v.co[:] for v in o.data.vertices]); return co.min(0), co.max(0)
BB = {n: BBox(comps[n]) for n in names}
def export(path, objs):
    for o_ in bpy.data.objects: o_.select_set(False)
    for o_ in objs: o_.select_set(True)
    bpy.ops.export_scene.gltf(filepath=path, use_selection=True, export_format="GLB", export_image_format="NONE", export_apply=False, export_yup=True, export_vertex_color="NONE")
objs = [comps[n] for n in names]; export(os.path.join(out, f"{kit}_blockout.glb"), objs)
# ---- runners: one per module (letters in assembly order), parts numbered in build order
letters = "ABCDEFGH"; runners = {m: letters[i] for i, m in enumerate(mods)}; numbers = {}
for m in mods:
    for i, n in enumerate([n for n in names if mod[n] == m]): numbers[n] = f"{runners[m]}{i + 1:02d}"
TRAY_W, GAP, RUN_W = 17.0, 0.6, 8.2
def shelf(items, width, size_of):
    x = y = rowh = 0.0; pos = {}; maxw = 0
    for it in items:
        w, h = size_of(it)
        if x + w > width and x > 0: x = 0; y += rowh + GAP; rowh = 0
        pos[it] = (x, y); x += w + GAP; rowh = max(rowh, h); maxw = max(maxw, x)
    return pos, maxw, y + rowh
runner_pos = {}
for m in mods:
    ps = sorted([n for n in names if mod[n] == m], key=lambda p: -(BB[p][1][2] - BB[p][0][2]))
    pos, w, h = shelf(ps, RUN_W, lambda p: (BB[p][1][0] - BB[p][0][0], BB[p][1][2] - BB[p][0][2])); runner_pos[m] = (pos, max(w - GAP, 1.0), h)
order_r = sorted(mods, key=lambda m: -runner_pos[m][2]); rp, tw, th = shelf(order_r, TRAY_W, lambda m: (runner_pos[m][1] + 0.8, runner_pos[m][2] + 0.8))
rects = {}; loc = {}
for m in mods:
    ox, oy = rp[m]; pos, w, h = runner_pos[m]; rects[m] = dict(letter=runners[m], x=ox, y=-(oy + h + 0.8), w=w + 0.8, h=h + 0.8)
    for p in pos:
        px, py = pos[p]; topz = -(oy + 0.4 + py); loc[p] = Vector((ox + 0.4 + px - BB[p][0][0], -(BB[p][1][1] + BB[p][0][1]) / 2, topz - BB[p][1][2]))
for p in names: comps[p].location = loc[p]
export(os.path.join(out, f"{kit}_parts_flat.glb"), objs)
for p in names: comps[p].location = (0, 0, 0)
# ---- markers: the real concealed pegs (a = piece carrying the peg, b = socket piece); joints without a planar connector get invisible markers
markers = []; joined = set()
for a in APP:
    pa, pb = a["plus_piece"], a["minus_piece"]; base = Vector(a["mount_point"]); d = Vector(a["direction_into_minus_piece"]); r_g = round(float(a["peg_radius"] * S), 3); depth = max(a["peg_length"] * S, max(r_g, 0.03) + 0.002) / S   # the GUIDE tip is never shallower than its radius (connector_test); the real peg is unchanged
    tip = base + d * depth
    markers.append(dict(a=pa, b=pb, type="peg", valid=True, geometry=True, d=dir_game(d), r=r_g, p=to_game(base), tip=to_game(tip), base=to_game(base))); joined.add(frozenset((pa, pb)))
parent = {}
for s in MAN["steps"]:
    if s["requires"]: parent[s["piece"]] = s["requires"][0]
for n in names:
    p_ = parent.get(n)
    if p_ is None or frozenset((n, p_)) in joined: continue
    ca = (np.array(BB[n][0]) + np.array(BB[n][1])) / 2; cb = (np.array(BB[p_][0]) + np.array(BB[p_][1])) / 2
    markers.append(dict(a=n, b=p_, type="peg", valid=True, geometry=False, d=[0.0, 0.0, 1.0], r=0.04, p=[round(float(x), 4) for x in (ca + cb) / 2]))
# ---- steps per module
steps = []
for m in mods:
    ps = [n for n in names if mod[n] == m]; lines = [f"Clip {', '.join(numbers[n] for n in ps)} from runner {runners[m]}."]
    for n in ps:
        p_ = parent.get(n)
        if p_ is None: continue
        lines.append(f"Seat {numbers[n]} on {numbers[p_]}." if mod[p_] == m else f"Fit the finished {m} onto {numbers[p_]} using {numbers[n]}.")
    steps.append(dict(module=m, runner=runners[m], parts=ps, text=lines))
kd = dict(kit=kit, scale=S, forward_in_game=old.get("forward_in_game", "+x"), blueprint=bool(old.get("blueprint", True)), modules=mod, numbers=numbers,
          runners={m: dict(rects[m], parts=[n for n in names if mod[n] == m]) for m in mods}, assembly_order=mods, steps=steps, markers=markers)
json.dump(kd, open(os.path.join(out, f"{kit}.kitdata.json"), "w"), indent=1)
print("EXPORTCUT", kit, "parts", len(names), "markers", len(markers), "real pegs", sum(1 for x in markers if x["geometry"]), "order", mods)
