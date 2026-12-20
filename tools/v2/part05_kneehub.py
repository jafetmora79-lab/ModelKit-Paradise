"""05 Knee hub: master shell 7 (already a clean closed cylinder with flanges). Exterior kept as is; the inner end is opened into a hollow
moulded shell (wall .006) with an axle tube, and a blind axle bore (r .0124) is cut from the inner end up to just short of the outer face
(the outer face art stays intact). Trimmed to clear the hip housing (clearance .0004) where the master hub overlaps it."""
import bpy, bmesh, math
import numpy as np
from mathutils import Vector
import v2lib as L
import connectors as C

CX, CZ = 0.4458, -0.1716
CUT_Y, BACK_Y = 0.108, 0.098
WALL = 0.006
BORE_R, TUBE_R = 0.0124, 0.021
BORE_END_Y = 0.196

def build(o, isl, px, built):
    uv_flat, col = L.flat_uv(o, isl[7], px)
    def solid(back):
        ob = L.extract(o, isl[7], "hub7"); bm = bmesh.new(); bm.from_mesh(ob.data)
        L.close_back(bm, CUT_Y, back, flat_uv_co=uv_flat); bm.to_mesh(ob.data); bm.free(); return ob
    ob = solid(BACK_Y)
    outer = ob.copy(); outer.data = ob.data.copy(); bpy.context.scene.collection.objects.link(outer); outer.name = "05_outer_ref"
    cav = L.cylinder("cav", (CX, BACK_Y - 0.02, CZ), (CX, 0.200, CZ), 0.0295, seg=48)    # plain round pocket: a shrunk copy of the flanged hub folds and breaks through the front dish
    def dil(src, d):
        tc = src.copy(); tc.data = src.data.copy(); bpy.context.scene.collection.objects.link(tc)
        bpy.context.view_layer.objects.active = tc
        md = tc.modifiers.new("d", "DISPLACE"); md.direction = 'NORMAL'; md.strength = d; md.mid_level = 0.0
        bpy.ops.object.modifier_apply(modifier="d"); return tc
    import part03_hiphub as P3
    def envelope(d):        # housing (dilated copy) + hip cap (exact cylinder grown by d) merged into ONE tool
        s = bpy.data.objects.get("02_outer_ref"); t = dil(s, d) if s is not None else None
        cap = L.cylinder("capenv", (P3.CX, P3.BACK_Y - d, P3.CZ), (P3.CX, 0.2295 + d, P3.CZ), 0.0441 + d, seg=48)
        if t is None: return cap
        L.boolean(t, cap, "UNION"); return t
    L.boolean(ob, envelope(C.CLEAR), "DIFFERENCE")
    # the neighbours bite into the upper (+z) half of the master hub, so only the lower half is hollowed: the upper half stays solid plastic
    L.boolean(cav, L.box("lowerhalf", (CX, 0.15, CZ - 0.05 - 0.0015), (0.2, 0.3, 0.1)), "INTERSECT")
    L.boolean(ob, cav, "DIFFERENCE")
    ob.name = "05_Knee_hub"
    L.boolean(ob, L.cylinder("tube", (CX, BACK_Y - 0.001, CZ), (CX, 0.2073, CZ), TUBE_R, seg=32), "UNION")
    L.boolean(ob, envelope(C.CLEAR), "DIFFERENCE")      # the tube must clear them too
    L.boolean(ob, L.cylinder("bore", (CX, BACK_Y - 0.02, CZ), (CX, BORE_END_Y, CZ), BORE_R, seg=32), "DIFFERENCE")
    n = L.mark_new_surfaces(ob, outer, uv_flat)
    L.flat_plane_faces(ob, BACK_Y, uv_flat)
    L.bevel_edges(ob, lambda p: abs(p.y - BACK_Y) < 1e-5, 0.0006)
    outer.hide_render = True; outer.hide_viewport = True
    return ob, uv_flat
