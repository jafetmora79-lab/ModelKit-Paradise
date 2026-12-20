"""04 Thigh armour band: the visible olive bent bar of master shell 0 (about 100 clean faces, the rest of the 450 chassis-fusion faces
in this area are shards/chassis and are NOT used). Rebuilt as a clean swept bar that follows the measured silhouette, hollow, open at
its lower end (sleeve over a housing tab), exterior UVs transferred from the original olive faces."""
import bpy, bmesh, math, json, os
import numpy as np
from mathutils import Vector
import v2lib as L
import connectors as C

# measured from the master (XZ plane, master units): silhouette of the connected olive armour piece of shell 0 (137 faces), centre line per row/column
_P0, _P1, _C, _TOP = (0.451, -0.090), (0.461, -0.030), (0.470, 0.019), (0.352, 0.040)
_d_in = (Vector(_C) - Vector(_P1)).normalized(); _d_out = (Vector(_TOP) - Vector(_C)).normalized()
CORNER_R = 0.014      # the bend is split in two smaller turns (chunky chamfered corner like the master)
SPINE = [_P0, _P1, (_C[0]-_d_in.x*CORNER_R, _C[1]-_d_in.y*CORNER_R), (_C[0]+_d_out.x*CORNER_R, _C[1]+_d_out.y*CORNER_R), _TOP]
THICK = [0.032, 0.035, 0.038, 0.036, 0.024]
Y_CENTER, Y_WIDTH = 0.1472, 0.0555   # master .1169-.1746; inboard face pulled 2.6 mm in to clear the housing rim plane (y .117)
CHAMFER = 0.0055
WALL = 0.0085

def band_source_faces(o, isl, px):
    me = o.data
    leg = [fi for fi in isl[0] if (lambda c: c.x > 0.352 and c.y > 0.07 and c.z < 0.14)(me.polygons[fi].center)]
    ol = set()
    for fi in leg:
        r, g, b = L.face_color(o, fi, px) ** (1/2.2)
        if g > b*1.25 and r > b*1.15 and g >= r*0.8 and max(r, g, b) > 0.2: ol.add(fi)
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

def _dilate(ob, d, name):
    t = ob.copy(); t.data = ob.data.copy(); bpy.context.scene.collection.objects.link(t); t.name = name
    bpy.context.view_layer.objects.active = t
    md = t.modifiers.new("d", "DISPLACE"); md.direction = 'NORMAL'; md.strength = d; md.mid_level = 0.0
    bpy.ops.object.modifier_apply(modifier="d"); t.hide_render = True; t.hide_viewport = True; return t

def build(o, isl, px, built):
    src_faces = band_source_faces(o, isl, px)
    src = L.extract(o, src_faces, "band_src")
    uv_flat, col = L.flat_uv(o, src_faces, px)
    outer = L.sweep_bar("04_outer_ref", SPINE, THICK, Y_CENTER, Y_WIDTH, CHAMFER)
    outer.hide_render = True; outer.hide_viewport = True; built["04_outer"] = outer
    cut = _dilate(outer, C.CLEAR, "04_cut_tool")            # envelope used by the housing (untrimmed band)
    cav = L.sweep_bar("cav", SPINE, [t-2*WALL for t in THICK], Y_CENTER, Y_WIDTH-2*WALL, max(CHAMFER-0.4*WALL, 0.002), extra_start=0.03, end_trim=WALL)
    bar = L.sweep_bar("04_Thigh_armor_band", SPINE, THICK, Y_CENTER, Y_WIDTH, CHAMFER)
    pl = bpy.data.objects.get("01_outer_ref")
    if pl is not None:          # the master band runs under the plate: conform to the plate envelope (clearance) and keep a wall behind the cut
        L.boolean(bar, _dilate(pl, C.CLEAR, "t_plate"), "DIFFERENCE")
        L.boolean(cav, _dilate(pl, C.CLEAR + WALL, "t_plate_w"), "DIFFERENCE")
    L.boolean(bar, cav, "DIFFERENCE")
    fill = np.mean([L.face_color(o, f, px) for f in src_faces], axis=0)
    n_ext = L.bake_texture(bar, src, outer, fill, size=1024, path=os.path.join(os.environ.get("V2_OUT", "."), "band_albedo.png"))
    print("band baked exterior faces", n_ext)
    bpy.data.objects.remove(src, do_unlink=True)
    return bar, uv_flat


def tab_geometry():
    """blade tab of the housing that enters the open lower end of the band along the lower segment axis (insertion axis = that axis, band moves down)"""
    p0 = Vector((SPINE[0][0], SPINE[0][1])); t0 = (Vector(SPINE[1]) - p0).normalized()
    return p0, t0
