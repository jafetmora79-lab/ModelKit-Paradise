"""NEURAL FRAME stage 7: install the connected kit in the game (after tools/dino/export_game.py).
  python -I tools/mecha/nf_export.py <conn_dir> <source.glb> <kit_id>
Reads <conn_dir>/{parts.glb,report.json} (nf_connect.py then nf_order.py) and the albedo of the Meshy GLB; writes
assets/kits/<id>/{id}_blockout.glb, {id}_parts_flat.glb (8x8 image stub), {id}_albedo.png and scripts/<id>_kitdata.gd.
Geometry, UVs and normals are copied as cut. Game space: the mecha faces -z (towards the bench camera), feet on y = 0."""
import json, struct, io, os, sys
import numpy as np
from PIL import Image
S = 2.6; TRAY_W, GAP, RUN_W = 17.0, 0.6, 8.2
D, SRC, kit = sys.argv[1], sys.argv[2], sys.argv[3]
SKEL = os.path.join(os.path.dirname(os.path.abspath(D)), "skeleton.json")        # nf_segment.py, next to the conn dir
def load(p):
    b = open(p, "rb").read(); n = struct.unpack("<I", b[12:16])[0]; return json.loads(b[20:20 + n]), b[28 + n:]
def acc(j, bn, i):
    a = j["accessors"][i]; v = j["bufferViews"][a["bufferView"]]; o = v.get("byteOffset", 0) + a.get("byteOffset", 0)
    k = {"SCALAR": 1, "VEC2": 2, "VEC3": 3}[a["type"]]; dt = np.dtype({5126: "<f4", 5123: "<u2", 5125: "<u4"}[a["componentType"]])
    size = k * dt.itemsize; st = v.get("byteStride", size)
    raw = np.frombuffer(bn, np.uint8, count=st * (a["count"] - 1) + size, offset=o)
    return raw[(np.arange(a["count"])[:, None] * st + np.arange(size)[None]).ravel()].view(dt).reshape(a["count"], k)
sj, sb = load(SRC)
bv = sj["bufferViews"][sj["images"][sj["textures"][sj["materials"][0]["pbrMetallicRoughness"]["baseColorTexture"]["index"]]["source"]]["bufferView"]]
tex = Image.open(io.BytesIO(sb[bv.get("byteOffset", 0):bv.get("byteOffset", 0) + bv["byteLength"]])).convert("RGB")
R = json.load(open(f"{D}/report.json"))
def rot(v): return np.stack([-v[..., 0], v[..., 1], -v[..., 2]], -1)      # glTF (faces +z) -> game (faces -z)
raw = {}
pj, pb = load(f"{D}/parts.glb")
for n in pj["nodes"]:
    if "mesh" not in n: continue
    assert not any(k in n for k in ("translation", "rotation", "scale", "matrix")), n["name"]
    chunks = []
    for pr in pj["meshes"][n["mesh"]]["primitives"]:
        I = acc(pj, pb, pr["indices"]).ravel().astype(int); at = pr["attributes"]
        chunks.append(tuple(acc(pj, pb, at[k]).astype(float)[I].reshape(-1, 3, w) for k, w in (("POSITION", 3), ("NORMAL", 3), ("TEXCOORD_0", 2))))
    raw[n["name"]] = tuple(np.concatenate([c[k] for c in chunks]) for k in range(3))
