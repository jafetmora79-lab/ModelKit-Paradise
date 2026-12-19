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

def _solid(o, isl, sid, uvf, cut, back, fuse):
    ob = L.extract(o, isl[sid], "s%d" % sid); bm = bmesh.new(); bm.from_mesh(ob.data)
    L.close_back(bm, cut, back, flat_uv_co=uvf); bm.to_mesh(ob.data); bm.free()
    if fuse: _selfunion(ob)
    return ob

def _ref(ob, name):
    r = ob.copy(); r.data = ob.data.copy(); bpy.context.scene.collection.objects.link(r); r.name = name
    r.hide_render = True; r.hide_viewport = True; return r

def build_bar(o, isl, px, sid, tag, name, cut, back, wall, nbrs, decimate=0.25, fuse=False, cav_nbrs=None):
    uvf, col = L.flat_uv(o, isl[sid], px)
    ob = _solid(o, isl, sid, uvf, cut, back, fuse); outer = _ref(ob, tag + "_outer_ref")
    cav = L.shrink_proxy(_solid(o, isl, sid, uvf, cut, back - 0.012, fuse), wall, decimate=decimate)
    e = _env(nbrs, C.CLEAR)
    if e is not None:
        L.boolean(ob, e, "DIFFERENCE")
        L.boolean(cav, _env(nbrs, C.CLEAR + wall + 0.0003), "DIFFERENCE")
    L.boolean(ob, cav, "DIFFERENCE"); ob.name = name
    n = L.mark_new_surfaces(ob, outer, uvf); L.flat_plane_faces(ob, back, uvf)
    return ob, uvf

def build_hub(o, isl, px, sid, tag, name, cx, cz, cut, back, pocket_r, tube_r, bore_r, bore_end, pocket_end, nbrs, wall=0.006, half=-1):
    uvf, col = L.flat_uv(o, isl[sid], px)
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
    return ob, uvf

def build06(o, isl, px, built):
    return build_bar(o, isl, px, 54, "06", "06_Knee_guard", 0.118, 0.108, 0.005, ["05_outer_ref", "02_outer_ref", "03_outer_ref"])

def build07(o, isl, px, built):
    return build_bar(o, isl, px, 13, "07", "07_Shin_plate", 0.101, 0.091, 0.005, ["05_outer_ref", "06_outer_ref", "02_outer_ref", "03_outer_ref"], fuse=True)

def build08(o, isl, px, built):
    return build_hub(o, isl, px, 8, "08", "08_Ankle_hub", 0.4180, -0.2675, 0.103, 0.093, 0.0265, 0.019, 0.011, 0.205, 0.208, ["07_outer_ref"])
