"""Add Ronin's daisho (owner's corrected GLB: katana, wakizashi and a scabbard for each) to the cut kit.
  blender -b --factory-startup -P tools/humanoid/daisho.py        after cut.py (reads/writes source/ronin/parts.blend, parts.glb, report.json)
Each scabbard gets two round pegs into sockets drilled in the armour beside it; each sword slides into its scabbard (marker only,
the blade is already seated).  Materials are named pal_<Name> (flat colours) and are mapped to painted texture blocks at export."""
import bpy, bmesh, json, math, os
from mathutils import Vector
from mathutils.bvhtree import BVHTree
KEY = "ronin"; SRC = "assets/kits/ronin_src/ronin_daisho.glb"; CLEAR = 0.0008
bpy.ops.wm.open_mainfile(filepath=os.path.abspath("source/%s/parts.blend" % KEY)); SC = bpy.context.scene
R = json.load(open("source/%s/report.json" % KEY))
for o in [o for o in SC.collection.objects if o.name.startswith("Daisho_")]: bpy.data.objects.remove(o)       # idempotent
R["joints"] = [j for j in R["joints"] if not j["child"].startswith("Daisho_")]
for n in [n for n in R["parts"] if n.startswith("Daisho_")]: R["parts"].pop(n); R["modules"].pop(n, None)
body = {o.name: o for o in SC.collection.objects if o.type == "MESH"}
before = set(bpy.data.objects.keys()); bpy.ops.import_scene.gltf(filepath=os.path.abspath(SRC))
new = {o.name: o for o in bpy.data.objects if o.name not in before and o.type == "MESH"}
ren = {"Katana": "Daisho_Katana", "Katana_Saya": "Daisho_Katana_Saya", "Wakizashi": "Daisho_Wakizashi", "Wakizashi_Saya": "Daisho_Wakizashi_Saya"}
import mathutils
for o in new.values():                                           # bake the importer's node transforms into the vertices
    mw = o.matrix_world.copy(); o.parent = None; o.data.transform(mw); o.matrix_world = mathutils.Matrix.Identity(4)
for o in list(bpy.data.objects):
    if o.name not in before and o.type != "MESH": bpy.data.objects.remove(o)
for o in new.values():
    for i, ms in enumerate(o.material_slots):
        m = ms.material; c = m.node_tree.nodes["Principled BSDF"].inputs["Base Color"].default_value[:] if m and m.use_nodes else (0.5, 0.5, 0.5, 1)
        pm = bpy.data.materials.get("pal_" + m.name.split(".")[0]) or bpy.data.materials.new("pal_" + m.name.split(".")[0])
        pm.use_nodes = True; pm.node_tree.nodes["Principled BSDF"].inputs["Base Color"].default_value = c; ms.material = pm
    bm = bmesh.new(); bm.from_mesh(o.data); bmesh.ops.remove_doubles(bm, verts=bm.verts, dist=1e-6); bmesh.ops.triangulate(bm, faces=bm.faces[:]); bm.to_mesh(o.data); bm.free()
    o.data.uv_layers.clear() if False else None
parts = {ren[n]: o for n, o in new.items()}
for n, o in parts.items(): o.name = n; o.data.name = n; o.parent = None
def tree(o):
    o.data.calc_loop_triangles(); return BVHTree.FromPolygons([v.co.copy() for v in o.data.vertices], [list(t.vertices) for t in o.data.loop_triangles])
def boolean(a, b, op):
    m = a.modifiers.new("b", "BOOLEAN"); m.operation = op; m.object = b; m.solver = "MANIFOLD"
    me = bpy.data.meshes.new_from_object(a.evaluated_get(bpy.context.evaluated_depsgraph_get())); a.modifiers.remove(m)
    a.data = me
def cyl(p, d, r, a, b):
    nb = bmesh.new(); bmesh.ops.create_cone(nb, cap_ends=True, segments=24, radius1=r, radius2=r, depth=b - a, matrix=__import__("mathutils").Matrix.Translation(p + d * ((a + b) / 2)) @ d.to_track_quat("Z", "Y").to_matrix().to_4x4())
    me = bpy.data.meshes.new("cyl"); nb.to_mesh(me); nb.free(); o = bpy.data.objects.new("cyl", me); SC.collection.objects.link(o)
    mat = parts_mat(); me.materials.append(mat); return o
def parts_mat():
    return bpy.data.materials.get("pal_Brass") or bpy.data.materials.new("pal_Brass")
