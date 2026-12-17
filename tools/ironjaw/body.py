"""Turn the two solid chassis blocks into an inner frame: pockets sunk into the flat faces that armour covers, with drums, pipes
and pistons inside. No original (textured) surface is touched, every socket stays where it was.
  blender -b source/ironjaw/ironjaw.blend -P tools/ironjaw/body.py -- <picture dir>      (run cut.py first)"""
import bpy, bmesh, sys, os, math, json
from mathutils import Vector, Matrix
from mathutils.bvhtree import BVHTree
out = sys.argv[sys.argv.index("--") + 1]; os.makedirs(out, exist_ok=True); SC = bpy.context.scene
src = open(os.path.join(os.path.dirname(os.path.abspath(__file__)), "cut.py")).read()
sm = bpy.data.objects["Front_L_Upper"].data; tex = sm.materials[0]; cap = sm.materials[1]
exec(src[src.index("def obj(name"):src.index("SOURCE_VOLUME =")])
metal = bpy.data.materials.new("metal"); metal.diffuse_color = (0.22, 0.24, 0.27, 1)
def rod(a, b, r, mat=1):
    d = b - a; nb = bmesh.new()
    bmesh.ops.create_cone(nb, cap_ends=True, segments=28, radius1=r, radius2=r, depth=d.length, matrix=Matrix.Translation((a + b) / 2) @ d.to_track_quat("Z", "Y").to_matrix().to_4x4())
    o = from_bm("rod", nb)
    if mat == 2:
        o.data.materials.append(metal)
        for p in o.data.polygons: p.material_index = 2
    return o
def box(lo, hi):
    nb = bmesh.new(); bmesh.ops.create_cube(nb, size=1, matrix=Matrix.Translation((Vector(lo) + Vector(hi)) / 2) @ Matrix.Diagonal((*(Vector(hi) - Vector(lo)), 1)))
    return from_bm("box", nb)
def skin(o): return sum(p.area for p in o.data.polygons if p.material_index == 0)
V = Vector
# pockets: (axis of the face, its position, +1/-1 outward, range a, range b, depth). top: a = x, b = y. sides: a = y, b = z
def top(x0, x1, y0, y1, depth): return ("z", 0.12, 1, (x0, x1), (y0, y1), depth)
def side(x, s, y0, y1, z0, z1, depth=0.028): return ("x", x, s, (y0, y1), (z0, z1), depth)
PLAN = {
    "Chassis_Front": [top(-0.075, 0.140, -0.420, -0.338, 0.052), top(-0.075, 0.140, -0.282, -0.214, 0.052), top(-0.044, 0.114, -0.184, -0.080, 0.052),
                      side(0.135, 1, -0.185, -0.076, 0.070, 0.104), side(0.135, 1, -0.185, -0.076, -0.052, 0.006),
                      side(-0.065, -1, -0.185, -0.076, 0.070, 0.104), side(-0.065, -1, -0.185, -0.076, -0.048, 0.002)],
    "Chassis_Rear": [top(-0.070, 0.135, 0.004, 0.046, 0.048), top(-0.070, 0.140, 0.100, 0.168, 0.040), top(-0.070, 0.140, 0.194, 0.258, 0.048),
                     side(0.175, 1, 0.030, 0.090, -0.018, 0.100, 0.032), side(0.175, 1, 0.170, 0.216, -0.018, 0.100, 0.032),
                     side(-0.105, -1, 0.012, 0.090, -0.018, 0.100, 0.032), side(-0.105, -1, 0.168, 0.216, -0.018, 0.100, 0.032)],
}
for name, pockets in PLAN.items():
    o = bpy.data.objects[name]; before = skin(o); o = obj(name + "_work", o.data.copy()); done = 0
    o.data.materials.append(metal)
    for i, (axis, pos, s, ra0, rb0, depth0) in enumerate(pockets):
        for k in (0.0, 0.08, 0.16, 0.24, 0.32):                      # shrink until the pocket stays behind the covered face
            ra = (ra0[0] + (ra0[1] - ra0[0]) * k / 2, ra0[1] - (ra0[1] - ra0[0]) * k / 2)
            rb = (rb0[0] + (rb0[1] - rb0[0]) * k / 2, rb0[1] - (rb0[1] - rb0[0]) * k / 2); depth = depth0 * (1 - k)
            if axis == "z": lo, hi = (ra[0], rb[0], pos - depth), (ra[1], rb[1], pos + 0.003)
            else: lo, hi = (min(pos - s * depth, pos + s * 0.003), ra[0], rb[0]), (max(pos - s * depth, pos + s * 0.003), ra[1], rb[1])
            t = box(lo, hi); x = boolean(o, t, "DIFFERENCE", "x"); drop(t)
            if before - skin(x) < 2e-6 and len(components(x.data)) <= len(components(o.data)): break
            drop(x); x = None
        if x is None: print("POCKET REJECTED", name, i); continue
        drop(o); o = x; done += 1
        fill = []                                                    # the machinery inside, always below the face
        if axis == "z":
            ym = (rb[0] + rb[1]) / 2; z = pos - depth + 0.016; r = min(0.02, (rb[1] - rb[0]) * 0.28)
            fill.append(rod(V((ra[0] - 0.004, ym, z)), V((ra[1] + 0.004, ym, z)), r))
            for f in (0.22, 0.5, 0.78):
                xm = ra[0] + (ra[1] - ra[0]) * f; fill.append(rod(V((xm - 0.007, ym, z)), V((xm + 0.007, ym, z)), r + 0.006))
            for f in (0.36, 0.64):
                xm = ra[0] + (ra[1] - ra[0]) * f; fill.append(rod(V((xm, rb[0] - 0.004, pos - 0.014)), V((xm, rb[1] + 0.004, pos - 0.014)), 0.0055, 2))
        else:
            xm = pos - s * (depth - 0.008); zm = (rb[0] + rb[1]) / 2; y0, y1 = ra
            fill.append(rod(V((xm, y0 - 0.004, zm)), V((xm, y0 + (y1 - y0) * 0.56, zm)), 0.011))
            fill.append(rod(V((xm, y0 + (y1 - y0) * 0.5, zm)), V((xm, y1 + 0.004, zm)), 0.0065, 2))
        for p in fill:
            x = boolean(o, p, "UNION", "u"); drop(p); drop(o); o = x
    old = bpy.data.objects[name]; drop(old); o.name = name
    nb = bmesh.new(); nb.from_mesh(o.data); nb.normal_update()                  # round parts shade smooth, flat faces stay flat
    for f in nb.faces:
        if f.material_index: f.smooth = len(f.verts) <= 4 and max(abs(c) for c in f.normal) < 0.999
    for e in nb.edges:
        if len(e.link_faces) == 2 and any(f.material_index for f in e.link_faces) and e.calc_face_angle(0) > math.radians(35): e.smooth = False
    nb.to_mesh(o.data); nb.free()
    print(name, "pockets", done, "of", len(pockets), "pieces", len(components(o.data)), "open", open_edges(o), "skin change %.2g" % (skin(o) - before))
