"""Install the cut Ironjaw as a blueprint kit.  python -I tools/ironjaw/export_game.py
Reads source/ironjaw/{ironjaw_parts.glb,report.json} (made by cut.py), source/ironjaw/legs/ (made by armor.py, one run per
leg: armour plates and inner frames; body.py adds the chassis inner frame) and the texture of source/meshy/ironjaw.glb; writes
assets/kits/ironjaw/ and scripts/ironjaw_kitdata.gd.  Geometry is copied as cut; cut faces point at one dark texel."""
import json, struct, io, os, re, collections
import numpy as np
from PIL import Image
S = 6.3; TRAY_W, GAP, RUN_W = 17.0, 0.6, 8.2; kit = "ironjaw"
def load(p):
    b = open(p, "rb").read(); n = struct.unpack("<I", b[12:16])[0]; return json.loads(b[20:20+n]), b[28+n:]
def acc(j, bn, i):
    a = j["accessors"][i]; v = j["bufferViews"][a["bufferView"]]; o = v.get("byteOffset", 0) + a.get("byteOffset", 0)
    k = {"SCALAR": 1, "VEC2": 2, "VEC3": 3}[a["type"]]; dt = np.dtype({5126: "<f4", 5123: "<u2", 5125: "<u4"}[a["componentType"]])
    size = k*dt.itemsize; st = v.get("byteStride", size)
    raw = np.frombuffer(bn, np.uint8, count=st*(a["count"]-1)+size, offset=o)
    return raw[(np.arange(a["count"])[:, None]*st + np.arange(size)[None]).ravel()].view(dt).reshape(a["count"], k)
# ---- texture, and the darkest calm texel for the cut faces
sj, sb = load("source/meshy/ironjaw.glb")
bv = sj["bufferViews"][sj["images"][sj["textures"][sj["materials"][0]["pbrMetallicRoughness"]["baseColorTexture"]["index"]]["source"]]["bufferView"]]
tex = Image.open(io.BytesIO(sb[bv.get("byteOffset", 0):bv.get("byteOffset", 0) + bv["byteLength"]])).convert("RGB")
a = np.asarray(tex, float); W = 16; h, w = a.shape[0]//W, a.shape[1]//W; t = a[:h*W, :w*W].reshape(h, W, w, W, 3)
mean = t.mean((1, 3)); score = t.std((1, 3)).sum(-1)*4 + np.abs(mean - [34, 38, 48]).sum(-1)
by, bx = np.unravel_index(score.argmin(), score.shape); CAP_UV = np.array([(bx + .5)*W/a.shape[1], (by + .5)*W/a.shape[0]])
print("cut face texel colour", mean[by, bx].round())
score = t.std((1, 3)).sum(-1)*4 + np.abs(mean - [105, 110, 118]).sum(-1)                        # piston rods
my, mx = np.unravel_index(score.argmin(), score.shape); METAL_UV = np.array([(mx + .5)*W/a.shape[1], (my + .5)*W/a.shape[0]])
# ---- parts in game space: nose +x, feet on y = 0
R = json.load(open("source/ironjaw/report.json"))
def rot(v): return np.stack([v[..., 2], v[..., 1], -v[..., 0]], -1)                  # source glTF -> game
raw = {}
LEGS = ["Front_L", "Front_R", "Rear_L", "Rear_R"]
def nodes_of():                                            # later files replace parts of the same name
    for path in ["source/ironjaw/ironjaw_parts.glb"] + [f"source/ironjaw/legs/{l}.glb" for l in LEGS + ["Body"]]:
        pj, pb = load(path)
        for n in pj["nodes"]:
            if "mesh" in n: yield pj, pb, n
for pj, pb, n in nodes_of():
    assert not any(k in n for k in ("translation", "rotation", "scale", "matrix")), n["name"]
    chunks = []
    for pr in pj["meshes"][n["mesh"]]["primitives"]:
        I = acc(pj, pb, pr["indices"]).ravel().astype(int); at = pr["attributes"]
        P = acc(pj, pb, at["POSITION"]).astype(float)[I].reshape(-1, 3, 3); N = acc(pj, pb, at["NORMAL"]).astype(float)[I].reshape(-1, 3, 3)
        mat = pj["materials"][pr["material"]]["name"]
        U = np.tile(CAP_UV if mat == "cap" else METAL_UV, (len(P), 3, 1)) if mat in ("cap", "metal") else acc(pj, pb, at["TEXCOORD_0"]).astype(float)[I].reshape(-1, 3, 2)
        chunks.append((P, N, U))
    raw[n["name"]] = tuple(np.concatenate([c[k] for c in chunks]) for k in range(3))
