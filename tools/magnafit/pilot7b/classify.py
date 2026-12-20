"""blender -b -P classify.py -- <legacy glb> <out.json>
Per legacy part: cut faces (zero-area UV = neutral-grey cutter texel), cut patches (edge-connected cut faces), per-patch planarity/jag/needles, thin-ness, and a provisional class A..E."""
import sys, json, bpy, bmesh, numpy as np
from mathutils import Vector
from mathutils.bvhtree import BVHTree
glb, out = sys.argv[sys.argv.index("--") + 1:][:2]
bpy.ops.wm.read_factory_settings(use_empty=True); bpy.ops.import_scene.gltf(filepath=glb)
res = {}
def aspect(f):
    l = sorted(e.calc_length() for e in f.edges); a = f.calc_area()
    return (l[-1] ** 2) / max(a, 1e-12)
for o in bpy.data.objects:
    if o.type != 'MESH': continue
    bm = bmesh.new(); bm.from_mesh(o.data); bmesh.ops.remove_doubles(bm, verts=bm.verts, dist=1e-6); bm.faces.ensure_lookup_table()
    uv = bm.loops.layers.uv.active; diag = o.dimensions.length
    def is_cut(f):
        us = [l[uv].uv for l in f.loops]; return max(max(u.x for u in us) - min(u.x for u in us), max(u.y for u in us) - min(u.y for u in us)) < 2e-4
    cut = {f.index for f in bm.faces if is_cut(f)}
    # patches
    seen = set(); patches = []
    for fi in cut:
        if fi in seen: continue
        st = [fi]; P = []
        while st:
            x = st.pop()
            if x in seen: continue
            seen.add(x); P.append(x)
            for e in bm.faces[x].edges:
                for g in e.link_faces:
                    if g.index in cut and g.index not in seen: st.append(g.index)
        patches.append(P)
    info = []
    for P in patches:
        pts = np.array([list(v.co) for fi in P for v in bm.faces[fi].verts]); area = sum(bm.faces[fi].calc_area() for fi in P)
        c = pts.mean(0); u, s, vt = np.linalg.svd(pts - c, full_matrices=False); n = vt[2]; d = (pts - c) @ n
        needles = sum(1 for fi in P if aspect(bm.faces[fi]) > 40)
        info.append(dict(faces=len(P), area_frac=round(area / max(1e-9, sum(f.calc_area() for f in bm.faces)), 3), rms=round(float(np.sqrt((d ** 2).mean())) / diag, 4), jag=round(float(np.abs(d).max()) / diag, 4), needles=needles, normal=[round(float(x), 3) for x in n]))
    tree = BVHTree.FromBMesh(bm); th = []
    for f in list(bm.faces)[::7]:
        h = tree.ray_cast(f.calc_center_median() - f.normal * 1e-4, -f.normal)
        if h[0] is not None: th.append(h[3] / diag)
    th.sort(); q10 = th[int(.1 * (len(th) - 1))] if th else 0
    nm = sum(1 for e in bm.edges if len(e.link_faces) != 2); real = [p for p in info if p["area_frac"] > 0.01]
    big_jag = max([p["jag"] for p in real], default=0); max_rms = max([p["rms"] for p in real], default=0)
    cls = "A" if (nm == 0 and real and big_jag < 0.012 and not any(p["needles"] for p in info)) else ("E" if q10 < 0.003 and len(bm.faces) < 1500 else ("D" if max_rms > 0.06 else "B"))
    res[o.name.split(".")[0]] = dict(faces=len(bm.faces), cut_faces=len(cut), patches=len([p for p in info if p["faces"] > 8]), real_patches=len(real), nonmanifold=nm, q10_thick=round(q10, 4), jag=big_jag, rms=max_rms, needles=sum(p["needles"] for p in info), cls=cls, detail=real)
    bm.free()
json.dump(res, open(out, "w"), indent=1)
print("CLASSIFIED", len(res))
