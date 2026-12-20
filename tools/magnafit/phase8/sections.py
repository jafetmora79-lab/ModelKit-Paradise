"""blender -b arm_*.blend -P sections.py -- <outdir> <s1> <s2> ... : capped cross-sections of all pieces at the given arm-axis positions (looking from the hand side), flat colour per piece"""
import sys, os
HERE = os.path.dirname(os.path.abspath(__file__)); sys.path.insert(0, HERE)
import bpy, bmesh, numpy as np, p8lib as L
from mathutils import Vector
args = sys.argv[sys.argv.index("--") + 1:]; out = args[0]; ss = [float(x) for x in args[1:]]; os.makedirs(out, exist_ok=True)
sc = L.setup(760); sc.display.shading.color_type = 'OBJECT'; sc.display.shading.light = 'FLAT'
import slabs as SL; OFF = SL.smin(); AX = Vector(L.AX)
P = [o for o in bpy.data.objects if o.type == 'MESH' and o.name.startswith("Arm_L_")]
pal = [(.8, .2, .2), (.2, .6, .9), (.9, .8, .2), (.3, .8, .3), (.8, .4, .9), (.95, .95, .95), (.5, .3, .1), (.1, .8, .8), (.9, .5, .5), (.4, .4, .9)]
for s in ss:
    cp = []
    for i, o in enumerate(P):
        bm = bmesh.new(); bm.from_mesh(o.data); geom = list(bm.verts) + list(bm.edges) + list(bm.faces)
        bmesh.ops.bisect_plane(bm, geom=geom, plane_co=Vector(AX * (s + OFF)), plane_no=AX, clear_outer=True)
        be = [e for e in bm.edges if e.is_boundary]
        if be: bmesh.ops.holes_fill(bm, edges=be, sides=4000)
        me = bpy.data.meshes.new("c"); bm.to_mesh(me); bm.free()
        if len(me.polygons) == 0: continue
        ob = bpy.data.objects.new("c_" + o.name, me); sc.collection.objects.link(ob); m_ = bpy.data.materials.new('m'); m_.diffuse_color = (*pal[i % 10], 1); ob.data.materials.append(m_); cp.append(ob)
    c = Vector(L.bbox(cp)[0]) * 0 + Vector(((np.array(L.bbox(cp)[0]) + np.array(L.bbox(cp)[1])) / 2))
    L.shoot(cp, f"{out}/sec_{s:.3f}.png", tuple(AX), centre=c, extent=0.30, clay=True)
    for ob in cp: bpy.data.objects.remove(ob)
print("SECTIONS done")