def volume(o): nb = bmesh.new(); nb.from_mesh(o.data); v = nb.calc_volume(signed=True); nb.free(); return v
def open_edges(o): nb = bmesh.new(); nb.from_mesh(o.data); n = sum(1 for e in nb.edges if len(e.link_faces) != 2); nb.free(); return n
BT = {n: tree(o) for n, o in body.items()}; joints = []
for kind in ("Katana", "Wakizashi"):
    saya = parts["Daisho_%s_Saya" % kind]; sw = parts["Daisho_%s" % kind]
    xs = [v.co.x for v in saya.data.vertices]; x0 = min(xs)
    cands = []                                                    # inboard vertices and the armour piece they face
    for v in saya.data.vertices:
        if v.co.x > x0 + 0.004: continue
        best = min(((BT[n].find_nearest(v.co, 0.05), n) for n in BT), key=lambda t: t[0][3] if t[0][0] is not None else 9.0)
        if best[0][0] is None: continue
        d = best[0][0] - v.co
        if d.length < 1e-6 or abs(d.normalized().x) < 0.5: continue
        cands.append((d.length, v.co.copy(), best[0][0].copy(), best[1]))
    print("DAISHO cands", kind, len(cands), "x0", round(x0, 4), "inboard verts", sum(1 for v in saya.data.vertices if v.co.x <= x0 + 0.004)); cands.sort(key=lambda c: c[0]); lo = min(c[1].y for c in cands); hi = max(c[1].y for c in cands)
    chosen = []; bestcost = 9.0                                  # two pegs, far apart along the scabbard, both into the same armour piece
    for T in {c[3] for c in cands}:
        cs = [c for c in cands if c[3] == T and c[0] < 0.04]; pick = []
        for c in cs:
            if all((c[1] - k[1]).length > 0.30 * (hi - lo) for k in pick): pick.append(c)
            if len(pick) == 2: break
        if len(pick) == 2 and sum(c[0] for c in pick) < bestcost: bestcost = sum(c[0] for c in pick); chosen = pick
    assert len(chosen) == 2, (kind, len(cands), [round(c[0], 4) for c in cands[:5]])
    print("DAISHO", kind, "pegs", [(round(c[0], 4), c[3]) for c in chosen])
    for k, (gap, q, hit, target) in enumerate(chosen):
        d = (hit - q).normalized(); r = 0.0075; depth = 0.030
        pin = cyl(q, d, r, -0.006, gap + depth); boolean(saya, pin, "UNION"); bpy.data.objects.remove(pin)
        hole = cyl(hit, d, r + CLEAR, -0.004, depth + 0.0016); boolean(body[target], hole, "DIFFERENCE"); bpy.data.objects.remove(hole)
        if k == 0:
            joints.append(dict(child=saya.name, parent=target, planned_parent=target, contact_area=0.0, peg=dict(point=list(q), axis=list(d), radius=r, depth=gap + depth, anchor=0.006, shape="round", spin=0.0,
                                                                          marker_radius=r, offset=0.0, count=2, second=[list(chosen[1][1])])))
    # the sword slides into its scabbard: marker at the mouth, along the blade
    sv = sw.data.vertices; ys = sorted(v.co.y for v in sv); lowy = [v.co for v in sv if v.co.y < ys[0] + 0.01]
    tip = sum(lowy, Vector()) / len(lowy); sv_ = [v.co for v in saya.data.vertices]; mouth_y = min(p.y for p in sv_) if False else None
    s0 = sum((v.co for v in sw.data.vertices), Vector()) / len(sw.data.vertices)
    axis = (tip - s0).normalized()
    mouth = [v.co for v in saya.data.vertices if (v.co - tip).dot(-axis) < 0.0]
    joints.append(dict(child=sw.name, parent=saya.name, planned_parent=saya.name, contact_area=0.0, peg=dict(point=list(s0), axis=list(-axis), radius=0.02, depth=0.04, anchor=0.0, shape="round", spin=0.0, marker_radius=0.02, offset=0.0, count=1, second=[])))
for n, o in {**body, **parts}.items():
    for p in o.data.polygons: p.use_smooth = True
R["joints"] += joints
for n in parts: R["modules"][n] = "Weapons"; R["parts"][n] = dict(triangles=len(parts[n].data.polygons), open_edges=open_edges(parts[n]), pieces=1, volume=volume(parts[n]))
for n in body: R["parts"][n].update(triangles=len(body[n].data.polygons), open_edges=open_edges(body[n]), volume=volume(body[n]))
R.pop("order", None)
json.dump(R, open("source/%s/report.json" % KEY, "w"), indent=1)
for o in list(bpy.data.objects):
    if o.type != "MESH": bpy.data.objects.remove(o)
bpy.ops.export_scene.gltf(filepath=os.path.abspath("source/%s/parts.glb" % KEY), export_image_format="NONE")
bpy.ops.wm.save_as_mainfile(filepath=os.path.abspath("source/%s/parts.blend" % KEY))
print("DAISHO done", {n: (len(o.data.polygons), open_edges(o)) for n, o in parts.items()}, "open body", [n for n in body if open_edges(body[n])])
