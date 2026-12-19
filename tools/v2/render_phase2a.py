"""Phase 2A deliverable renders.  blender -b -P tools/v2/render_phase2a.py -- <parts.blend> <out_dir>
All renders are Blender EEVEE, neutral product lighting, same camera/light/scale for comparisons. Textured + grey clay."""
import sys, os, math, json
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import bpy, bmesh, v2lib as L, render_lib as R
from mathutils import Vector, Matrix
import part04_band as P4, connectors as C

blend, out = sys.argv[sys.argv.index("--")+1:][:2]
os.makedirs(out, exist_ok=True)
bpy.ops.wm.open_mainfile(filepath=blend)
master = [o for o in bpy.data.objects if o.name not in ("01_Shoulder_plate", "02_Hip_housing", "04_Thigh_armor_band")][0]
master.hide_render = False; master.hide_viewport = False
isl = L.islands(master); px = L.texture_px()
NEW = {k: bpy.data.objects[k] for k in ("01_Shoulder_plate", "02_Hip_housing", "04_Thigh_armor_band")}
leg_faces = [fi for fi in isl[0] if (lambda c: c.x > 0.24 and c.y > 0.07 and c.z < 0.12)(master.data.polygons[fi].center)]
ORIG_FACES = {"01_Shoulder_plate": isl[25], "02_Hip_housing": isl[39] + isl[63], "04_Thigh_armor_band": leg_faces}
ORIG = {}
for k, fl in ORIG_FACES.items():
    ob = L.extract(master, fl, "orig_" + k[:2]); L.set_shading(ob) if False else None; ORIG[k] = ob
# comparison copy of the master with the replaced parts removed (so that the three new parts can stand in)
rem = set(isl[25]) | set(isl[39]) | set(isl[63]) | set(leg_faces)
mc = master.copy(); mc.data = master.data.copy(); bpy.context.scene.collection.objects.link(mc); mc.name = "master_without"
bm = bmesh.new(); bm.from_mesh(mc.data); bm.faces.ensure_lookup_table()
bmesh.ops.delete(bm, geom=[bm.faces[i] for i in rem], context='FACES'); bm.to_mesh(mc.data); bm.free()
mc.hide_render = True
for ob in list(NEW.values()) + list(ORIG.values()) + [master, mc]:
    ob.data.transform(Matrix.Scale(10, 4))      # kit scale (x10)
sc, cam = R.setup((640, 640))
SHOW = lambda objs: [setattr(o, "hide_render", o not in objs) for o in bpy.data.objects if o.type == 'MESH']
def shot(objs, target, dist, az, el, name, clay=False, res=None):
    SHOW(objs); R.set_clay(objs, clay)
    if res: sc.render.resolution_x, sc.render.resolution_y = res
    R.view(sc, cam, target, dist, az, el, os.path.join(out, name + ".jpg"))
    R.set_clay(objs, False)
    sc.render.resolution_x, sc.render.resolution_y = 640, 640
VIEWS = {"exterior": (90, 12), "interior": (-90, 12), "top": (90, 85), "underside": (90, -80), "side_front": (0, 5), "side_rear": (180, 5), "threequarter": (50, 28), "threequarter_rear": (-130, 28)}
BOUNDS = {}
for k, ob in NEW.items():
    mn, mx, c, r = R.bounds([ob]); BOUNDS[k] = (c, r)
SKIP = os.environ.get('SKIP_VIEWS')
for k, ob in ([] if SKIP else NEW.items()):
    c, r = BOUNDS[k]; tag = k[:2]
    for vn, (az, el) in VIEWS.items():
        for clay in (False, True):
            shot([ob], c, r*4.5, az, el, f"p{tag}_{vn}_{'clay' if clay else 'tex'}")
            shot([ORIG[k]], c, r*4.5, az, el, f"o{tag}_{vn}_{'clay' if clay else 'tex'}", clay)
# --- connector close-ups
conn = {"01": [((0.392, 0.19, -0.05), 0.08, 30, -60), ((0.392, 0.19, -0.05), 0.08, 90, -40)],
        "02": [((0.392, 0.19, -0.06), 0.1, 40, 40), ((0.452, 0.146, -0.07), 0.08, 90, 20)],
        "04": [((0.452, 0.146, -0.09), 0.09, 0, -25), ((0.452, 0.146, -0.09), 0.09, 60, -50)]}
for tag, lst in conn.items():
    k = [n for n in NEW if n.startswith(tag)][0]
    for i, (t, d, az, el) in enumerate(lst):
        for clay in (False, True):
            shot([NEW[k]], Vector(t)*10, d*10, az, el, f"conn{tag}_{i}_{'clay' if clay else 'tex'}", clay)
# --- cross sections (boolean with a half-space box); cut faces get a red material
cutmat = bpy.data.materials.new("cut"); cutmat.use_nodes = True
cutmat.node_tree.nodes["Principled BSDF"].inputs["Base Color"].default_value = (0.9, 0.18, 0.12, 1)
def section(ob, axis, pos, name):
    cp = ob.copy(); cp.data = ob.data.copy(); bpy.context.scene.collection.objects.link(cp)
    size = 6.0; ctr = [0, 0, 0]; ctr[axis] = pos*10 + size/2 + 0.0
    bx = L.box("cutbox", tuple(ctr), tuple(size if i != axis else size for i in range(3))); 
    L.boolean(cp, bx, "DIFFERENCE")
    cp.data.materials.append(cutmat); mi = len(cp.data.materials)-1
    for p in cp.data.polygons:
        if abs(p.normal[axis]) > 0.999 and all(abs(cp.data.vertices[v].co[axis] - pos*10) < 1e-4 for v in p.vertices): p.material_index = mi
    return cp
