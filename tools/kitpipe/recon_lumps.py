"""Lump-by-lump reconstruction. 1) weld, drop specks; 2) split the torn shell into armour lumps along concave creases (merge tiny lumps into their biggest neighbour);
3) each lump becomes a closed convex solid (hull): flat planar faces, no open edges; 4) each hull face takes ONE flat colour sampled from the nearest original surface (molded-plastic look).
blender -b -P recon_lumps.py -- <repo> <kit dir> <out dir>"""
import bpy, bmesh, sys, os
import numpy as np
from mathutils.bvhtree import BVHTree
from mathutils.interpolate import poly_3d_calc
from mathutils import Vector, kdtree
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__))); import recon_part as rp

def lumps(bm, crease=-0.45, min_faces=30):
    bar = {e for e in bm.edges if len(e.link_faces) == 2 and e.calc_face_angle_signed(0) < crease}; seen = {}; comps = []
    for f in bm.faces:
        if f in seen: continue
        st = [f]; seen[f] = len(comps); c = []
        while st:
            x = st.pop(); c.append(x)
            for e in x.edges:
                if e in bar: continue
                for g in e.link_faces:
                    if g not in seen: seen[g] = len(comps); st.append(g)
        comps.append(c)
    big = [i for i, c in enumerate(comps) if len(c) >= min_faces]
    for i, c in enumerate(comps):                       # tiny lumps join the neighbour they share most border with
        if i in big or not c: continue
        cnt = {}
        for f in c:
            for e in f.edges:
                for g in e.link_faces:
                    j = seen[g]
                    if j != i and j in big: cnt[j] = cnt.get(j, 0) + 1
        if cnt: j = max(cnt, key=cnt.get); comps[j] += c; comps[i] = []
    return [c for i, c in enumerate(comps) if i in big and len(c) >= min_faces]

def lump_rebuild(obj, speck_diag=0.15, texture=True, cuts=4, snap=0.05, protect=()):
    """protect = [(p0, p1, radius)] capsules (existing pegs/sockets): faces inside them are kept exactly as they are."""
    me = obj.data; bm = bmesh.new(); bm.from_mesh(me); bmesh.ops.remove_doubles(bm, verts=bm.verts[:], dist=1e-5); uvl = bm.loops.layers.uv.verify()
    for c in rp.shells(bm):
        vs = [v.co for f in c for v in f.verts]
        if (Vector(map(max, zip(*vs))) - Vector(map(min, zip(*vs)))).length < speck_diag: bmesh.ops.delete(bm, geom=c, context="FACES")
    bmesh.ops.delete(bm, geom=[v for v in bm.verts if not v.link_faces], context="VERTS")
    def _cap(q, a, b):
        ab = b - a; s = max(0.0, min(1.0, (q - a).dot(ab) / max(ab.dot(ab), 1e-9))); return (q - (a + ab * s)).length
    pf = {f for f in bm.faces if any(_cap(f.calc_center_median(), Vector(a), Vector(b)) < r for a, b, r in protect)}
    L = [[f for f in c if f not in pf] for c in lumps(bm)]; L = [c for c in L if len(c) >= 12]
    pc = sum((v.co for v in bm.verts), Vector()) / len(bm.verts); kd = kdtree.KDTree(len(bm.faces)); uvs = []
    for i, f in enumerate(bm.faces):
        if (f.calc_center_median() - pc).dot(f.normal) > 0: kd.insert(f.calc_center_median(), i)
        uvs.append((sum(l[uvl].uv[0] for l in f.loops) / len(f.loops), sum(l[uvl].uv[1] for l in f.loops) / len(f.loops)))
    kd.balance(); out = bmesh.new(); ouvl = out.loops.layers.uv.verify(); info = []
    for c in L:
        vs = list({v for f in c for v in f.verts}); tmp = bmesh.new(); tv = [tmp.verts.new(v.co) for v in vs]; r = bmesh.ops.convex_hull(tmp, input=tv)
        hf = [g for g in r["geom"] if isinstance(g, bmesh.types.BMFace)]
        m = {}
        for f in hf:
            _, k, _ = kd.find(f.calc_center_median()); uv = uvs[k]; nf = out.faces.new([m.setdefault(v.index, out.verts.new(v.co)) for v in f.verts]); nf.smooth = False
            for l in nf.loops: l[ouvl].uv = uv
        info.append((len(c), len(hf))); tmp.free()
    bmesh.ops.remove_doubles(out, verts=out.verts[:], dist=1e-6); bmesh.ops.recalc_face_normals(out, faces=out.faces[:])
    if texture:       # restore the texture: subdivide the hull, snap vertices that lie near the original surface onto it (rounded shape back) and take their UV there; far (cap) vertices keep the flat plane + flat colour
        diag = (Vector(map(max, zip(*[v.co for v in bm.verts]))) - Vector(map(min, zip(*[v.co for v in bm.verts])))).length; tol = snap * diag; bm.faces.ensure_lookup_table(); bvh = BVHTree.FromBMesh(bm)
        bmesh.ops.subdivide_edges(out, edges=out.edges[:], cuts=cuts, use_grid_fill=True); ouvl = out.loops.layers.uv.verify(); vuv = {}; snapped = 0
        for v in out.verts:
            loc, nrm, fi, d = bvh.find_nearest(v.co)
            if fi is None: continue
            f = bm.faces[fi]
            if d < tol and f.normal.dot(v.normal) > 0.5:      # only outward-facing original faces count: back/inner sheets of the torn shell carry atlas filler
                tri = [l for l in f.loops][:3]; w = poly_3d_calc([l.vert.co for l in tri], loc); u = sum((Vector(l[uvl].uv) * wi for l, wi in zip(tri, w)), Vector((0, 0)))
                v.co = loc; vuv[v] = (u.x, u.y); snapped += 1
            else: vuv[v] = uvs[kd.find(v.co)[1]]
        for f in out.faces:
            us = [vuv.get(l.vert, (0.5, 0.5)) for l in f.loops]; spread = max(abs(a[0] - b[0]) + abs(a[1] - b[1]) for a in us for b in us)
            fl = us[0] if spread > 0.12 else None      # triangle straddling two texture islands -> one flat colour, no streak
            for l, u in zip(f.loops, us): l[ouvl].uv = fl or u
            f.smooth = True
        bmesh.ops.recalc_face_normals(out, faces=out.faces[:]); print("SNAP", snapped, "of", len(out.verts))
    if pf:      # existing pegs / sockets stay as they were
        m = {}
        for f in pf:
            nf = out.faces.new([m.setdefault(v, out.verts.new(v.co)) for v in f.verts]); nf.smooth = f.smooth
            for lo, ln in zip(f.loops, nf.loops): ln[ouvl].uv = lo[uvl].uv
    log = {"protected": len(pf), "lumps": len(L), "lump_faces": [i[0] for i in info], "hull_faces": sum(i[1] for i in info), "boundary": sum(1 for e in out.edges if e.is_boundary), "shells": len(rp.shells(out)), "nonmanifold": sum(1 for e in out.edges if len(e.link_faces) > 2)}
    out.to_mesh(me); out.free(); bm.free(); me.update(); return log

if __name__ == "__main__": rp.run(lump_rebuild)