bpy.ops.object.select_all(action="DESELECT")
for n in PLAN: bpy.data.objects[n].select_set(True)
legs = os.path.abspath("source/ironjaw/legs"); os.makedirs(legs, exist_ok=True)
bpy.ops.export_scene.gltf(filepath=os.path.join(legs, "Body.glb"), export_image_format="NONE", use_selection=True)
json.dump([], open(os.path.join(legs, "Body.json"), "w"))
# ---- pictures
SC.render.engine = "BLENDER_WORKBENCH"; sh = SC.display.shading; sh.light = "STUDIO"; sh.show_cavity = True; sh.color_type = "TEXTURE"
def shot(path, names, view):
    for x in SC.collection.objects:
        if x.type == "MESH": x.hide_render = x.name not in names
    bpy.context.view_layer.update()
    pts = [bpy.data.objects[n].matrix_world @ Vector(c) for n in names for c in bpy.data.objects[n].bound_box]
    lo = Vector(min(p[d] for p in pts) for d in range(3)); hi = Vector(max(p[d] for p in pts) for d in range(3))
    cam = bpy.data.cameras.new("c"); cam.type = "ORTHO"; cam.ortho_scale = (hi - lo).length * 0.9
    co = bpy.data.objects.new("c", cam); SC.collection.objects.link(co); SC.camera = co; v = Vector(view).normalized()
    co.location = (lo + hi) / 2 + v * 8; co.rotation_euler = v.to_track_quat("Z", "Y").to_euler()
    SC.render.resolution_x = 900; SC.render.resolution_y = 800; SC.render.filepath = os.path.abspath(path); bpy.ops.render.render(write_still=True); bpy.data.objects.remove(co)
ALL = ["Chassis_Front", "Chassis_Rear", "Armour_Front", "Armour_Rear", "Flank_L", "Flank_R", "Cockpit"]
shot(os.path.join(out, "1.png"), ALL, (0.8, -0.8, 0.6))
bpy.data.objects["Chassis_Rear"].location = Vector((0, 0.09, 0))
shot(os.path.join(out, "2.png"), ["Chassis_Front", "Chassis_Rear"], (0.8, -0.8, 0.7))
shot(os.path.join(out, "3.png"), ["Chassis_Front", "Chassis_Rear"], (-0.8, 0.5, 0.8))
shot(os.path.join(out, "4.png"), ["Chassis_Front", "Chassis_Rear"], (0.05, -0.05, 1))
