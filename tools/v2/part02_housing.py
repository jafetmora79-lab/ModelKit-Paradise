"""02 Hip housing: structural base of the upper leg. Master shells 39 (octagon body) + 63 (top block) are united into ONE exterior,
hollowed (open back, towards the body), given an axle boss + bore for the hip pivot, ribs, and receivers cut as the exact negatives of
the parts that sit on it (plate seat + peg sockets, band seat + blade tab)."""
import bpy, bmesh, math
import numpy as np
from mathutils import Vector
import v2lib as L
import connectors as C
import part04_band as P4

CUT_Y, BACK_Y = 0.131, 0.117     # flat open back (mating plane towards the body)
WALL = 0.011
AX_R = 0.016                     # hip axle shaft radius (reserved); bore = AX_R + clearance
BOSS_R = 0.029
ROOF_Z = -0.0985                 # flat roof of the cavity

def build(o, isl, px, built):
    me = o.data
    # hip axis from the master's hub caps (28 outer, 31 inner)
    hv = np.array([me.vertices[v].co[:] for f in isl[28] for v in me.polygons[f].vertices])
    cx, cz = (hv[:, 0].min()+hv[:, 0].max())/2, (hv[:, 2].min()+hv[:, 2].max())/2
    print("hip axis x,z", round(cx, 4), round(cz, 4))
    dark = [f for f in isl[39] if (lambda c: c.max() < 0.45 and c.max() > 0.12)(L.face_color(o, f, px)**(1/2.2))]
    uv_flat, col = L.flat_uv(o, dark or isl[39], px)
    # 1. each master shell is closed on its own (flat cut, straight skirt to the mating plane, flat cap), then the two solids are united
    def solid(fl, back, name):
        ob = L.extract(o, fl, name); bm = bmesh.new(); bm.from_mesh(ob.data)
        L.close_back(bm, CUT_Y, back, flat_uv_co=uv_flat); bm.to_mesh(ob.data); bm.free(); return ob
    a = solid(isl[39], BACK_Y, "h39"); b = solid(isl[63], BACK_Y + 0.003, "h63")
    L.boolean(a, b, "UNION")   # block back is 0.6 mm (x10 in game units: 6 mm) in front of the body back: avoids coplanar faces
    outer = a.copy(); outer.data = a.data.copy(); bpy.context.scene.collection.objects.link(outer); outer.name = "outer_ref"
    # 2. cavity = body solid prolonged backwards, simplified, shrunk by the wall; subtracted from the exterior (opens the back)
    c1 = L.shrink_proxy(solid(isl[39], BACK_Y - 0.02, "c39"), WALL, decimate=0.18)
    L.boolean(c1, L.box('roof', (0.40, 0.15, ROOF_Z - 0.1), (0.4, 0.4, 0.2)), 'INTERSECT')   # flat cavity roof under the solid top block
    cav = c1     # only the octagon body is hollow; the small top block stays solid (it carries the plate seat, pegs sockets and band seat)
    cav_keep = cav.copy(); cav_keep.data = cav.data.copy(); bpy.context.scene.collection.objects.link(cav_keep)
    L.boolean(a, cav, "DIFFERENCE")
    ob = a; ob.name = "02_Hip_housing"
    # 3. hip axle boss (tube along Y) + three ribs tying it to the walls
    L.boolean(ob, L.cylinder("boss", (cx, BACK_Y + 0.001, cz), (cx, 0.196, cz), BOSS_R, seg=32), "UNION")
    for ang in (90, 210, 330):
        r = math.radians(ang); d = Vector((math.cos(r), 0, math.sin(r)))
        rib = L.box("rib", (cx + d.x*0.045, 0.1575, cz + d.z*0.045), (0.006, 0.077, 0.07))
        rib.rotation_euler = (0, -r + math.pi/2, 0); bpy.context.view_layer.update()
        rib.data.transform(rib.matrix_world); rib.location = (0,0,0); rib.rotation_euler = (0,0,0)
        # keep only the part of the rib inside the cavity
        ck = cav_keep.copy(); ck.data = cav_keep.data.copy(); bpy.context.scene.collection.objects.link(ck)
        L.boolean(rib, ck, "INTERSECT")
        L.boolean(ob, rib, "UNION")
    # 4. (the plate sockets are drilled into the solid top block in step 6)
    # 6. negatives of the neighbours: plate envelope (seat + pegs) and band envelope
    t1 = bpy.data.objects.get("01_cut_tool")      # plate shell dilated by the clearance; carved from the housing (plate rim / skirt overlap of the master)
    if t1 is not None:
        tc = t1.copy(); tc.data = t1.data.copy(); bpy.context.scene.collection.objects.link(tc)
        L.boolean(ob, tc, "DIFFERENCE")
    for nm in ("04_cut_tool",):
        t = bpy.data.objects.get(nm)
        if t is not None:
            tc = t.copy(); tc.data = t.data.copy(); bpy.context.scene.collection.objects.link(tc)
            L.boolean(ob, tc, "DIFFERENCE")
    (sx0, sx1), (sy0, sy1) = (C.PLATE_SEAT_BOX[0][0]-0.014, C.PLATE_SEAT_BOX[0][1]+0.010), (0.150, C.PLATE_SEAT_BOX[1][1]+0.002)   # housing seat is larger than the pad: the plate rim and boss feet land on it too
    seat = L.box("seat", ((sx0+sx1)/2, (sy0+sy1)/2, C.PLATE_SEAT_Z + 0.02 - C.CLEAR), (sx1-sx0, sy1-sy0, 0.04))      # flat seat the plate pad rests on
    L.boolean(ob, seat, "DIFFERENCE")
    for (px_, py_) in C.PLATE_PEGS:      # peg sockets: wider by 1.6x clearance, 4 mm deeper than the peg
        L.boolean(ob, L.peg("sock", (px_, py_, C.PLATE_SEAT_Z + 0.003), (0, 0, -1), C.PLATE_PEG_R + C.CLEAR*3, C.PLATE_PEG_LEN + 0.006, chamfer=0.0015), "DIFFERENCE")
    # 6b. blade tab for the band (into the band's open end), root buried in the housing
    p0, t0 = P4.tab_geometry()
    tw = (P4.THICK[0] - 2*P4.WALL) - 2*C.CLEAR; th_y = (P4.Y_WIDTH - 2*P4.WALL) - 2*C.CLEAR
    L_in, L_out = C.BAND_TAB_LEN_IN, C.BAND_TAB_LEN_OUT
    c = p0 + t0*((L_out - L_in)/2); length = L_in + L_out
    ang = math.atan2(t0.x, t0.y)            # rotation about Y so local Z follows t0 in XZ
    tab = L.prism("tab", (c.x, P4.Y_CENTER, c.y), tw, th_y, length, chamfer=0.0035)
    from mathutils import Matrix
    tab.data.transform(Matrix.Translation(-Vector((c.x, P4.Y_CENTER, c.y)))); tab.data.transform(Matrix.Rotation(ang, 4, 'Y')); tab.data.transform(Matrix.Translation(Vector((c.x, P4.Y_CENTER, c.y))))
    L.boolean(ob, tab, "UNION")
    # 7. hip axle bore, straight through boss and outer wall (reserved for the future axle)
    L.boolean(ob, L.cylinder("bore", (cx, 0.09, cz), (cx, 0.26, cz), AX_R + C.CLEAR, seg=32), "DIFFERENCE")
    # interior + new faces -> flat colour
    n = L.mark_new_surfaces(ob, outer, uv_flat)
    print("housing flat faces", n)
    nb = L.bevel_edges(ob, lambda p: abs(p.y - BACK_Y) < 1e-5, 0.0008)
    outer.name = "02_outer_ref"; outer.hide_render = True; outer.hide_viewport = True
    bpy.data.objects.remove(cav_keep, do_unlink=True)
    return ob, uv_flat
