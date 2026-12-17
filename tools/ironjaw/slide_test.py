"""Can each part (with everything hanging on it) be pulled off along its peg?  Overlap with the rest while it moves.
  blender -b source/ironjaw/ironjaw.blend -P tools/ironjaw/slide_test.py -- source/ironjaw/report.json"""
import bpy, bmesh, sys, json
from mathutils import Vector
p = sys.argv[sys.argv.index("--") + 1]; R = json.load(open(p)); SC = bpy.context.scene
objs = {o.name: o for o in SC.collection.objects if o.type == "MESH"}
J = {j["child"]: j for j in R["joints"]}
def sub(n): return {n}.union(*[sub(c) for c, j in J.items() if j["parent"] == n])
def overlap(a, b):
    m = a.modifiers.new("b", "BOOLEAN"); m.operation = "INTERSECT"; m.object = b; m.solver = "MANIFOLD"
    me = bpy.data.meshes.new_from_object(a.evaluated_get(bpy.context.evaluated_depsgraph_get())); a.modifiers.remove(m)
    nb = bmesh.new(); nb.from_mesh(me); v = abs(nb.calc_volume()) if len(me.polygons) else 0.0; nb.free(); bpy.data.meshes.remove(me); return v
def box(o):
    pts = [o.matrix_world @ Vector(c) for c in o.bound_box]
    return [(min(q[d] for q in pts), max(q[d] for q in pts)) for d in range(3)]
res = {}
for n, j in J.items():
    if not j["peg"]: continue
    moving = sub(n); d = -Vector(j["peg"]["axis"]); worst = {}
    for dist in (0.006, 0.015, 0.035):
        for m in moving: objs[m].location = d * dist
        bpy.context.view_layer.update()
        for m in moving:
            bm_ = box(objs[m])
            for o in objs:
                if o in moving: continue
                bo = box(objs[o])
                if any(bm_[k][0] > bo[k][1] or bo[k][0] > bm_[k][1] for k in range(3)): continue
                v = overlap(objs[m], objs[o])
                if v > 2e-7: worst[o] = max(worst.get(o, 0), v)
        for m in moving: objs[m].location = Vector()
    res[n] = worst
    if worst: print("BLOCKED", n, "by", {k: float("%.2g" % v) for k, v in worst.items()})
R["slide_test"] = res; json.dump(R, open(p, "w"), indent=1)
print("free", sum(1 for v in res.values() if not v), "of", len(res))
