"""03 Hip hub: the visible outer cap of the hip joint (master shell 28) rebuilt as a hollow moulded axle-head cap with a through axle that
runs along the hip axis (Y) through the housing bore. The loose inner cap (shell 31, hidden behind the housing) is not a separate part:
the axle tip takes its place (reserved receiver in the chassis boss)."""
import bpy, bmesh, math
import numpy as np
from mathutils import Vector
import v2lib as L
import connectors as C
import part02_housing as H

CX, CZ = 0.4031, -0.1238                # hip axis (x, z)
HOUSING_OUT_Y = 0.1988
BACK_Y = HOUSING_OUT_Y + 0.0007         # cap back plane: 0.7 mm off the housing outer face
CUT_Y = 0.203
WALL = 0.005
TIP_Y = 0.099                            # axle tip inside the chassis boss (reserved)

def build(o, isl, px, built):
    uv_flat, col = L.flat_uv(o, isl[28], px)
    def solid(back):
        ob = L.extract(o, isl[28], "hub28"); bm = bmesh.new(); bm.from_mesh(ob.data)
        L.close_back(bm, CUT_Y, back, flat_uv_co=uv_flat); bm.to_mesh(ob.data); bm.free(); return ob
    ob = solid(BACK_Y)
    outer = ob.copy(); outer.data = ob.data.copy(); bpy.context.scene.collection.objects.link(outer); outer.name = "03_outer_ref"
    cav = L.cylinder("cav", (CX, BACK_Y - 0.01, CZ), (CX, 0.2145, CZ), 0.033, seg=48)   # simple round pocket: the cap front is stepped, a shrunk copy folds
    L.boolean(ob, cav, "DIFFERENCE")
    ob.name = "03_Hip_hub"
    L.boolean(ob, L.cylinder("boss", (CX, BACK_Y, CZ), (CX, 0.2185, CZ), 0.026, seg=32), "UNION")
    L.boolean(ob, L.peg("axle", (CX, 0.2185, CZ), (0, -1, 0), H.AX_R, 0.2185 - TIP_Y, chamfer=0.003, seg=32), "UNION")
    n = L.mark_new_surfaces(ob, outer, uv_flat)
    L.flat_plane_faces(ob, BACK_Y, uv_flat)
    L.bevel_edges(ob, lambda p: abs(p.y - BACK_Y) < 1e-5, 0.0006)
    outer.hide_render = True; outer.hide_viewport = True
    return ob, uv_flat
