"""Rebuild selected parts of an installed kit with the lump method (connector regions kept as they are) and render current vs rebuilt (textured + gray).
blender -b -P rebuild_parts.py -- <repo> <kit> <out dir> <part,part,...>     (writes <out>/<kit>_blockout_rebuilt.glb for a later install; does not touch the repo)"""
import bpy, sys, os, json, re
from mathutils import Vector
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__))); import recon_part as rp, recon_lumps as rl
repo, kit, out, names = sys.argv[-4], sys.argv[-3], sys.argv[-2], sys.argv[-1].split(","); os.makedirs(out, exist_ok=True)
bpy.ops.wm.read_factory_settings(use_empty=True); bpy.ops.import_scene.gltf(filepath=f"{repo}/assets/kits/{kit}/{kit}_blockout.glb")
img = bpy.data.images.load(f"{repo}/assets/kits/{kit}/{kit}_albedo.png")
for m in bpy.data.materials:
    b = next((n for n in m.node_tree.nodes if n.type == "BSDF_PRINCIPLED"), None) if m.node_tree else None
    if b: t = m.node_tree.nodes.new("ShaderNodeTexImage"); t.image = img; m.node_tree.links.new(t.outputs["Color"], b.inputs["Base Color"])
sc = bpy.context.scene; sc.render.engine = "BLENDER_WORKBENCH"; sh = sc.display.shading; sh.light = "STUDIO"; sh.show_object_outline = True; sh.single_color = (0.72, 0.72, 0.74)
sc.world = bpy.data.worlds.new("w"); sc.world.color = (0.93, 0.94, 0.96); cam = bpy.data.objects.new("c", bpy.data.cameras.new("c")); sc.collection.objects.link(cam); cam.data.type = "ORTHO"; sc.camera = cam
kd = json.loads(re.search(r'"""(.*)"""', open(f"{repo}/scripts/{kit}_kitdata.gd", encoding="utf-8").read(), re.S).group(1)); sc_ = kd["scale"]
V = (-0.7, -0.8, 0.45); cur = {n: bpy.data.objects[n] for n in names}; rec = {}
for n, o in cur.items():
    prot = [(m["base"], m["tip"], m["r"] * 2.5 + 0.03) for m in kd["markers"] if m.get("geometry") and "tip" in m and n in (m["a"], m["b"])]
    r = o.copy(); r.data = o.data.copy(); r.name = n + "_NEW"; sc.collection.objects.link(r); rec[n] = r; lg = rl.lump_rebuild(r, protect=prot); print("REBUILD", n, {k: lg[k] for k in ("protected", "lumps", "boundary", "shells", "nonmanifold")}, "pegs", len(prot))
for n in names:
    for tag, o, g in (("1cur_tex", cur[n], False), ("2cur_gray", cur[n], True), ("3new_tex", rec[n], False), ("4new_gray", rec[n], True)): rp.shoot(sc, cam, [o], f"{out}/{n}_{tag}.png", V, g, size=320, zoom=2.3)
for n in names: cur[n].hide_render = True
for o in bpy.data.objects: o.select_set(False)
for n in names: bpy.data.objects.remove(cur[n]); rec[n].name = n
for o in bpy.data.objects:
    if o.type == "MESH": o.select_set(True)
bpy.ops.export_scene.gltf(filepath=f"{out}/{kit}_blockout_rebuilt.glb", use_selection=True, export_format="GLB", export_image_format="NONE", export_apply=False, export_yup=True, export_vertex_color="NONE")
print("DONE")
