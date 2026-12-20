import sys, bpy, collections
glb, *names = sys.argv[sys.argv.index("--") + 1:]
bpy.ops.wm.read_factory_settings(use_empty=True); bpy.ops.import_scene.gltf(filepath=glb)
for o in bpy.data.objects:
    if o.type != 'MESH' or o.name.split(".")[0] not in names: continue
    me = o.data; c = collections.Counter(p.material_index for p in me.polygons)
    print("MATS", o.name, [m.name if m else None for m in me.materials], dict(c), "attrs", [a.name for a in me.attributes], "uv", [u.name for u in me.uv_layers], "colattr", [a.name for a in me.color_attributes])
