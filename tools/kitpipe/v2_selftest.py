"""Synthetic tests for the V2 connector library (no kit needed). Run: blender -b -P tools/kitpipe/v2_selftest.py -- <repo>
Covers: conflicting insertion directions, axle + separate retaining cap in logical order, and rejection of incompatible fits (keyed peg flipped,
oversize peg, dual-peg spacing mismatch, cap before axle). All thresholds are the library's own; nothing is relaxed to make a case pass."""
import bpy, bmesh, sys, os, math
import numpy as np
from mathutils import Vector, Matrix
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import connector_lib as cl
bpy.ops.wm.read_factory_settings(use_empty=True); cl.PLASTIC = (0.5, 0.5); results = []
def check(name, cond, info=""): results.append((name, bool(cond))); print(("PASS " if cond else "FAIL ") + name, info)
def block(name, c, size):
    bm = bmesh.new(); bmesh.ops.create_cube(bm, size=1.0); bmesh.ops.subdivide_edges(bm, edges=bm.edges[:], cuts=3, use_grid_fill=True)
    for v in bm.verts: v.co = Vector((v.co.x * size[0] + c[0], v.co.y * size[1] + c[1], v.co.z * size[2] + c[2]))
    me = bpy.data.meshes.new(name); bm.to_mesh(me); bm.free(); o = bpy.data.objects.new(name, me); bpy.context.scene.collection.objects.link(o); return o
# ---- 1. conflicting insertion directions
ok1, w1 = cl.compatible_axes([(1, 0, 0), (0.95, 0.2, 0)]); ok2, w2 = cl.compatible_axes([(1, 0, 0), (0, 1, 0)]); ok3, w3 = cl.compatible_axes([(1, 0, 0), (-1, 0.05, 0)])
check("axes within 35 deg are compatible", ok1, f"worst {w1:.1f}"); check("axes at 90 deg conflict", not ok2, f"worst {w2:.1f}"); check("opposed axes conflict", not ok3, f"worst {w3:.1f}")
def fresh(): 
    for o in list(bpy.data.objects): bpy.data.objects.remove(o)
    return block("child", (0, 0, 0), (1.0, 1.4, 1.4)), block("parent", (0.95, 0, 0), (1.0, 1.4, 1.4))
def run(kind, d=0.27, depth=0.4, thr=False, cap=False):
    child, parent = fresh(); bc, bp = cl.bvh_of(child), cl.bvh_of(parent)
    patch = dict(source="synthetic", cc=np.array([0.5, 0, 0]), cp=np.array([0.5, 0, 0]), axis=np.array([1.0, 0, 0]), gap=0.0, patch_n=99, patch_size=1.0, major=np.array([0, 1.0, 0]), angle_to_marker=0.0)
    spec = cl.ConnSpec(kind=kind, diameter=d, depth=depth, cap=cap); through = None
    if thr: through = cl.far_exit(bp, np.array([0.5 + 0.1 * d, 0, 0]), np.array([1.0, 0, 0]), 3.0) + 0.1 * d
    b = cl.build_connection(child, parent, patch, spec, bc, bp, through=through, with_cap=cap)
    assert "error" not in b, b
    for c in b["cutters"]: ok, _ = cl.guarded_hole(parent, c, patch["cp"], 3 * d); bpy.data.objects.remove(c)
    child = cl.attach(child, b["male"]); parent = cl.attach(parent, b["female"]); s = b["spec"]
    return child, parent, patch, s, b, bc, bp
