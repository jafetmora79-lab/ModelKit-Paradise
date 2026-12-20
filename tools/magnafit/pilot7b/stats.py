"""blender -b -P stats.py -- <glb> <out.json>  : per legacy part: faces, open boundary edges, boundary loops, bbox, thin-ness."""
import sys, json, bpy, bmesh
from mathutils import Vector
glb, out = sys.argv[sys.argv.index("--") + 1:][:2]
bpy.ops.wm.read_factory_settings(use_empty=True); bpy.ops.import_scene.gltf(filepath=glb)
res = {}
for o in bpy.data.objects:
    if o.type != 'MESH': continue
    me = o.data; bm = bmesh.new(); bm.from_mesh(me)
    open_e = [e for e in bm.edges if len(e.link_faces) == 1]
    # loops of open edges
    seen = set(); loops = 0
    ve = {}
    for e in open_e:
        for v in e.verts: ve.setdefault(v.index, []).append(e)
    for e in open_e:
        if e.index in seen: continue
        loops += 1; st = [e]
        while st:
            x = st.pop()
            if x.index in seen: continue
            seen.add(x.index)
            for v in x.verts: st += [y for y in ve[v.index] if y.index not in seen]
    # back-face exposure: fraction of area whose normal points toward the part centroid
    cen = sum((v.co for v in bm.verts), Vector()) / len(bm.verts); inward = 0.0; tot = 0.0
    for f in bm.faces:
        a = f.calc_area(); tot += a
        if f.normal.dot(f.calc_center_median() - cen) < 0: inward += a
    dims = o.dimensions
    res[o.name] = dict(faces=len(me.polygons), open_edges=len(open_e), loops=loops, area=round(tot, 5), inward_frac=round(inward / max(tot, 1e-9), 3), dims=[round(d, 4) for d in dims], tiny_edge=round(sum(e.calc_length() for e in open_e) / max(len(open_e), 1), 5))
    bm.free()
json.dump(res, open(out, "w"), indent=1); print("STATS", len(res))
