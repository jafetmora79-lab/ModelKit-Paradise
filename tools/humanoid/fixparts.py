"""After cut.py (and daisho.py): drop sliver shells, turn any inside-out part outward again, re-export parts.glb.
  HKEY=ronin|seraph blender -b --factory-startup -P tools/humanoid/fixparts.py"""
import bpy, bmesh, os, json
KEY = os.environ["HKEY"]; bpy.ops.wm.open_mainfile(filepath=os.path.abspath("source/%s/parts.blend" % KEY)); R = json.load(open("source/%s/report.json" % KEY))
def shells(me):
    par = list(range(len(me.vertices)))
    def f(x):
        while par[x] != x: par[x] = par[par[x]]; x = par[x]
        return x
    for e in me.edges: par[f(e.vertices[0])] = f(e.vertices[1])
    c = {}
    for p in me.polygons: c.setdefault(f(p.vertices[0]), []).append(p.index)
    return list(c.values())
for o in [o for o in bpy.data.objects if o.type == "MESH"]:
    me = o.data; sh = shells(me)
    nb = bmesh.new(); nb.from_mesh(me); nb.faces.ensure_lookup_table()
    vols = []
    for g in sh:
        keep = set(g); t = nb.copy(); t.faces.ensure_lookup_table(); bmesh.ops.delete(t, geom=[x for x in t.faces if x.index not in keep], context="FACES"); vols.append(t.calc_volume(signed=True)); t.free()
    big = max(abs(v) for v in vols); drop = [g for g, v in zip(sh, vols) if abs(v) < 5e-7 and abs(v) < 0.02 * big]
    changed = False
    if drop:
        dead = {i for g in drop for i in g}; bmesh.ops.delete(nb, geom=[x for x in nb.faces if x.index in dead], context="FACES")
        bmesh.ops.delete(nb, geom=[v for v in nb.verts if not v.link_faces], context="VERTS"); changed = True; print("FIX dropped", len(drop), "sliver shell(s) from", o.name)
    if nb.calc_volume(signed=True) < 0:
        bmesh.ops.recalc_face_normals(nb, faces=nb.faces); changed = True; print("FIX turned outward", o.name)
        if nb.calc_volume(signed=True) < 0: bmesh.ops.reverse_faces(nb, faces=nb.faces)
    if changed:
        nb.to_mesh(me); bpy.context.view_layer.objects.active = o; o.select_set(True)
        if me.has_custom_normals: bpy.ops.mesh.customdata_custom_splitnormals_clear()
        o.select_set(False)
    nb.free()
    R["parts"][o.name].update(pieces=len(shells(me)))
json.dump(R, open("source/%s/report.json" % KEY, "w"), indent=1)
bpy.ops.export_scene.gltf(filepath=os.path.abspath("source/%s/parts.glb" % KEY), export_image_format="NONE")
bpy.ops.wm.save_as_mainfile(filepath=os.path.abspath("source/%s/parts.blend" % KEY))
print("FIX done", [(n, p["pieces"]) for n, p in R["parts"].items() if p["pieces"] != 1])