# ---- 2. keyed D peg: passes, then the same peg turned 180 deg is rejected
child, parent, patch, spec, b, bc, bp = run("dpeg")
val = cl.validate(parent, patch, spec, b, bc, bp); check("keyed peg: validation", val["pass"], str(val["fails"]))
pf = cl.bvh_of(parent); ax = np.array([1.0, 0, 0]); pv = b["probes"][0]; base = np.array([v.co[:] for v in pv.data.vertices]); o = np.array(b["pegs"][0]["position"]); tris = [tuple(t.vertices) for t in (pv.data.calc_loop_triangles() or pv.data.loop_triangles)]
rot = lambda a: (lambda R: (base - o) @ R.T + o)(np.array(Matrix.Rotation(a, 3, Vector(ax)))); sizeup = lambda k: (lambda rel: o + rel * np.array([1, k, k]))(base - o)
check("keyed peg turned 180 deg is rejected", bool(cl.bvh_from(rot(math.pi), tris).overlap(pf))); check("keyed peg turned 0 deg fits", not cl.bvh_from(rot(0), tris).overlap(pf))
check("oversize peg (x1.5) is rejected", bool(cl.bvh_from(sizeup(1.5), tris).overlap(pf)))
# ---- 3. dual peg: right spacing fits, 0.3 d off is rejected
child, parent, patch, spec, b, bc, bp = run("dual", d=0.2, depth=0.35); val = cl.validate(parent, patch, spec, b, bc, bp); check("dual peg: validation", val["pass"], str(val["fails"]))
pf = cl.bvh_of(parent); both = []
for pr in b["probes"]: pr.data.calc_loop_triangles()
v0 = np.array([v.co[:] for v in b["probes"][0].data.vertices]); t0 = [tuple(t.vertices) for t in b["probes"][0].data.loop_triangles]
shift = np.asarray(b["side"]) * 0.3 * spec.diameter
check("dual peg shifted 0.3 d sideways is rejected", bool(cl.bvh_from(v0 + shift, t0).overlap(pf))); check("dual peg at its place fits", not cl.bvh_from(v0, t0).overlap(pf))
# ---- 4. axle + separate cap: both fit, cap is its own part, order matters
child, parent, patch, spec, b, bc, bp = run("axle", d=0.27, thr=True, cap=True); val = cl.validate(parent, patch, spec, b, bc, bp, cap=True); check("axle through parent: validation", val["pass"], str(val["fails"]) + " " + str({k: val[k] for k in ("clearance_min", "path_collisions")}))
T = np.array(b["pegs"][0]["tip"]); capo = cl.build_cap(T, ax, spec.diameter, "Cap_01"); stub = cl.bvh_of(child)
side, up = cl.frame_of(ax, (0, 0, 1)); pin = cl.prism(T, ax, side, up, cl.circle(), [(-0.5 * spec.diameter, 0.3), (-0.4 * spec.diameter, 0.4), (0.01 * spec.diameter, 0.4)], spec.diameter / 2, "pin")
bad = cl.sweep_overlap(pin, stub, -ax, 1.2); check("cap pin slides onto the axle stub without collision", not bad, str(bad))
check("cap is an independent mesh with its own faces", len(capo.data.polygons) > 20 and capo.name == "Cap_01")
check("cap head clear of the parent", not cl.bvh_from(np.array([v.co[:] for v in capo.data.vertices]), [tuple(t.vertices) for t in (capo.data.calc_loop_triangles() or capo.data.loop_triangles)]).overlap(cl.bvh_of(parent)))
recs = [dict(id="C2", depends_on=[]), dict(id="C2c", depends_on=["C2"]), dict(id="C1", depends_on=["C2", "C2c"])]
check("order axle -> cap -> limb is valid", cl.order_valid(recs, ["C2", "C2c", "C1"])); check("cap before its axle is rejected", not cl.order_valid(recs, ["C2c", "C2", "C1"])); check("limb before its cap is rejected", not cl.order_valid(recs, ["C2", "C1", "C2c"]))
if len(sys.argv) > 2 and sys.argv[-1] != "--":      # optional: render the synthetic axle + cap step for the manual sample page
    import json
    from bpy_extras.object_utils import world_to_camera_view
    outd = sys.argv[-1]; os.makedirs(outd, exist_ok=True); sc = bpy.context.scene; sc.render.engine = "BLENDER_WORKBENCH"; sh = sc.display.shading; sh.light = "STUDIO"; sh.color_type = "SINGLE"; sh.single_color = (0.62, 0.62, 0.64); sh.show_object_outline = True
    sc.world = bpy.data.worlds.new("w"); sc.world.color = (0.93, 0.94, 0.96); camd = bpy.data.cameras.new("c"); camd.type = "ORTHO"; cam = bpy.data.objects.new("c", camd); sc.collection.objects.link(cam); sc.camera = cam
    size = (760, 560); sc.render.resolution_x, sc.render.resolution_y = size; cam.data.ortho_scale = 4.6; ctr = Vector((1.6, 0, 0)); view = Vector((0.25, -1.0, 0.5)); cam.location = ctr + view.normalized() * 20; cam.rotation_euler = (ctr - cam.location).to_track_quat("-Z", "Y").to_euler()
    capo.location = Vector(ax) * 1.3; sc.render.filepath = outd + "/synthetic_cap_step.png"; bpy.ops.render.render(write_still=True)
    pr = lambda w: (lambda p: [round(p.x * size[0], 1), round((1 - p.y) * size[1], 1)])(world_to_camera_view(sc, cam, Vector(w)))
    json.dump(dict(size=size, dash=dict(a=pr(Vector(T) + Vector(ax) * 1.3 - Vector(ax) * 0.5 * spec.diameter), b=pr(T)), labels=dict(X03=pr(Vector(T) + Vector(ax) * 1.3), X02=pr(Vector(T) - Vector(ax) * 0.5), X01=pr((1.1, 0.4, 0.4)))), open(outd + "/synthetic_cap_step.json", "w"))
bad_n = sum(1 for _, ok in results if not ok); print("SELFTEST", "PASS" if bad_n == 0 else f"FAIL {bad_n}", len(results), "checks")
