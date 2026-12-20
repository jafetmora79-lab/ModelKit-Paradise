"""Phase 2C parts: 06 Knee guard (shell 54), 07 Shin plate (shell 13), 08 Ankle hub (shell 8).
Same recipe as the hubs: original exterior kept, inner (low y) end flat-cut and opened into a hollow moulded shell, trimmed to clear
the neighbouring parts with C.CLEAR. Hubs get axle tube + blind bore; bars/plates get a uniform wall."""
import bpy, bmesh
from mathutils import Vector
import v2lib as L
import connectors as C

def _selfunion(ob):
    far = L.box("far", (5, 5, 5), (0.01, 0.01, 0.01))
    bpy.context.view_layer.objects.active = ob
    md = ob.modifiers.new("b", "BOOLEAN"); md.operation = 'DIFFERENCE'; md.object = far; md.solver = 'EXACT'; md.use_self = True
    bpy.ops.object.modifier_apply(modifier="b"); bpy.data.objects.remove(far, do_unlink=True)

def _dil(src, d):
    tc = src.copy(); tc.data = src.data.copy(); bpy.context.scene.collection.objects.link(tc)
    bpy.context.view_layer.objects.active = tc
    md = tc.modifiers.new("d", "DISPLACE"); md.direction = 'NORMAL'; md.strength = d; md.mid_level = 0.0
    bpy.ops.object.modifier_apply(modifier="d"); return tc

def _env(names, d):
    t = None
    for n in names:
        s = bpy.data.objects.get(n)
        if s is None: continue
        c = _dil(s, d)
        if t is None: t = c
        else: L.boolean(t, c, "UNION")
    return t

def _F(isl, sid):
    return list(isl[sid]) if isinstance(sid, int) else [f for k in sid for f in isl[k]]

def _repair(ob):
    """exact self-union of a shell with an inverted sub-block can leave a few non-manifold edges: weld, drop the faces on them, refill"""
    for _ in range(5):
        _keep_largest(ob)
        bm = bmesh.new(); bm.from_mesh(ob.data)
        bmesh.ops.remove_doubles(bm, verts=bm.verts[:], dist=2e-6)
        bad = [e for e in bm.edges if not e.is_manifold and not e.is_boundary or len(e.link_faces) > 2]
        if not bad and not any(e.is_boundary for e in bm.edges): bm.free(); return
        fs = list({f for e in bad for f in e.link_faces})
        if fs: bmesh.ops.delete(bm, geom=fs, context='FACES')
        for v in [v for v in bm.verts if not v.link_faces]: bm.verts.remove(v)
        bo = [e for e in bm.edges if e.is_boundary]
        if bo: bmesh.ops.holes_fill(bm, edges=bo, sides=0)
        bmesh.ops.recalc_face_normals(bm, faces=bm.faces[:]); bm.to_mesh(ob.data); bm.free()

def _solid(o, isl, sid, uvf, cut, back, fuse):
    ob = L.extract(o, _F(isl, sid), "s" + str(sid)); bm = bmesh.new(); bm.from_mesh(ob.data)
    if any(e.is_boundary for e in bm.edges):      # open fused shells (rear lower-leg cluster): close the holes before the cut
        bmesh.ops.holes_fill(bm, edges=[e for e in bm.edges if e.is_boundary], sides=0); bmesh.ops.recalc_face_normals(bm, faces=bm.faces[:])
    L.close_back(bm, cut, back, flat_uv_co=uvf); bm.to_mesh(ob.data); bm.free()
    if fuse: _selfunion(ob); _repair(ob)
    return ob

def _keep_largest(ob):
    bm = bmesh.new(); bm.from_mesh(ob.data); seen = set(); comps = []
    for f in bm.faces:
        if f in seen: continue
        st = [f]; c = []; seen.add(f)
        while st:
            x = st.pop(); c.append(x)
            for e in x.edges:
                for g in e.link_faces:
                    if g not in seen: seen.add(g); st.append(g)
        comps.append(c)
    comps.sort(key=len, reverse=True)
    for c in comps[1:]: bmesh.ops.delete(bm, geom=[f for f in c if f.is_valid], context='FACES')
    for v in [v for v in bm.verts if not v.link_faces]: bm.verts.remove(v)
    bm.to_mesh(ob.data); bm.free(); return len(comps) - 1

def _dbg(ob, t):
    q = L.qc(ob); print('DBG', ob.name, t, round(q['signed_volume'], 6), q['components'])

def _ref(ob, name):
    r = ob.copy(); r.data = ob.data.copy(); bpy.context.scene.collection.objects.link(r); r.name = name
    r.hide_render = True; r.hide_viewport = True; return r

