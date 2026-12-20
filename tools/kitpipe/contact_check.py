"""Kit rule: nothing floats. (1) every listed joint joins two parts that really touch (gap <= tol); (2) every module is ONE connected sub-assembly through real contact.
blender -b -P contact_check.py -- <kit blockout.glb> <kitdata.gd> [tol=0.05]   -> prints FAIL lines and RESULT PASS/FAIL"""
import bpy, bmesh, sys, json, re
from mathutils.bvhtree import BVHTree
a_ = sys.argv[sys.argv.index("--") + 1:]; glb, kdp = a_[0], a_[1]; tol = float(a_[2]) if len(a_) > 2 else 0.05
bpy.ops.wm.read_factory_settings(use_empty=True); bpy.ops.import_scene.gltf(filepath=glb); P = {}
for o in bpy.data.objects:
    if o.type == "MESH":
        bm = bmesh.new(); bm.from_mesh(o.data); bm.transform(o.matrix_world); P[o.name] = (BVHTree.FromBMesh(bm), [v.co.copy() for v in bm.verts][::2]); bm.free()
kd = json.loads(re.search(r'"""(.*)"""', open(kdp, encoding="utf-8").read(), re.S).group(1)); mod = kd["modules"]; memo = {}
def dist(a, b):
    k = (a, b) if a < b else (b, a)
    if k not in memo: memo[k] = min([r[3] for v in P[a][1] for r in (P[b][0].find_nearest(v),) if r[3] is not None] + [r[3] for v in P[b][1] for r in (P[a][0].find_nearest(v),) if r[3] is not None] or [9])
    return memo[k]
fails = 0
for m in kd["markers"]:
    g = dist(m["a"], m["b"])
    if g > tol: fails += 1; print("FAIL joint floats:", m["a"], "->", m["b"], "gap", round(g, 3))
for M in sorted(set(mod.values())):
    ps = [p for p in mod if mod[p] == M and p in P]; seen = {ps[0]}; st = [ps[0]]
    while st:
        x = st.pop()
        for y in ps:
            if y not in seen and dist(x, y) <= tol: seen.add(y); st.append(y)
    if len(seen) < len(ps): fails += 1; print("FAIL module not connected:", M, "loose parts:", sorted(set(ps) - seen))
print("RESULT", "PASS" if not fails else "FAIL", fails, "problems;", len(kd["markers"]), "joints,", len(set(mod.values())), "modules")
