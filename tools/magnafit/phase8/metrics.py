"""blender -b arm_final.blend -P metrics.py : per-piece face/area budget by material (0 original textured exterior, 1 new plastic interior, 2 new graphite)"""
import bpy, json, bmesh
m = bpy.data.objects["ORIGINAL_MASTER_ARM"]; me = m.data; me.calc_loop_triangles()
tot = sum(p.area for p in me.polygons); res = {"master_arm_faces": len(me.polygons), "master_arm_area": round(tot, 4), "pieces": {}}
keep = 0.0
for o in bpy.data.objects:
    if o.type != 'MESH' or o is m: continue
    d = o.data; a = [0.0, 0.0, 0.0]; n = [0, 0, 0]
    for p in d.polygons: a[min(p.material_index, 2)] += p.area; n[min(p.material_index, 2)] += 1
    res["pieces"][o.name] = {"faces": len(d.polygons), "orig_ext_faces": n[0], "new_plastic_faces": n[1], "new_graphite_faces": n[2], "orig_ext_area": round(a[0], 4), "dims": [round(x, 3) for x in o.dimensions]}; keep += a[0]
res["preserved_exterior_area_fraction"] = round(keep / tot, 3); print("METRICS", json.dumps(res))