def build_bar(o, isl, px, sid, tag, name, cut, back, wall, nbrs, decimate=0.25, fuse=False, cav_sid=None, exact=(), clr=None, extra=(), cav_extra=0.0003, cav_mode='proxy'):
    clr = C.CLEAR if clr is None else clr
    uvf, col = L.flat_uv(o, _F(isl, sid), px)
    ob = _solid(o, isl, sid, uvf, cut, back, fuse); outer = _ref(ob, tag + "_outer_ref")
    cs = _solid(o, isl, cav_sid or sid, uvf, cut, back - 0.012, fuse)
    if cav_mode == 'hull':       # convex housings: cavity = scaled convex hull (a shrunk proxy of a fused shell folds)
        import numpy as np
        bmh = bmesh.new(); bmh.from_mesh(cs.data); bmesh.ops.convex_hull(bmh, input=bmh.verts[:], use_existing_faces=False)
        co = np.array([v.co[:] for v in bmh.verts]); c0 = (co.min(0) + co.max(0)) / 2; sz = co.max(0) - co.min(0)
        for v in bmh.verts:
            for ax in (0, 2): v.co[ax] = c0[ax] + (v.co[ax] - c0[ax]) * max(0.3, (sz[ax] - 2 * wall) / sz[ax])
        bmh.to_mesh(cs.data); bmh.free(); cav = cs
    elif cav_mode == 'none': cav = None
    else: cav = L.shrink_proxy(cs, wall, decimate=decimate)
    e = _env(nbrs, clr); ex = [bpy.data.objects[n] for n in exact]
    if e is not None:
        _dbg(ob, 'solid'); L.boolean(ob, e, "DIFFERENCE"); _dbg(ob, 'env')
        for x in ex: L.boolean(ob, _ref(x, 'tmp'), 'DIFFERENCE')
        _dbg(ob, 'exact')
        for nm, dd in extra: L.boolean(ob, _env([nm], dd), 'DIFFERENCE')
        _dbg(ob, 'extra')
        ec = _env(nbrs, clr + wall + cav_extra)
        if cav is not None: L.boolean(cav, ec, "DIFFERENCE")
    if cav is not None: L.boolean(ob, cav, "DIFFERENCE")
    ob.name = name
    print("DROPPED_SLIVERS", name, _keep_largest(ob))
    n = L.mark_new_surfaces(ob, outer, uvf); L.flat_plane_faces(ob, back, uvf)
    _ref(ob, tag + "_final")
    return ob, uvf

def build_hub(o, isl, px, sid, tag, name, cx, cz, cut, back, pocket_r, tube_r, bore_r, bore_end, pocket_end, nbrs, wall=0.006, half=-1):
    uvf, col = L.flat_uv(o, _F(isl, sid), px)
    ob = _solid(o, isl, sid, uvf, cut, back, False); outer = _ref(ob, tag + "_outer_ref")
    cav = L.cylinder("cav", (cx, back - 0.02, cz), (cx, pocket_end, cz), pocket_r, seg=48)
    e = _env(nbrs, C.CLEAR)
    if e is not None: L.boolean(ob, e, "DIFFERENCE")
    if half:    # only the half away from the neighbours is hollowed
        zc = cz - 0.05 - 0.0015 if half < 0 else cz + 0.05 + 0.0015
        L.boolean(cav, L.box("half", (cx, 0.15, zc), (0.2, 0.3, 0.1)), "INTERSECT")
    L.boolean(ob, cav, "DIFFERENCE"); ob.name = name
    L.boolean(ob, L.cylinder("tube", (cx, back - 0.001, cz), (cx, pocket_end - 0.006, cz), tube_r, seg=32), "UNION")
    e = _env(nbrs, C.CLEAR)
    if e is not None: L.boolean(ob, e, "DIFFERENCE")
    L.boolean(ob, L.cylinder("bore", (cx, back - 0.02, cz), (cx, bore_end, cz), bore_r, seg=32), "DIFFERENCE")
    n = L.mark_new_surfaces(ob, outer, uvf); L.flat_plane_faces(ob, back, uvf)
    L.bevel_edges(ob, lambda p: abs(p.y - back) < 1e-5, 0.0006)
    _ref(ob, tag + "_final")
    return ob, uvf

def build06(o, isl, px, built):
    return build_bar(o, isl, px, 54, "06", "06_Knee_guard", 0.118, 0.108, 0.005, ["05_outer_ref", "02_outer_ref", "03_outer_ref"], cav_extra=0.004)

def build07(o, isl, px, built):
    return build_bar(o, isl, px, 13, "07", "07_Shin_plate", 0.101, 0.091, 0.005, ["05_outer_ref", "06_outer_ref", "02_outer_ref", "03_outer_ref"], fuse=True)

def build08(o, isl, px, built):
    return build_hub(o, isl, px, 8, "08", "08_Ankle_hub", 0.4180, -0.2675, 0.103, 0.093, 0.0265, 0.019, 0.011, 0.205, 0.208, ["07_outer_ref"])

def build09(o, isl, px, built):
    ob, uvf = build_bar(o, isl, px, (35, 49), "09", "09_Foot", 0.119, 0.109, 0.005, ["08_outer_ref", "07_outer_ref"], fuse=True, cav_sid=35, exact=["07_Shin_plate", "08_Ankle_hub"], clr=0.0009)
    # a 1 mm tip of the master foot pokes into the shin corner (the shin envelope boolean does not clear it): trim it with a small measured box
    L.boolean(ob, L.box("tip", (0.3868, 0.1575, -0.2438), (0.008, 0.050, 0.008)), "DIFFERENCE")
    return ob, uvf

def build10(o, isl, px, built):
    return build_bar(o, isl, px, 43, "10", "10_Toe_armour_A", 0.097, 0.087, 0.004, ["09_outer_ref"])

def build11(o, isl, px, built):
    return build_bar(o, isl, px, 46, "11", "11_Toe_armour_B", 0.178, 0.168, 0.004, ["09_outer_ref", "10_outer_ref"], decimate=0.1)