ymin = min(v[0][..., 1].min() for v in raw.values())
def to_game(p): q = rot(np.asarray(p, float)) * S; q[..., 1] -= ymin * S; return q
parts = {n: (to_game(P), rot(N), U) for n, (P, N, U) in raw.items()}
assert set(parts) == set(R["modules"]), "parts.glb and report.json disagree"
tree = {j["child"]: j["parent"] for j in R["joints"]}
def module_of(p): return R["modules"][p]
ORDER = ["Chassis", "Leg R", "Leg L", "Arm R", "Arm L", "Head"]
mods = [m for m in ORDER if m in set(R["modules"].values())]
assert set(R["modules"].values()) == set(mods), set(R["modules"].values())
assert set(R["order"]) == set(tree), "run nf_order.py after nf_connect.py"
# ---- connectors (Blender axes -> glTF -> game)
def from_blender(v): return np.array([v[0], v[2], -v[1]])
def bl(p): return [round(float(p[0]), 4), round(float(-p[2]), 4), round(float(p[1]), 4)]   # game -> Blender axes, as the other kits
markers = []; parent_of = {}; kind_of = {}
for j in R["joints"]:
    g = j["peg"]; assert g, j
    for q in [g["point"]] + g["second"]:
        pt = to_game(from_blender(q)); d = rot(from_blender(g["axis"])); tip = pt + d * g["depth"] * S
        markers.append(dict(a=j["child"], b=j["parent"], type=g["shape"], valid=True, geometry=True, d=bl(d), r=round(g["marker_radius"] * S, 3), p=bl(pt), tip=bl(tip), base=bl(pt)))
    parent_of[j["child"]] = j["parent"]; kind_of[j["child"]] = (g["shape"], g["count"])
# ---- runners, numbers, steps
BB = {p: (v[0].reshape(-1, 3).min(0), v[0].reshape(-1, 3).max(0)) for p, v in parts.items()}
runner = {m: "ABCDEFGHIJKL"[i] for i, m in enumerate(mods)}
def shelf(items, width, size_of):
    x = y = rowh = 0.0; pos = {}; maxw = 0
    for it in items:
        w_, h_ = size_of(it)
        if x + w_ > width and x > 0: x = 0; y += rowh + GAP; rowh = 0
        pos[it] = (x, y); x += w_ + GAP; rowh = max(rowh, h_); maxw = max(maxw, x)
    return pos, maxw, y + rowh
rank = {p: k for k, p in enumerate(R["order"])}
def build_sequence(m):
    seq = []
    for p in sorted([p for p in parts if module_of(p) == m], key=lambda p: rank.get(p, -1)):
        for x in (parent_of.get(p), p):
            if x and module_of(x) == m and x not in seq: seq.append(x)
    return seq
rpos = {}
for m in mods:
    ps = sorted([p for p in parts if module_of(p) == m], key=lambda p: -(BB[p][1][1] - BB[p][0][1]))
    pos, w_, h_ = shelf(ps, RUN_W, lambda p: (BB[p][1][0] - BB[p][0][0], BB[p][1][1] - BB[p][0][1])); rpos[m] = (pos, max(w_ - GAP, 1.0), h_)
rp, _, _ = shelf(sorted(mods, key=lambda m: -rpos[m][2]), TRAY_W, lambda m: (rpos[m][1] + 0.8, rpos[m][2] + 0.8))
numbers = {}; runners = {}; offs = {}
for m in mods:
    ox, oy = rp[m]; pos, w_, h_ = rpos[m]; runners[m] = dict(letter=runner[m], x=float(ox), y=float(-(oy + h_ + 0.8)), w=float(w_ + 0.8), h=float(h_ + 0.8), parts=[])
    for k, p in enumerate(build_sequence(m), 1):
        px, py = pos[p]; numbers[p] = f"{runner[m]}{k:02d}"; runners[m]["parts"].append(p)
        lo, hi = BB[p]; offs[p] = [float(ox + 0.4 + px - lo[0]), float(-(oy + 0.4 + py) - hi[1]), float(-(lo[2] + hi[2]) / 2)]
assert len(numbers) == len(parts), "a piece missed its number"
HOW = {"tpin": "T-pin", "axle": "axle joint", "peg": "round peg"}
def how(p): k, c = kind_of[p]; return ("two T-pins" if k == "tpin" and c > 1 else HOW[k])
steps = []
for m in mods:
    ps = sorted([p for p in parts if module_of(p) == m], key=lambda p: (rank.get(p, -1), numbers[p]))
    lines = [f"Clip {', '.join(sorted(numbers[p] for p in ps))} from runner {runner[m]}."]; modline = ""
    for p in ps:
        q = parent_of.get(p)
        if q is None: continue
        if module_of(q) == m: lines.append(f"Plug {numbers[p]} into {numbers[q]} ({how(p)}).")
        else: modline = f"Fit the finished {m} onto {numbers[q]} with {numbers[p]}'s {how(p)}."
    if modline: lines.append(modline)
    steps.append(dict(module=m, runner=runner[m], parts=ps, text=lines))
