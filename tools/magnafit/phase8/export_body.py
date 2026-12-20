"""blender -b -P export_body.py -- <outdir> : combine every finished limb/torso/head blend into ONE glb of removable pieces (+ the untouched master body as arm_orig-style reference) and pieces.json (prerequisites for the review build).
Right-hand limbs are mirrored back to world space. build/ only; never writes into assets/."""
import sys, os, json, re
HERE = os.path.dirname(os.path.abspath(__file__)); sys.path.insert(0, HERE)
import bpy
from mathutils import Matrix
out = sys.argv[sys.argv.index("--") + 1]; os.makedirs(out, exist_ok=True)
SRC = [("build/p8/arm_cf.blend", False), ("build/p8/arm_r_f.blend", True), ("build/p8/leg_l_f.blend", False), ("build/p8/leg_r_f.blend", True), ("build/p8/torso_f.blend", False), ("build/p8/head_f.blend", False)]
OLD = {"Arm_L_Shoulder_Assembly": "Arm_L_Shoulder", "Arm_L_UpperArm_Core": "Arm_L_UpperArm_Core", "Arm_L_Elbow_Joint": "Arm_L_Elbow_Joint", "Arm_L_Forearm_Core": "Arm_L_Forearm_Core"}
names = []
for path, mir in SRC:
    path = os.path.abspath(path); lib = path.replace("\\", "/") + "/Object/"
    with bpy.data.libraries.load(path) as (df, dt): objs = [n for n in df.objects if not n.startswith("ORIGINAL")]
    for n in objs: bpy.ops.wm.append(directory=lib, filename=n, link=False)
    for o in [o for o in bpy.data.objects if o.name.split(".")[0] in objs and o.type == 'MESH' and "done" not in o]:
        o["done"] = 1
        if "." in o.name and o.name.rsplit(".", 1)[1].isdigit(): o.name = o.name.rsplit(".", 1)[0]
        if mir:
            o.data.transform(Matrix.Scale(-1, 4, (1, 0, 0))); o.data.flip_normals()
        names.append(o.name)
kit = None
for o in bpy.data.objects:
    if o.type != 'MESH': continue
    for i, m in enumerate(o.data.materials):
        if m and m.name.startswith("kit"):
            kit = kit or m; o.data.materials[i] = kit
        elif m:
            base = m.name.split(".")[0]; g = bpy.data.materials.get(base)
            if g and g is not m: o.data.materials[i] = g
import bmesh, mech as MC
from mathutils import Vector
def wv(o): return [o.matrix_world @ v.co for v in o.data.vertices]
def add_cyl(o, c, ax, r, L, mat):
    bm = bmesh.new(); bm.from_mesh(o.data); MC.cylinder(bm, Vector(c), Vector(ax), r, L, mat, 32, 0.002); bm.to_mesh(o.data); bm.free()
