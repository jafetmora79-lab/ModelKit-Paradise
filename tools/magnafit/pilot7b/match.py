import sys, bpy
from mathutils import Vector
leg, p7, *names = sys.argv[sys.argv.index("--") + 1:]
bpy.ops.wm.read_factory_settings(use_empty=True)
bpy.ops.import_scene.gltf(filepath=leg); L = {o.name.split(".")[0]: o for o in bpy.data.objects if o.type == 'MESH'}
before = set(bpy.data.objects); bpy.ops.import_scene.gltf(filepath=p7); P = {o.name.split(".")[0]: o for o in bpy.data.objects if o.type == 'MESH' and o not in before}
cen = lambda o: sum((o.matrix_world @ Vector(c) for c in o.bound_box), Vector()) / 8
for n in names:
    c = cen(L[n]); best = sorted(((cen(o) - c).length, k) for k, o in P.items() if (k.split("_")[0] == n.split("_")[0] or (k.startswith("Chassis") and n.split("_")[0] in ("Torso", "Pelvis"))) and ("_L_" in k) == ("_L_" in n))[:3]
    print("MATCH", n, [(round(d, 3), k) for d, k in best], "dims", [round(x, 2) for x in L[n].dimensions], [round(x, 2) for x in P[best[0][1]].dimensions])