ymin = min(rot(v[0])[..., 1].min() for v in raw.values())
def to_game(p): q = rot(np.asarray(p, float))*S; q[..., 1] -= ymin*S; return q
def rename(n):
    if n.startswith(("Front_", "Rear_")): return "Leg_" + n
    return {"Armour_Front": "Chassis_Armour_Front", "Armour_Rear": "Chassis_Armour_Rear", "Flank_L": "Chassis_Flank_L", "Flank_R": "Chassis_Flank_R",
            "Cockpit": "Chassis_Cockpit", "Head": "Head_Skull", "Jaw": "Head_Jaw", "Neck": "Head_Neck"}.get(n, n)
parts = {rename(n.replace("_frame", "")).replace("_plate", "_Plate"): (to_game(P), rot(N), U) for n, (P, N, U) in raw.items()}; assert len(parts) == 46, sorted(parts)
def module_of(p):
    t = p.split("_")
    if t[0] == "Leg": return f"{t[1]} Leg {t[2]}"
    return t[0]
mods = ["Chassis", "Head", "Front Leg L", "Front Leg R", "Rear Leg L", "Rear Leg R", "Tail"]
assert {module_of(p) for p in parts} == set(mods), {module_of(p) for p in parts}
# ---- connectors (Blender axes of game space)
def from_blender(v): return np.array([v[0], v[2], -v[1]])
def bl(p): return [round(float(p[0]), 4), round(float(-p[2]), 4), round(float(p[1]), 4)]
markers = []; parent_of = {}
for j in R["joints"]:
    g = j["peg"]; assert g, j
    pt = to_game(from_blender(g["point"])); d = rot(from_blender(g["axis"])); tip = pt + d*g["depth"]*S
    markers.append(dict(a=rename(j["child"]), b=rename(j["parent"]), type="peg", valid=True, geometry=True, d=bl(d), r=round(g["radius"]*S, 3), p=bl(pt), tip=bl(tip), base=bl(pt)))
    parent_of[rename(j["child"])] = rename(j["parent"])
plates = set()
for l in LEGS:                                             # armour plates sit on a peg of their frame
    for g in json.load(open(f"source/ironjaw/legs/{l}.json")):
        pt = to_game(from_blender(g["point"])); d = -rot(from_blender(g["axis"])); tip = pt + d*g["depth"]*S
        c, q = rename(g["child"]).replace("_plate", "_Plate"), rename(g["parent"].replace("_frame", ""))
        markers.append(dict(a=c, b=q, type="peg", valid=True, geometry=True, d=bl(d), r=round(g["radius"]*S, 3), p=bl(pt), tip=bl(tip), base=bl(pt)))
        parent_of[c] = q; plates.add(c)
# ---- runners, numbers, steps
BB = {p: (v[0].reshape(-1, 3).min(0), v[0].reshape(-1, 3).max(0)) for p, v in parts.items()}
runner = {m: "ABCDEFGHIJ"[i] for i, m in enumerate(mods)}
def shelf(items, width, size_of):
    x = y = rowh = 0.0; pos = {}; maxw = 0
    for it in items:
        w_, h_ = size_of(it)
        if x + w_ > width and x > 0: x = 0; y += rowh + GAP; rowh = 0
        pos[it] = (x, y); x += w_ + GAP; rowh = max(rowh, h_); maxw = max(maxw, x)
    return pos, maxw, y + rowh
rpos = {}
for m in mods:
    ps = sorted([p for p in parts if module_of(p) == m], key=lambda p: -(BB[p][1][1] - BB[p][0][1]))
    pos, w_, h_ = shelf(ps, RUN_W, lambda p: (BB[p][1][0] - BB[p][0][0], BB[p][1][1] - BB[p][0][1])); rpos[m] = (pos, max(w_ - GAP, 1.0), h_)
rp, _, _ = shelf(sorted(mods, key=lambda m: -rpos[m][2]), TRAY_W, lambda m: (rpos[m][1] + 0.8, rpos[m][2] + 0.8))
numbers = {}; runners = {}; offs = {}
for m in mods:
    ox, oy = rp[m]; pos, w_, h_ = rpos[m]; runners[m] = dict(letter=runner[m], x=float(ox), y=float(-(oy + h_ + 0.8)), w=float(w_ + 0.8), h=float(h_ + 0.8), parts=[])
    for k, p in enumerate(sorted(pos, key=lambda p: (pos[p][1], pos[p][0])), 1):
        px, py = pos[p]; numbers[p] = f"{runner[m]}{k:02d}"; runners[m]["parts"].append(p)
        lo, hi = BB[p]; offs[p] = [float(ox + 0.4 + px - lo[0]), float(-(oy + 0.4 + py) - hi[1]), float(-(lo[2] + hi[2]) / 2)]
