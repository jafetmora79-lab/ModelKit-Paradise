"""Export the pilot components as one GLB (node origin = rest transform) next to kit_meta.json.
blender -b <outdir>/pilot.blend -P export_kit.py -- <outdir> <dest_dir>"""
import sys, os, json, shutil, bpy
out, dest = sys.argv[sys.argv.index("--")+1:][:2]
meta = json.load(open(os.path.join(out, "kit_meta.json"))); os.makedirs(dest, exist_ok=True)
bpy.ops.object.select_all(action='DESELECT')
for o in bpy.data.objects:
    if o.type == 'MESH':
        o.hide_set(False); o.hide_render = False
        if o.name in meta["components"]: o.select_set(True)
for im in bpy.data.images:
    if im.size[0] > 64: im.scale(8, 8)          # game uses the lossless PNG; keep the pck small
bpy.ops.export_scene.gltf(filepath=os.path.join(dest, (os.environ.get("MF_GLB") or "lion_pilot.glb")), use_selection=True, export_format='GLB', export_apply=False)
shutil.copy(os.path.join(out, "kit_meta.json"), os.path.join(dest, "kit_meta.json"))
print("EXPORTED", os.path.getsize(os.path.join(dest, (os.environ.get("MF_GLB") or "lion_pilot.glb"))))
