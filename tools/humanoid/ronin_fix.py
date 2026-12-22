"""Ronin source repair, step 1: remove Meshy's fused sword hardware from the left hip and hand and rebuild that region from the
mirrored right side (the model is mirror symmetric to ~4 mm), keeping the two original grips (katana, wakizashi).
  blender -b --factory-startup -P tools/humanoid/ronin_fix.py     source/ronin/low.blend -> source/ronin/fixed_body.blend (+ grips)"""
import bpy, bmesh, numpy as np, os, sys
from mathutils import Vector, Matrix
CX = 0.0025
BOX = (0.26, 0.70, -0.60, 0.60, -0.17, 0.40)           # x0 x1 y0 y1 z0 z1: the left hip and hand zone to rebuild
# hilt axes fitted on the original geometry: (point, direction forward-up), grip start/end along the axis, grip radius
RODS = {"katana": ((0.512, -0.369, 0.325), (0.038, -0.893, 0.448), -0.200, 0.125),
        "wakizashi": ((0.565, -0.371, 0.212), (0.074, -0.966, 0.249), -0.100, 0.125)}
GRIP_R = 0.040
bpy.ops.wm.open_mainfile(filepath=os.path.abspath("source/ronin/low.blend"))
SC = bpy.context.scene; body = bpy.data.objects["ronin"]; me = body.data
def obj(name, m): o = bpy.data.objects.new(name, m); SC.collection.objects.link(o); return o
# ---- 1. keep the two original grips (tsuka + kashira) as separate objects
V = np.array([v.co[:] for v in me.vertices])
for name, (c, d, t0, t1) in RODS.items():
    c = np.array(c); d = np.array(d); d /= np.linalg.norm(d)
    t = (V - c) @ d; r = np.linalg.norm((V - c) - np.outer(t, d), axis=1)
    ok = (r < GRIP_R) & (t >= t0) & (t <= t1)
    nb = bmesh.new(); nb.from_mesh(me); nb.verts.ensure_lookup_table(); nb.faces.ensure_lookup_table()
    drop = [f for f in nb.faces if not all(ok[v.index] for v in f.verts)]
    bmesh.ops.delete(nb, geom=drop, context="FACES")
    nb.verts.ensure_lookup_table()
    for v in [v for v in nb.verts if not v.link_faces]: nb.verts.remove(v)
    m2 = bpy.data.meshes.new("grip_" + name); nb.to_mesh(m2); nb.free()
    for mt in me.materials: m2.materials.append(mt)
    o = obj("grip_" + name, m2); print("INFO grip", name, "faces", len(m2.polygons), "open edges", sum(1 for e in m2.edges if len([p for p in m2.polygons if e.index in [m2.loops[l].edge_index for l in p.loop_indices]]) == 1) if False else "")
# ---- 2. remove the hip/hand zone and rebuild it from the mirrored right side
def box_obj(name, b, grow=0.0):
    x0, x1, y0, y1, z0, z1 = b; bm = bmesh.new()
    bmesh.ops.create_cube(bm, size=1.0, matrix=Matrix.Translation(((x0 + x1) / 2, (y0 + y1) / 2, (z0 + z1) / 2)) @ Matrix.Diagonal((x1 - x0 + grow, y1 - y0 + grow, z1 - z0 + grow, 1.0)))
    m = bpy.data.meshes.new(name); bm.to_mesh(m); bm.free(); return obj(name, m)
def boolean(a, b, op, name):
    m = a.modifiers.new("b", "BOOLEAN"); m.operation = op; m.object = b; m.solver = "MANIFOLD"
    dg = bpy.context.evaluated_depsgraph_get(); r = bpy.data.meshes.new_from_object(a.evaluated_get(dg)); a.modifiers.remove(m)
    if not len(r.polygons): raise SystemExit("boolean returned nothing: " + name)
    return obj(name, r)
cutter = box_obj("cutter", BOX)
kept = boolean(body, cutter, "DIFFERENCE", "kept")
mir = body.copy(); mir.data = body.data.copy(); SC.collection.objects.link(mir)
mir.data.transform(Matrix.Translation((2 * CX, 0, 0)) @ Matrix.Scale(-1, 4, (1, 0, 0)))
bm = bmesh.new(); bm.from_mesh(mir.data); bmesh.ops.reverse_faces(bm, faces=bm.faces); bm.to_mesh(mir.data); bm.free()
tmpl = boolean(mir, cutter, "INTERSECT", "template")
fixed = boolean(kept, tmpl, "UNION", "fixed_body")
for o in (cutter, kept, mir, tmpl): bpy.data.objects.remove(o)
def stats(o):
    b = bmesh.new(); b.from_mesh(o.data); r = (len(b.faces), sum(1 for e in b.edges if len(e.link_faces) != 2), b.calc_volume(signed=True)); b.free(); return r
print("INFO source", stats(body), "fixed", stats(fixed))
fixed.data.materials.clear()
for mt in me.materials: fixed.data.materials.append(mt)
for p in fixed.data.polygons: p.material_index = 0; p.use_smooth = True
body.name = "ronin_source"; fixed.name = "ronin"; body.hide_set(True)
bpy.ops.wm.save_as_mainfile(filepath=os.path.abspath("source/ronin/fixed_body.blend"), compress=True)
print("INFO saved")
