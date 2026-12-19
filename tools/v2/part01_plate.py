"""01 Shoulder plate: keep the cream/orange exterior of master shell 25, rebuild the back as a hollow armour shell with a flat mating rim,
inner reinforcement bosses and two seat pegs. Run through build_parts.py."""
import bpy, bmesh, math
import numpy as np
from mathutils import Vector
import v2lib as L
import connectors as C

CUT_Y   = 0.186
SKIRT_Y = 0.162      # rim extruded straight back to this plane (mating plane)
WALL    = 0.010
PEG_R, PEG_LEN = 0.0085, 0.014

def build(o, isl, px):
    fl = isl[25]
    cream = [f for f in fl if (lambda c: c[2] > 0.45*c[0] and c[0] > 0.5)(L.face_color(o, f, px) ** (1/2.2))]
    uv_flat, col = L.flat_uv(o, cream, px)
    # outer solid: original exterior, flat cut, straight skirt back to the mating plane, flat back cap
    ob = L.extract(o, fl, "01_Shoulder_plate")
    bm = bmesh.new(); bm.from_mesh(ob.data); L.close_back(bm, CUT_Y, SKIRT_Y, flat_uv_co=uv_flat); bm.to_mesh(ob.data); bm.free()
    outer = ob.copy(); outer.data = ob.data.copy(); bpy.context.scene.collection.objects.link(outer); outer.name = "outer_ref"
    # cavity: same solid reaching further back, simplified and shrunk by the wall thickness
    cv = L.extract(o, fl, "cav_src")
    bm = bmesh.new(); bm.from_mesh(cv.data); L.close_back(bm, CUT_Y, SKIRT_Y - 0.02); bm.to_mesh(cv.data); bm.free()
    cav = L.shrink_proxy(cv, WALL); bpy.data.objects.remove(cv, do_unlink=True)
    L.boolean(ob, cav, "DIFFERENCE")
    # tool for the housing: the bare plate shell (no connectors) dilated by the clearance
    tool = ob.copy(); tool.data = ob.data.copy(); bpy.context.scene.collection.objects.link(tool); tool.name = "01_cut_tool"
    bpy.context.view_layer.objects.active = tool
    md = tool.modifiers.new("d", "DISPLACE"); md.direction = 'NORMAL'; md.strength = C.CLEAR; md.mid_level = 0.0
    bpy.ops.object.modifier_apply(modifier="d")
    # connectors: flat seat pad + reinforcing bosses inside + two pegs on the underside (axis -Z)
    (x0, x1), (y0, y1) = C.PLATE_SEAT_BOX
    pad = L.box("pad", ((x0+x1)/2, (y0+y1)/2, C.PLATE_SEAT_Z + 0.0045), (x1-x0, y1-y0, 0.009))
    L.boolean(ob, pad, "UNION")
    for (px_, py_) in C.PLATE_PEGS:
        L.boolean(ob, L.cylinder("boss", (px_, py_, C.PLATE_SEAT_Z + 0.002), (px_, py_, C.PLATE_SEAT_Z + 0.022), 0.0095), "UNION")
        L.boolean(ob, L.peg("peg", (px_, py_, C.PLATE_SEAT_Z + 0.003), (0, 0, -1), C.PLATE_PEG_R, C.PLATE_PEG_LEN + 0.003), "UNION")
    n = L.mark_new_surfaces(ob, outer, uv_flat)
    nb = L.L_bevel(ob) if False else L.bevel_edges(ob, lambda p: abs(p.y - SKIRT_Y) < 1e-5, 0.0008)
    print("rim edges bevelled:", nb)
    print("interior faces flat-coloured:", n)
    tool.hide_render = True; tool.hide_viewport = True
    outer.name = "01_outer_ref"; outer.hide_render = True; outer.hide_viewport = True
    return ob, uv_flat
