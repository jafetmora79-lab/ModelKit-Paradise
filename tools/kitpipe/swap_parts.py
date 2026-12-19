"""Install rebuilt part meshes into both kit GLBs (blockout + tray layout), keeping every other part, node and material as they are.
blender -b -P swap_parts.py -- <repo> <kit> <rebuilt_blockout.glb> <out dir> <part,part,...>"""
import bpy, sys, os
repo, kit, reb, out, names = sys.argv[-5], sys.argv[-4], sys.argv[-3], sys.argv[-2], sys.argv[-1].split(","); os.makedirs(out, exist_ok=True)
bpy.ops.wm.read_factory_settings(use_empty=True); bpy.ops.import_scene.gltf(filepath=reb); new = {}
for o in list(bpy.data.objects):
    if o.type == "MESH" and o.name in names: new[o.name] = o; o.name = o.name + "|new"
    else: bpy.data.objects.remove(o)       # the rebuilt file holds every part; only the listed ones are wanted
for m_ in list(bpy.data.materials): bpy.data.materials.remove(m_)
print("REBUILT", sorted(new))
for fn in (f"{kit}_blockout.glb", f"{kit}_parts_flat.glb"):
    before = set(bpy.data.objects.keys()); bpy.ops.import_scene.gltf(filepath=f"{repo}/assets/kits/{kit}/{fn}"); added = [o for o in bpy.data.objects if o.name not in before]; hit = 0
    for o in added:
        if o.type == "MESH" and o.name in new:
            mats = list(o.data.materials); o.data = new[o.name].data.copy(); o.data.name = o.name; hit += 1
            if not o.data.materials and mats: o.data.materials.append(mats[0])
    for o in bpy.data.objects: o.select_set(o in added and o.type == "MESH")
    bpy.ops.export_scene.gltf(filepath=f"{out}/{fn}", use_selection=True, export_format="GLB", export_image_format="NONE", export_apply=False, export_yup=True, export_vertex_color="NONE"); print("SWAP", fn, hit, "of", len(names))
    for o in added: bpy.data.objects.remove(o)