O = bpy.data.objects
for limb, tor in (("Arm_L_UpperArm_Core", "Torso_Chest_Core"), ("Arm_R_UpperArm_Core", "Torso_Chest_Core"), ("Leg_L_Thigh_Core", "Torso_Pelvis_Core"), ("Leg_R_Thigh_Core", "Torso_Pelvis_Core")):
    lo, to = O[limb], O[tor]; tv = wv(to); cx = sum(v.x for v in tv) / len(tv); cy = sum(v.y for v in tv) / len(tv); z0, z1 = min(v.z for v in tv), max(v.z for v in tv)
    lv = sorted(wv(lo), key=lambda v: abs(v.x - cx))[:max(8, len(lo.data.vertices) // 12)]; P = sum(lv, Vector()) / len(lv)
    T = Vector((cx, cy, min(max(P.z, z0 + 0.04), z1 - 0.04))); d = (T - P); Ln = d.length; d.normalize()
    add_cyl(to, (P + T) / 2, d, 0.034, Ln + 0.01, 3)            # socket boss growing out of the torso core to the joint
    add_cyl(lo, P + d * 0.03, d, 0.020, 0.07, 2)                # peg on the limb core, seated inside the boss
    print("MOUNT", limb, "->", tor, "boss length", round(Ln, 3))
def union_loose(o):
    """boolean-union the loose solids of a core/joint (housing + pads + collars + pegs) into one watertight body"""
    for x in bpy.data.objects: x.select_set(False)
    bpy.context.view_layer.objects.active = o; o.select_set(True)
    before = set(bpy.data.objects); bpy.ops.object.mode_set(mode='EDIT'); bpy.ops.mesh.select_all(action='SELECT'); bpy.ops.mesh.separate(type='LOOSE'); bpy.ops.object.mode_set(mode='OBJECT')
    parts = [o] + [x for x in bpy.data.objects if x not in before]
    if len(parts) == 1: return 1
    nm0 = o.name; parts.sort(key=lambda p: -len(p.data.polygons)); base = parts[0]
    for p in parts[1:]:
        md = base.modifiers.new("u", 'BOOLEAN'); md.operation = 'UNION'; md.solver = 'EXACT'; md.object = p
        bpy.context.view_layer.objects.active = base
        try: bpy.ops.object.modifier_apply(modifier=md.name)
        except Exception as ex: print("UNION FAIL", o.name, ex); base.modifiers.remove(md)
        bpy.data.objects.remove(p)
    base.name = nm0; return len(parts)
for n in ([n for n in list(O.keys()) if n.endswith("_Core") or n.endswith("Joint")] if os.environ.get("UNION") else []):   # exact boolean destroys the non-manifold housings: off by default
    k_ = union_loose(O[n]); print("UNION", n, k_, "->", len(bpy.data.objects[n].data.polygons), "faces")
bpy.ops.wm.save_as_mainfile(filepath=os.path.abspath(os.path.join(out, "body_all.blend")))
# role -> prerequisites
def req(n):
    m = re.match(r"(Arm|Leg)_(L|R)_(.*)", n)
    if m:
        k, s, r = m.groups(); P = f"{k}_{s}_"; plates = [x for x in names if x.startswith(P) and ("PURPLE" in x or "GOLD" in x or "WHITE" in x or "LIGHT" in x)]
        if k == "Arm":
            if r == "UpperArm_Core": return ["Torso_Chest_Core"]
            if r == "Elbow_Joint": return [P + "UpperArm_Core"]
            if r == "Forearm_Core": return [P + "Elbow_Joint"]
            if r == "CUFF": return [P + "Forearm_Core"]
            if r == "Hand": return [P + "CUFF"]
            if r.startswith("FOREARM"): return [P + "Hand"]
            if r.startswith("UPPER"): return [P + "Elbow_Joint"]
            if r.startswith("Shoulder"): return [x for x in plates if "UPPER" in x]
        else:
            if r == "Thigh_Core": return ["Torso_Pelvis_Core"]
            if r == "Knee_Joint": return [P + "Thigh_Core"]
            if r == "Shin_Core": return [P + "Knee_Joint"]
            if r == "ANKLE_RING": return [P + "Shin_Core"]
            if r == "Foot": return [P + "ANKLE_RING"]
            if r.startswith("SHIN"): return [P + "Foot"]
            if r.startswith("THIGH"): return [P + "Knee_Joint"]
            if r == "Hip_Cap": return [x for x in plates if "THIGH" in x]
        return []
    m = re.match(r"Torso_(Chest|Abdomen|Pelvis)_(.*)", n)
    if m:
        sl, r = m.groups()
        if r == "Core": return {"Pelvis": [], "Abdomen": ["Torso_Pelvis_Core"], "Chest": ["Torso_Abdomen_Core"]}[sl]
        return [f"Torso_{sl}_Core"]
    if n == "Head_Core": return ["Torso_Chest_Core"]
    if n.startswith("Head_"): return ["Head_Core"]
    return []
def host(n):
    m = re.match(r"(Arm|Leg)_(L|R)_(.*)", n)
    if m:
        k, s, r = m.groups(); P = f"{k}_{s}_"
        if r.startswith("UPPER") or r.startswith("Shoulder"): return [P + "UpperArm_Core"]
        if r.startswith("FOREARM"): return [P + "Forearm_Core"]
        if r.startswith("THIGH") or r.startswith("Hip"): return [P + "Thigh_Core"]
        if r.startswith("SHIN"): return [P + "Shin_Core"]
        if r == "ANKLE_RING": return [P + "Shin_Core", P + "Foot"]
        return req(n)
    m = re.match(r"Torso_(Chest|Abdomen|Pelvis)_", n)
    if m and not n.endswith("_Core"): return [f"Torso_{m.group(1)}_Core"]
    if n.startswith("Head_") and n != "Head_Core": return ["Head_Core"]
    return req(n)
info = {n: {"host": host(n), "req": req(n), "group": "_".join(n.split("_")[:2]) if re.match(r"(Arm|Leg)_", n) else n.split("_")[0]} for n in names}
json.dump(info, open(os.path.join(out, "pieces.json"), "w"), indent=1)
bpy.ops.object.select_all(action='DESELECT')
for o in bpy.data.objects:
    if o.type == 'MESH': o.select_set(True)
bpy.context.view_layer.objects.active = [o for o in bpy.data.objects if o.type == 'MESH'][0]
bpy.ops.export_scene.gltf(filepath=os.path.join(out, "eclipse_body.glb"), export_format='GLB', use_selection=True, export_apply=True)
print("EXPORTED", len(names), [n for n in names if not info[n]["req"]])
