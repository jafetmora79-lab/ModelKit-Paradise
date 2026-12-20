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
info = {n: {"req": req(n), "group": "_".join(n.split("_")[:2]) if re.match(r"(Arm|Leg)_", n) else n.split("_")[0]} for n in names}
json.dump(info, open(os.path.join(out, "pieces.json"), "w"), indent=1)
bpy.ops.object.select_all(action='DESELECT')
for o in bpy.data.objects:
    if o.type == 'MESH': o.select_set(True)
bpy.context.view_layer.objects.active = [o for o in bpy.data.objects if o.type == 'MESH'][0]
bpy.ops.export_scene.gltf(filepath=os.path.join(out, "eclipse_body.glb"), export_format='GLB', use_selection=True, export_apply=True)
print("EXPORTED", len(names), [n for n in names if not info[n]["req"]])
