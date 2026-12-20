"""blender -b build/cuts/full/eclipse_cuts.blend -P connector_pilot.py -- <outdir>
Cosmetic connector pilot on three complementary planar cuts (Leg_L_Thigh, Arm_L_Forearm, Leg_L_Shin A/B). Peg (graphite) on piece A's cap, matching recess in piece B's cap,
sized and placed from connectors.json clearance data; skipped when the depth behind the surface cannot hold it concealed. Exterior faces are never touched."""
import sys, os, json, math
HERE = os.path.dirname(os.path.abspath(__file__)); sys.path.insert(0, HERE); sys.path.insert(0, os.path.join(HERE, "..")); sys.path.insert(0, os.path.join(HERE, "..", "phase8"))
import bpy, bmesh, numpy as np
import mlib as M, p8lib as L, cutlib as C
from mathutils import Vector, Matrix
from mathutils.bvhtree import BVHTree
out = sys.argv[sys.argv.index("--") + 1]; os.makedirs(out, exist_ok=True)
d = os.path.dirname(os.path.abspath(bpy.data.filepath)); R = json.load(open(os.path.join(d, "report.json"))); order = R["order"]; conn = json.load(open(os.path.join(d, "connectors.json")))
PAIRS = [("Leg_L_Thigh_A", "Leg_L_Thigh_B"), ("Arm_L_Forearm_A", "Arm_L_Forearm_B"), ("Leg_L_Shin_A", "Leg_L_Shin_B")]
def cyl(co, ax, r, z0, z1, name):
    """cylinder along ax from co+ax*z0 to co+ax*z1."""
    bm = bmesh.new(); bmesh.ops.create_cone(bm, cap_ends=True, segments=40, radius1=r, radius2=r, depth=abs(z1 - z0))
    me = bpy.data.meshes.new(name); bm.to_mesh(me); bm.free(); o = bpy.data.objects.new(name, me); bpy.context.scene.collection.objects.link(o)
    z = ax.normalized(); q = z.to_track_quat('Z', 'Y'); o.matrix_world = Matrix.Translation(co + z * (z0 + z1) / 2) @ q.to_matrix().to_4x4(); return o
def boolean(obj, tool, op):
    m = obj.modifiers.new("b", 'BOOLEAN'); m.operation = op; m.solver = 'EXACT'; m.object = tool
    bpy.context.view_layer.objects.active = obj; bpy.ops.object.modifier_apply(modifier="b")
def analyse(o):
    bm = bmesh.new(); bm.from_mesh(o.data); ok = C.is_closed_manifold(bm) and len(C.components(bm)) == 1 and bm.calc_volume(signed=True) > 0
    ext = sum(f.calc_area() for f in bm.faces if f.material_index == 0); bm.free(); return ok, ext
def depth_behind(piece, co, no, r):
    """free solid depth of `piece` below the cap (along -no) at the centre and 4 rim points of the peg circle (min)."""
    bm = bmesh.new(); bm.from_mesh(piece.data); bmesh.ops.triangulate(bm, faces=bm.faces); t = BVHTree.FromBMesh(bm); bm.free()
    u = no.cross(Vector((1, 0, 0)) if abs(no.x) < 0.9 else Vector((0, 1, 0))).normalized(); v = no.cross(u); ds = []
    for off in (Vector(), u * r, -u * r, v * r, -v * r):
        hit = t.ray_cast(co + off - no * 0.0005, -no)
        ds.append(hit[3] if hit[0] is not None else 0.0)
    return min(ds)
log = []
for a, b in PAIRS:
    rec = [c for c in conn if c["pieces"] == [a, b]][0]; no = Vector(rec["plane_normal"]).normalized(); mp = Vector(rec["mount_point"]); clr = rec["mount_clearance_radius"]
    A, B = bpy.data.objects[a], bpy.data.objects[b]
    r = min(0.45 * clr, 0.016)                                          # proportional to the clearance, capped (pilot)
    dep = min(depth_behind(B, mp, no, r * 1.15), depth_behind(A, mp, -no, r * 1.15))
    Lp = min(0.9 * clr, 0.022, 0.4 * dep)                              # and to the solid depth available
    entry = dict(pair=[a, b], clearance=clr, peg_radius=r, peg_length=Lp, depth_behind_B=dep)
    if dep < Lp + 0.010:
        entry["status"] = f"skipped: only {dep:.4f} of solid behind the surface"; log.append(entry); continue
    # A sits on the +no side (peg grows toward -no into B); socket in B along -no
    peg = cyl(mp, no, r, -Lp, 0.004, "peg"); sock = cyl(mp, no, r * 1.14, -(Lp + 0.003), 0.004, "sock")
    eA0, eB0 = analyse(A)[1], analyse(B)[1]
    boolean(A, peg, 'UNION'); boolean(B, sock, 'DIFFERENCE')
    for o, ax_s in ((A, "peg"), (B, "socket")):
        for p in o.data.polygons:
            c = o.matrix_world @ Vector(p.center); rel = c - mp; z = rel.dot(no); rad = (rel - no * z).length
            if p.material_index == 0 and -Lp - 0.004 < z < 0.0045 and rad < r * 1.2:   # new faces from the cylinders
                p.material_index = 2; p.use_smooth = False
    okA, eA1 = analyse(A); okB, eB1 = analyse(B)
    pts = [o.matrix_world @ v.co for o in (A, B) for v in o.data.vertices if abs((o.matrix_world @ v.co - mp).dot(no) + Lp / 2) < Lp / 2 + 0.005 and ((o.matrix_world @ v.co - mp) - no * (o.matrix_world @ v.co - mp).dot(no)).length < r * 1.25]
    ex = bmesh.new()
    for o in (A, B):
        m2 = bmesh.new(); m2.from_mesh(o.data); [m2.faces.remove(f) for f in [f for f in m2.faces if f.material_index != 0]]; m2.faces.ensure_lookup_table()
        bmesh.ops.triangulate(m2, faces=m2.faces); m2.to_mesh(bpy.data.meshes.new("tmp_" + o.name)); ex_t = m2
        exterior = BVHTree.FromBMesh(m2); dm = min(exterior.find_nearest(p)[3] for p in pts) if pts else 9.9; entry.setdefault("min_clearance_to_exterior", []).append(dm); m2.free()
    entry.update(status="added", A_valid=okA, B_valid=okB, exterior_area_change=[eA1 - eA0, eB1 - eB0])
    bpy.data.objects.remove(peg); bpy.data.objects.remove(sock); log.append(entry)
for e in log: print("PILOT", e)
json.dump(log, open(os.path.join(out, "pilot.json"), "w"), indent=1)
bpy.ops.wm.save_as_mainfile(filepath=os.path.abspath(os.path.join(out, "eclipse_cuts_conn.blend")))
