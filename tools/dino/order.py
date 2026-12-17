"""Find a real assembly order: take the finished kit apart one peg at a time (each piece leaves along its peg, only the
parts still in ITS assembly in the way), then build in reverse. Writes "order" (joint children, first to fit first) and
"blocked" (joints that only come apart through solid plastic) into report.json.
  blender -b source/dino/<kit>/parts.blend -P tools/dino/order.py -- source/dino/<kit>/report.json"""
import bpy, bmesh, sys, json
from mathutils import Vector
p = sys.argv[sys.argv.index("--") + 1]; R = json.load(open(p)); SC = bpy.context.scene
objs = {o.name: o for o in SC.collection.objects if o.type == "MESH"}
J = {j["child"]: j for j in R["joints"]}; LIMIT = 1e-6
def sub(n, S): return {n}.union(*[sub(c, S) for c, j in J.items() if j["parent"] == n and c in S])
def overlap(a, b):
    m = a.modifiers.new("b", "BOOLEAN"); m.operation = "INTERSECT"; m.object = b; m.solver = "MANIFOLD"
    me = bpy.data.meshes.new_from_object(a.evaluated_get(bpy.context.evaluated_depsgraph_get())); a.modifiers.remove(m)
    nb = bmesh.new(); nb.from_mesh(me); v = abs(nb.calc_volume()) if len(me.polygons) else 0.0; nb.free(); bpy.data.meshes.remove(me); return v
BB = {n: [(min(v.co[d] for v in o.data.vertices), max(v.co[d] for v in o.data.vertices)) for d in range(3)] for n, o in objs.items()}
cache = {}
def pair_block(m, o, axis):
    key = (m, o, axis)
    if key not in cache:
        worst = 0.0
        for dist in (0.006, 0.015, 0.035):
            d = -Vector(axis) * dist
            if any(BB[m][k][0] + d[k] > BB[o][k][1] or BB[o][k][0] > BB[m][k][1] + d[k] for k in range(3)): continue
            objs[m].location = d; bpy.context.view_layer.update(); worst = max(worst, overlap(objs[m], objs[o])); objs[m].location = Vector()
        cache[key] = worst
    return cache[key]
def blocked_by(n, S):
    moving = sub(n, S); axis = tuple(J[n]["peg"]["axis"]) if J[n]["peg"] else (0.0, 0.0, 1.0)
    return {o: v for m in moving for o in S - moving if (v := pair_block(m, o, axis)) > LIMIT}, moving
order = []; blocked = {}
def take_apart(S):
    removed = []
    while len(S) > 1:
        joints = sorted((n for n in S if n in J and J[n]["parent"] in S), key=lambda n: ("Armour" not in n and "Guard" not in n, len(sub(n, S)), n))
        choice = None; best = None
        for n in joints:                                   # armour comes off first, so it goes on last
            hit, moving = blocked_by(n, S)
            if not hit: choice = (n, moving); break
            if best is None or max(hit.values()) < best[0]: best = (max(hit.values()), n, moving, hit)
        if choice is None:
            _, n, moving, hit = best; blocked[n] = {k: float("%.2g" % v) for k, v in hit.items()}; choice = (n, moving)
        n, moving = choice; removed.append((n, moving)); S = S - moving
    for n, moving in reversed(removed):                     # build each sub-assembly, then fit it
        take_apart(moving); order.append(n)
take_apart(set(objs))
R["order"] = order; R["blocked"] = blocked; json.dump(R, open(p, "w"), indent=1)
print("ORDER", len(order), "of", len(J), "blocked", json.dumps(blocked))
