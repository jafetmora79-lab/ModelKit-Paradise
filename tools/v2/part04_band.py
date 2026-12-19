"""04 Thigh armour band: the visible olive bent bar of master shell 0 (about 100 clean faces, the rest of the 450 chassis-fusion faces
in this area are shards/chassis and are NOT used). Rebuilt as a clean swept bar that follows the measured silhouette, hollow, open at
its lower end (sleeve over a housing tab), exterior UVs transferred from the original olive faces."""
import bpy, bmesh, math, json, os
import numpy as np
from mathutils import Vector
import v2lib as L
import connectors as C

# measured from the master (XZ plane, master units)
_C = (0.462, -0.020); _d_in = Vector((_C[0]-0.457, _C[1]+0.055)).normalized(); _d_out = Vector((0.392-_C[0], 0.033-_C[1])).normalized()
CORNER_R = 0.013      # the sharp bend is split in two smaller turns (chunky chamfered corner like the master)
TOP_TRIM = 0.6    # fraction of the upper segment kept: the master band runs into the plate; in the kit it stops just short of the plate rim
_TOP = (_C[0] + (0.392-_C[0])*TOP_TRIM, _C[1] + (0.033-_C[1])*TOP_TRIM)
SPINE = [(0.452, -0.090), (0.457, -0.055), (_C[0]-_d_in.x*CORNER_R, _C[1]-_d_in.y*CORNER_R), (_C[0]+_d_out.x*CORNER_R, _C[1]+_d_out.y*CORNER_R), _TOP]
THICK = [0.025, 0.027, 0.034, 0.034, 0.029]
Y_CENTER, Y_WIDTH = 0.1458, 0.0577
CHAMFER = 0.0055
WALL = 0.0085

def band_source_faces(o, isl, px):
    me = o.data
    leg = [fi for fi in isl[0] if (lambda c: c.x > 0.24 and c.y > 0.07 and c.z < 0.12)(me.polygons[fi].center)]
    ol = set()
    for fi in leg:
        r, g, b = L.face_color(o, fi, px) ** (1/2.2)
        if max(r, g, b) >= 0.25 and g > b*1.5 and r > b*1.3 and g >= r*0.85 and me.polygons[fi].area > 2e-5: ol.add(fi)
    # largest connected set
    key = lambda v: tuple(np.round(np.array(me.vertices[v].co)*1e4).astype(int))
    vf = {}
    for fi in ol:
        for v in me.polygons[fi].vertices: vf.setdefault(key(v), []).append(fi)
    seen = set(); best = []
    for fi in ol:
        if fi in seen: continue
        st = [fi]; seen.add(fi); c = []
        while st:
            a = st.pop(); c.append(a)
            for v in me.polygons[a].vertices:
                for g in vf[key(v)]:
                    if g not in seen: seen.add(g); st.append(g)
        if len(c) > len(best): best = c
    return best

def build(o, isl, px, built):
    src_faces = band_source_faces(o, isl, px)
    src = L.extract(o, src_faces, "band_src")
    uv_flat, col = L.flat_uv(o, src_faces, px)
    bar, outer = L.sweep_shell("04_Thigh_armor_band", SPINE, THICK, Y_CENTER, Y_WIDTH, CHAMFER, WALL)
    bar.data.materials.clear(); bar.data.materials.append(o.data.materials[0])
    nt, nf = L.transfer_uv(bar, src, only_faces_on=outer, max_dist=0.006, flat_uv_co=uv_flat, skip_axis_y=0.6)
    print("band uv transferred faces", nt, "flat", nf)
    built["04_outer"] = outer; outer.hide_render = True
    outer.name = "04_outer_ref"; outer.hide_viewport = True
    tool = outer.copy(); tool.data = outer.data.copy(); bpy.context.scene.collection.objects.link(tool); tool.name = "04_cut_tool"
    bpy.context.view_layer.objects.active = tool
    md = tool.modifiers.new("d", "DISPLACE"); md.direction = 'NORMAL'; md.strength = C.CLEAR; md.mid_level = 0.0
    bpy.ops.object.modifier_apply(modifier="d"); tool.hide_render = True; tool.hide_viewport = True
    bpy.data.objects.remove(src, do_unlink=True)
    return bar, uv_flat


def tab_geometry():
    """blade tab of the housing that enters the open lower end of the band along the lower segment axis (insertion axis = that axis, band moves down)"""
    p0 = Vector((SPINE[0][0], SPINE[0][1])); t0 = (Vector(SPINE[1]) - p0).normalized()
    return p0, t0