def depth(p): return 0 if p not in parent_of else 1 + depth(parent_of[p])
steps = []
for m in mods:                                             # the side panels go on before the rear chassis (slide test)
    ps = sorted([p for p in parts if module_of(p) == m], key=lambda p: (p in plates, depth(p), p == "Chassis_Rear", numbers[p]))
    if m == "Chassis": ps.sort(key=lambda p: 2 if p == "Chassis_Rear" or parent_of.get(p) == "Chassis_Rear" else 1 if depth(p) else 0)
    lines = [f"Clip {', '.join(sorted(numbers[p] for p in ps))} from runner {runner[m]}."]; modline = ""
    for p in ps:
        q = parent_of.get(p)
        if q is None: continue
        if module_of(q) == m: lines.append(f"Plug {numbers[p]} into {numbers[q]} (round peg).")
        else: modline = f"Fit the finished {m} onto {numbers[q]} using {numbers[p]}'s round peg."
    if modline: lines.append(modline)
    steps.append(dict(module=m, runner=runner[m], parts=ps, text=lines))
kd = dict(kit=kit, scale=S, forward_in_game="+x", blueprint=True, modules={p: module_of(p) for p in parts}, numbers=numbers, runners=runners, assembly_order=mods, steps=steps, markers=markers)
# ---- files
stub = io.BytesIO(); Image.new("RGB", (8, 8), (180, 180, 180)).save(stub, "PNG"); stub = stub.getvalue()
def write(path, offsets):
    views = []; accs = []; meshes = []; nodes = []; blob = bytearray()
    def view(data, target=None):
        while len(blob) % 4: blob.append(0)
        v = dict(buffer=0, byteOffset=len(blob), byteLength=len(data))
        if target: v["target"] = target
        blob.extend(data); views.append(v); return len(views)-1
    img = view(stub)
    def add(arr, typ, ct, target):
        a_ = dict(bufferView=view(arr.tobytes(), target), componentType=ct, count=len(arr), type=typ)
        if typ == "VEC3": a_["min"] = arr.min(0).tolist(); a_["max"] = arr.max(0).tolist()
        accs.append(a_); return len(accs)-1
    for n in sorted(parts):
        P, N, U = parts[n]
        rows = np.concatenate([P, N, U], axis=2).reshape(-1, 8).astype("<f4"); u, inv = np.unique(rows, axis=0, return_inverse=True)
        at = dict(POSITION=add(u[:, :3].copy(), "VEC3", 5126, 34962), NORMAL=add(u[:, 3:6].copy(), "VEC3", 5126, 34962), TEXCOORD_0=add(u[:, 6:].copy(), "VEC2", 5126, 34962))
        meshes.append(dict(name=n, primitives=[dict(attributes=at, indices=add(inv.reshape(-1).astype("<u4"), "SCALAR", 5125, 34963), material=0, mode=4)]))
        node = dict(name=n, mesh=len(meshes)-1)
        if n in offsets: node["translation"] = offsets[n]
        nodes.append(node)
    nodes.append(dict(name="world", children=list(range(len(meshes)))))
    while len(blob) % 4: blob.append(0)
    out = dict(asset=dict(version="2.0"), scene=0, scenes=[dict(nodes=[len(nodes)-1])], nodes=nodes, meshes=meshes, accessors=accs, bufferViews=views,
               materials=[dict(name="kit", pbrMetallicRoughness=dict(baseColorTexture=dict(index=0), metallicFactor=0.0, roughnessFactor=0.6))],
               textures=[dict(source=0)], images=[dict(bufferView=img, mimeType="image/png")], buffers=[dict(byteLength=len(blob))])
    t_ = json.dumps(out, separators=(",", ":")).encode(); t_ += b" " * (-len(t_) % 4)
    open(path, "wb").write(struct.pack("<4sII", b"glTF", 2, 28+len(t_)+len(blob)) + struct.pack("<I4s", len(t_), b"JSON") + t_ + struct.pack("<I4s", len(blob), b"BIN\0") + bytes(blob))
out = f"assets/kits/{kit}"; os.makedirs(out, exist_ok=True)
write(f"{out}/{kit}_blockout.glb", {}); write(f"{out}/{kit}_parts_flat.glb", offs); tex.save(f"{out}/{kit}_albedo.png", optimize=True)
text = json.dumps(kd, separators=(",", ":")); assert '"""' not in text
open(f"scripts/{kit}_kitdata.gd", "w", newline="\n").write(f'class_name IronjawKitData\nextends RefCounted\n## Generated by tools/ironjaw/export_game.py - do not edit by hand.\n\nconst JSON_TEXT := """{text}"""\n')
for f in os.listdir(out): print(f, os.path.getsize(f"{out}/{f}")//1024, "KB")
print("exported", len(parts), "parts,", len(markers), "markers")