SECT = {"01": (1, 0.182), "02": (1, 0.182), "04": (1, 0.1458)}
for tag, (axis, pos) in SECT.items():
    k = [n for n in NEW if n.startswith(tag)][0]; c, r = BOUNDS[k]
    cp = section(NEW[k], axis, pos, tag)
    for clay in (False, True):
        shot([cp], c, r*4.5, -90, 0, f"sect{tag}_{'clay' if clay else 'tex'}", clay)
    bpy.data.objects.remove(cp, do_unlink=True)
json.dump({"views": list(VIEWS)}, open(os.path.join(out, "views.json"), "w"))

# ======================= assembly renders =======================
if os.environ.get("ASSEMBLY"):
    p0, t0 = P4.tab_geometry(); t3 = Vector((t0.x, 0, t0.y))
    def arrow(name, start, end, r=0.012):
        s, e = Vector(start)*10, Vector(end)*10; d = e - s; n = d.length
        bpy.ops.mesh.primitive_cylinder_add(radius=r*10, depth=n*0.8, location=s + d*0.4)
        sh = bpy.context.object; sh.rotation_euler = d.to_track_quat("Z", "Y").to_euler()
        bpy.ops.mesh.primitive_cone_add(radius1=r*10*2.2, radius2=0, depth=n*0.2, location=s + d*0.9)
        hd = bpy.context.object; hd.rotation_euler = d.to_track_quat("Z", "Y").to_euler()
        m = bpy.data.materials.get("arrow") or bpy.data.materials.new("arrow"); m.use_nodes = True
        m.node_tree.nodes["Principled BSDF"].inputs["Base Color"].default_value = (0.9, 0.1, 0.1, 1)
        for x in (sh, hd): x.data.materials.append(m); x.name = name
        return [sh, hd]
    P1, P2, P4o = NEW["01_Shoulder_plate"], NEW["02_Hip_housing"], NEW["04_Thigh_armor_band"]
    allnew = [P1, P2, P4o]
    c0 = Vector((0.40, 0.15, -0.07))*10
    # all comparison views use this camera
    CAMS = {"outboard": (90, 8), "front34": (50, 22), "rear34": (-125, 22), "top": (90, 80)}
    for nm, (az, el) in CAMS.items():
        for clay in (False, True):
            shot([master], c0, 8.5, az, el, f"asm_master_{nm}_{'clay' if clay else 'tex'}", clay)
            shot([mc] + allnew, c0, 8.5, az, el, f"asm_new_{nm}_{'clay' if clay else 'tex'}", clay)
    # workbench: parts apart on a neutral bench
    for ob, off in ((P1, Vector((-1.2, 0, 0))), (P2, Vector((0, 0, 0))), (P4o, Vector((1.2, 0, 0)))):
        pass
    bench = []
    base = {P1: Vector((0.40, 0.18, -0.02))*10, P2: Vector((0.40, 0.16, -0.12))*10, P4o: Vector((0.44, 0.146, -0.04))*10}
    shift = {P1: Vector((-2.0, -0.2, 0)), P2: Vector((0, 0, 0)), P4o: Vector((2.2, 0, 0))}
    for ob in allnew:
        bb = R.bounds([ob]); ob.location = shift[ob] - Vector(bb[2]) + Vector((0, 0, 0)); ob.location.z = -bb[0].z + 0.0 - 0.0
        ob.location.x = shift[ob].x - bb[2].x; ob.location.y = shift[ob].y - bb[2].y
    g = R.add_ground(-0.0, 12.0); g.hide_render = False
    for clay in (False, True):
        for nm, (az, el) in {"wb_a": (-60, 28), "wb_b": (-110, 40), "wb_c": (-90, 70)}.items():
            shot(allnew + [g], Vector((0, 0, 0.9)), 7.5, az, el, f"{nm}_{'clay' if clay else 'tex'}", clay)
    g.hide_render = True
    for ob in allnew: ob.location = (0, 0, 0)
    # exploded assembly with insertion axes
    D = 0.05
    P1.location = Vector((0, 0, D))*10 * 1.0
    P4o.location = t3 * D * 10 * 1.4
    cx = P2.data.vertices
    A = []
    A += arrow("a1", Vector((0.392, 0.19, -0.0495 + D*0.95)), Vector((0.392, 0.19, -0.0495 + 0.004)))
    s4 = Vector((p0.x, P4.Y_CENTER, p0.y)) + t3*0.07; e4 = Vector((p0.x, P4.Y_CENTER, p0.y)) + t3*0.025
    A += arrow("a4", s4, e4)
    sh = Vector((0.403, 0.09, -0.124)); A += arrow("a2", sh - Vector((0, 0.06, 0)), sh + Vector((0, -0.005, 0)), 0.006)   # hip axle (reserved)
    for clay in (False, True):
        for nm, (az, el) in {"ex_a": (50, 22), "ex_b": (90, 8), "ex_c": (-125, 22)}.items():
            shot(allnew + A, c0 + Vector((0, 0, 0.3)), 9.5, az, el, f"{nm}_{'clay' if clay else 'tex'}", clay)
    # turntables
    P1.location = P4o.location = (0, 0, 0)
    for ob in A: ob.hide_render = True
    for ob in allnew: ob.location = (0, 0, 0)
    sc.render.resolution_x = sc.render.resolution_y = 360
    for k, ob in NEW.items():
        c, r = BOUNDS[k]
        for i in range(24):
            shot([ob], c, r*4.5, i*15, 20, f"turn_{k[:2]}_{i:02d}", False, (360, 360))