kd = dict(kit=kit, scale=S, forward_in_game="-z", blueprint=True, modules={p: module_of(p) for p in parts}, numbers=numbers, runners=runners,
          assembly_order=mods, steps=steps, markers=markers)
# ---- files
stub = io.BytesIO(); Image.new("RGB", (8, 8), (180, 180, 180)).save(stub, "PNG"); stub = stub.getvalue()
def write(path, offsets):
    views = []; accs = []; meshes = []; nodes = []; blob = bytearray()
    def view(data, target=None):
        while len(blob) % 4: blob.append(0)
        v = dict(buffer=0, byteOffset=len(blob), byteLength=len(data))
        if target: v["target"] = target
        blob.extend(data); views.append(v); return len(views) - 1
    img = view(stub)
    def add(arr, typ, ct, target):
        a_ = dict(bufferView=view(arr.tobytes(), target), componentType=ct, count=len(arr), type=typ)
        if typ == "VEC3": a_["min"] = arr.min(0).tolist(); a_["max"] = arr.max(0).tolist()
        accs.append(a_); return len(accs) - 1
    for n in sorted(parts):
        P, N, U = parts[n]
        rows = np.concatenate([P, N, U], axis=2).reshape(-1, 8).astype("<f4"); u, inv = np.unique(rows, axis=0, return_inverse=True)
        at = dict(POSITION=add(u[:, :3].copy(), "VEC3", 5126, 34962), NORMAL=add(u[:, 3:6].copy(), "VEC3", 5126, 34962), TEXCOORD_0=add(u[:, 6:].copy(), "VEC2", 5126, 34962))
        meshes.append(dict(name=n, primitives=[dict(attributes=at, indices=add(inv.reshape(-1).astype("<u4"), "SCALAR", 5125, 34963), material=0, mode=4)]))
        node = dict(name=n, mesh=len(meshes) - 1)
        if n in offsets: node["translation"] = offsets[n]
        nodes.append(node)
    nodes.append(dict(name="world", children=list(range(len(meshes)))))
    while len(blob) % 4: blob.append(0)
    out = dict(asset=dict(version="2.0"), scene=0, scenes=[dict(nodes=[len(nodes) - 1])], nodes=nodes, meshes=meshes, accessors=accs, bufferViews=views,
               materials=[dict(name="kit", pbrMetallicRoughness=dict(baseColorTexture=dict(index=0), metallicFactor=0.0, roughnessFactor=0.6))],
               textures=[dict(source=0)], images=[dict(bufferView=img, mimeType="image/png")], buffers=[dict(byteLength=len(blob))])
    t_ = json.dumps(out, separators=(",", ":")).encode(); t_ += b" " * (-len(t_) % 4)
    open(path, "wb").write(struct.pack("<4sII", b"glTF", 2, 28 + len(t_) + len(blob)) + struct.pack("<I4s", len(t_), b"JSON") + t_ + struct.pack("<I4s", len(blob), b"BIN\0") + bytes(blob))
out = f"assets/kits/{kit}"; os.makedirs(out, exist_ok=True)
write(f"{out}/{kit}_blockout.glb", {}); write(f"{out}/{kit}_parts_flat.glb", offs); tex.save(f"{out}/{kit}_albedo.png", optimize=True)
text = json.dumps(kd, separators=(",", ":")); assert '"""' not in text
open(f"scripts/{kit}_kitdata.gd", "w", newline="\n").write(f'class_name {kit.capitalize()}KitData\nextends RefCounted\n## Generated by tools/mecha/nf_export.py - do not edit by hand.\n\nconst JSON_TEXT := """{text}"""\n')
# ---- humanoid articulation: pivots on the segmentation skeleton, positive angles mean the same on both sides
sk = json.load(open(SKEL))
def piv(b): return [round(float(x), 4) for x in to_game(from_blender(np.array(b, float)))]
X, Y = [1.0, 0.0, 0.0], [0.0, 1.0, 0.0]
def A_(axis, mn, mx, label, mirror=1): return dict(axis=axis, min=mn, max=mx, label=label, mirror=mirror)
def owned(*pre): return sorted(p for p in parts if p.startswith(pre))
J = [dict(id="Torso:waist", module="Torso", kind="waist", parent="", side="", pivot=piv(sk["waist"]),
          axes=[A_(Y, -40, 40, "twist left / right", -1), A_([-1.0, 0.0, 0.0], -15, 30, "lean back / forward")], parts=owned("Torso_")),
     dict(id="Head:neck", module="Head", kind="h_neck", parent="Torso:waist", side="", pivot=piv(sk["neck"]),
          axes=[A_(Y, -60, 60, "turn left / right", -1), A_(X, -30, 30, "look down / up")], parts=owned("Head"))]
