"""Delete whole welded geometry islands from a Meshy GLB (e.g. a stray half leg) without touching anything else.
Usage: python tools/blender/remove_islands.py -- in.glb out.glb 10,11      (island ids as in tools/kitpipe analysis.json / isl_top view)
Faces, UVs, normals and the texture of everything that stays are exported unchanged (no remesh, no re-bake)."""
import sys, os
sys.path.insert(0, os.path.join(os.path.dirname(__file__), "..", "kitpipe"))
import bpy, bmesh, kitpipe
src, dst, ids = sys.argv[sys.argv.index("--") + 1:][:3]
drop = {int(x) for x in ids.split(",")}
o, bmw, comps = kitpipe.weld_islands(src)          # islands are numbered by face count (same as analysis.json)
kill = {f.index for i in drop for f in comps[i]}
print("islands", sorted(drop), "faces", len(kill), "of", len(o.data.polygons))
bm = bmesh.new(); bm.from_mesh(o.data); bm.faces.ensure_lookup_table()
bmesh.ops.delete(bm, geom=[bm.faces[i] for i in kill], context="FACES")
loose = [v for v in bm.verts if not v.link_faces]
bmesh.ops.delete(bm, geom=loose, context="VERTS")
bm.to_mesh(o.data); bm.free(); o.data.update()
bpy.ops.object.select_all(action="DESELECT"); o.select_set(True)
bpy.ops.export_scene.gltf(filepath=dst, export_format="GLB", use_selection=True, export_vertex_color="NONE", export_yup=True)
print("saved", dst)
