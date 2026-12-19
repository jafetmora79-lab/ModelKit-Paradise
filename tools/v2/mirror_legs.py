"""Right front leg = mirror of the left (one mould, one set of parts). blender -b -P tools/v2/mirror_legs.py -- <parts.blend> <out.glb>
Left parts keep their names (suffix _L), mirrored copies (y -> -y, normals re-oriented) get _R. Prints QC of the mirrored set."""
import sys, os, json
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import bpy, bmesh, v2lib as L
blend, out = sys.argv[sys.argv.index("--")+1:][:2]
bpy.ops.wm.open_mainfile(filepath=blend)
parts = [o for o in bpy.data.objects if (o.name[:2].isdigit() or (o.name[0] == 'R' and o.name[1:3].isdigit())) and o.type == 'MESH']
for o in parts:
    o.name = o.name + "_L"
    r = o.copy(); r.data = o.data.copy(); bpy.context.scene.collection.objects.link(r); r.name = o.name[:-2] + "_R"
    bm = bmesh.new(); bm.from_mesh(r.data)
    for v in bm.verts: v.co.y = -v.co.y
    bmesh.ops.reverse_faces(bm, faces=bm.faces[:]); bm.to_mesh(r.data); bm.free()
    q = L.qc(r, r.name); print("MQC", r.name, q["signed_volume"] > 0, q["non_manifold_edges"], q["open_boundary_edges"], q["components"], q["self_intersecting_tri_pairs"])
for o in bpy.data.objects:
    if o not in parts and not o.name.endswith("_R"): o.select_set(False)
bpy.ops.object.select_all(action='DESELECT')
for o in bpy.data.objects:
    if o.type == 'MESH' and (o.name.endswith("_L") or o.name.endswith("_R")): o.select_set(True)
bpy.ops.export_scene.gltf(filepath=out, use_selection=True, export_format='GLB')
print("EXPORTED", out, os.path.getsize(out))