for sd in ("R", "L"):
    out_ = [0.0, 0.0, 1.0 if sd == "R" else -1.0]          # game: the mecha's right side is +x
    tw = [0.0, 1.0 if sd == "R" else -1.0, 0.0]
    j_ = sk[sd]; arm, leg = "Arm " + sd, "Leg " + sd
    J += [dict(id=arm + ":shoulder", module=arm, kind="h_shoulder", parent="Torso:waist", side=sd, pivot=piv(j_["shoulder"]),
               axes=[A_(X, -60, 150, "swing back / forward"), A_(out_, -10, 100, "raise out")], parts=owned(f"Arm_{sd}_Upper")),
          dict(id=arm + ":elbow", module=arm, kind="h_elbow", parent=arm + ":shoulder", side=sd, pivot=piv(j_["elbow"]),
               axes=[A_(X, -5, 135, "bend"), A_(tw, -60, 60, "twist")], parts=owned(f"Arm_{sd}_Fore")),
          dict(id=arm + ":wrist", module=arm, kind="wrist", parent=arm + ":elbow", side=sd, pivot=piv(j_["wrist"]),
               axes=[A_(X, -45, 45, "bend"), A_(tw, -80, 80, "twist")], parts=owned(f"Arm_{sd}_Hand")),
          dict(id=leg + ":hip", module=leg, kind="h_hip", parent="", side=sd, pivot=piv(j_["hip"]),
               axes=[A_(X, -40, 100, "swing back / forward"), A_(out_, -10, 50, "spread out")], parts=owned(f"Leg_{sd}_Thigh")),
          dict(id=leg + ":knee", module=leg, kind="h_knee", parent=leg + ":hip", side=sd, pivot=piv(j_["knee"]),
               axes=[A_([-1.0, 0.0, 0.0], -5, 130, "bend")], parts=owned(f"Leg_{sd}_Shin")),
          dict(id=leg + ":ankle", module=leg, kind="h_ankle", parent=leg + ":knee", side=sd, pivot=piv(j_["ankle"]),
               axes=[A_(X, -35, 35, "toe down / up"), A_(out_, -15, 15, "roll")], parts=owned(f"Leg_{sd}_Foot"))]
art = dict(joints=J, body=sorted(set(parts) - {p for j in J for p in j["parts"]}))
assert all(p.startswith("Pelvis") for p in art["body"]), art["body"]
json.dump(art, open(f"tools/mecha/kits/{kit}_articulation.json", "w"), indent=1)
ap = "scripts/articulation_data.gd"; at = open(ap, encoding="utf-8").read(); k0 = at.index('"""') + 3; k1 = at.rindex('"""')
allj = json.loads(at[k0:k1]); allj[kit] = art
open(ap, "w", encoding="utf-8", newline="\n").write(at[:k0] + json.dumps(allj, separators=(",", ":")) + at[k1:])
print("articulation:", len(J), "joints, body", art["body"])
for f in sorted(os.listdir(out)): print(f, os.path.getsize(f"{out}/{f}") // 1024, "KB")
H = max(v[0][..., 1].max() for v in parts.values())
print("exported", len(parts), "parts,", len(markers), "markers, height %.2f, triangles %d" % (H, sum(len(v[0]) for v in parts.values())))
