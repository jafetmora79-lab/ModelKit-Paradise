# Procedural lower-leg kit prototype (no Meshy). Run:
#   blender -b -P tools/mecha_proto/leg.py -- <outdir> [norender]
# Builds every part as its own mesh, adds pegs/sockets, validates connectors and the
# assembly sequence, renders one assembled and one exploded preview, writes report.txt.
import bpy, bmesh, math, time, sys, os
from mathutils import Vector, Matrix
from mathutils.bvhtree import BVHTree

T0 = time.time()
argv = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []
OUT = os.path.abspath(argv[0] if argv else "work/mecha_proto")
RENDER = "norender" not in argv
os.makedirs(OUT, exist_ok=True)
bpy.ops.wm.read_factory_settings(use_empty=True)
scene = bpy.context.scene
col = scene.collection
PEG_R, CLEAR = 0.15, 0.02          # shared connector design: peg radius, radial clearance

# ------------------------------------------------------------------ geometry helpers
def link(name, bm):
    me = bpy.data.meshes.new(name); bm.to_mesh(me); bm.free()
    ob = bpy.data.objects.new(name, me); col.objects.link(ob)
    return ob

def hull(pts):
    bm = bmesh.new()
    for p in pts:
        bm.verts.new(p)
    r = bmesh.ops.convex_hull(bm, input=list(bm.verts))
    junk = {g for g in list(r["geom_interior"]) + list(r["geom_unused"]) if isinstance(g, bmesh.types.BMVert)}
    if junk:
        bmesh.ops.delete(bm, geom=list(junk), context="VERTS")
    bmesh.ops.dissolve_limit(bm, angle_limit=0.002, verts=list(bm.verts), edges=list(bm.edges))
    bmesh.ops.recalc_face_normals(bm, faces=list(bm.faces))
    return link("h", bm)

def S(pts):                         # mirror a point list across X
    return list(pts) + [(-x, y, z) for x, y, z in pts]

def box(x, y, z):
    return hull([(a, b, c) for a in x for b in y for c in z])

def cyl(p0, p1, r, r2=None, n=32):
    p0, p1 = Vector(p0), Vector(p1)
    d = p1 - p0
    bm = bmesh.new()
    bmesh.ops.create_cone(bm, cap_ends=True, cap_tris=False, segments=n, radius1=r,
                          radius2=r if r2 is None else r2, depth=d.length)
    rot = Vector((0, 0, 1)).rotation_difference(d.normalized()).to_matrix().to_4x4()
    bmesh.ops.transform(bm, matrix=Matrix.Translation((p0 + p1) / 2) @ rot, verts=bm.verts)
    return link("c", bm)

def boo(a, b, op):
    m = a.modifiers.new("b", "BOOLEAN"); m.operation = op; m.object = b; m.solver = "EXACT"
    dg = bpy.context.evaluated_depsgraph_get(); dg.update()
    me = bpy.data.meshes.new_from_object(a.evaluated_get(dg))
    a.modifiers.remove(m)
    old = a.data; a.data = me; bpy.data.meshes.remove(old)
    bpy.data.objects.remove(b, do_unlink=True)
    return a

def U(a, *bs):
    for b in bs:
        boo(a, b, "UNION")
    return a

def cut(a, *bs):
    for b in bs:
        boo(a, b, "DIFFERENCE")
    return a

def pline(ob, co, no, w=0.035, depth=0.04):
    """Recessed panel line where the plane (co, no) crosses the part, constant depth."""
    no = Vector(no).normalized()
    bm = bmesh.new(); bmesh.ops.create_cube(bm, size=1)
    rot = Vector((0, 0, 1)).rotation_difference(no).to_matrix().to_4x4()
    bmesh.ops.transform(bm, matrix=Matrix.Translation(co) @ rot @ Matrix.Diagonal((40, 40, w, 1)), verts=bm.verts)
    slab = link("slab", bm)
    core = bpy.data.objects.new("core", ob.data.copy()); col.objects.link(core)
    for v in core.data.vertices:
        v.co = v.co - v.normal * depth
    boo(slab, core, "DIFFERENCE")
    return boo(ob, slab, "DIFFERENCE")

# ------------------------------------------------------------------ materials
def mat(name, rgb, rough=0.42, metal=0.0):
    m = bpy.data.materials.new(name); m.use_nodes = True
    b = m.node_tree.nodes["Principled BSDF"]
    b.inputs["Base Color"].default_value = (*rgb, 1)
    b.inputs["Roughness"].default_value = rough
    b.inputs["Metallic"].default_value = metal
    return m
MATS = {"red": mat("red", (0.50, 0.035, 0.045)), "ivory": mat("ivory", (0.80, 0.70, 0.52)),
        "charcoal": mat("charcoal", (0.055, 0.055, 0.065), 0.5),
        "metal": mat("metal", (0.16, 0.16, 0.17), 0.35, 0.85),
        "amber": mat("amber", (0.85, 0.36, 0.03))}

PARTS = {}     # name -> object
INFO = {}      # name -> dict(mat, insert (seating direction), explode)
CONN = []      # connectors

def part(name, ob, material, insert, explode):
    ob.name = name; ob.data.name = name
    PARTS[name] = ob
    INFO[name] = dict(mat=material, insert=Vector(insert), explode=Vector(explode))
    return ob

def conn(child, parent, P, d, gap=0.02, L=0.25, r=PEG_R, make=True):
    CONN.append(dict(child=child, parent=parent, P=Vector(P), d=Vector(d).normalized(), gap=gap, L=L, r=r, make=make))

# ------------------------------------------------------------------ PARTS (x lateral, -y front, z up, ground z=0)
KZ, AZ = 9.2, 2.0                   # knee and ankle axis heights

# 1 inner shin frame
f = box((-.45, .45), (-.5, .5), (2.5, 8.45))
U(f, box((-.45, .45), (-.45, .45), (8.4, KZ)), cyl((-.45, 0, KZ), (.45, 0, KZ), .62, n=48),
  box((-.3, .3), (-.72, -.3), (8.85, 9.55)),
  cut(U(box((-.2, .2), (-.38, .38), (AZ, 2.52)), cyl((-.2, 0, AZ), (.2, 0, AZ), .4, n=40)),
      cyl((-.6, 0, AZ), (.6, 0, AZ), PEG_R + CLEAR, n=24)),
  cyl((.5, 0, 2.6), (.5, 0, 4.1), .1, n=16), cyl((-.5, 0, 2.6), (-.5, 0, 4.1), .1, n=16),
  cyl((.5, 0, 2.9), (.5, 0, 3.15), .14, n=16), cyl((-.5, 0, 2.9), (-.5, 0, 3.15), .14, n=16),
  box((-.5, .5), (-.56, .56), (2.56, 2.7)))
cut(f, cyl((-.7, 0, KZ), (.7, 0, KZ), PEG_R + .03 + CLEAR, n=24))
for z in (2.68,):
    pline(f, (0, 0, z), (0, 0, 1))
part("frame_shin", f, "charcoal", (0, 0, 0), (0, 0, 0))

# 2,3 knee rotation caps
for s, tag in ((1, "L"), (-1, "R")):
    c = cyl((s * .47, 0, KZ), (s * .6, 0, KZ), .8, n=48)
    U(c, cyl((s * .59, 0, KZ), (s * .7, 0, KZ), .58, n=48), cyl((s * .69, 0, KZ), (s * .77, 0, KZ), .3, n=32),
      cyl((s * .12, 0, KZ), (s * .48, 0, KZ), PEG_R + .03, n=24))
    for k in range(6):
        a = k * math.pi / 3 + .5
        y, z = .69 * math.cos(a), KZ + .69 * math.sin(a)
        cut(c, cyl((s * .55, y, z), (s * .66, y, z), .06, n=12))
    cut(c, box(sorted((s * .73, s * .8)), (-.05, .05), (KZ - .22, KZ + .22)),
        cyl((s * .64, 0, KZ), (s * .75, 0, KZ), .47, n=40) if False else box((9, 9.1), (0, .1), (0, .1)))
    part("knee_cap_" + tag, c, "metal", (-s, 0, 0), (s * 1.7, 0, 0))
    conn("knee_cap_" + tag, "frame_shin", (s * .45, 0, KZ), (-s, 0, 0), gap=.02, L=.3, r=PEG_R + .03, make=False)

# 4 knee armor
k = hull(S([(.42, -.74, 8.72), (.44, -.74, 9.95), (.25, -.9, 10.2), (.34, -1.4, 9.55), (.22, -1.5, 9.1), (.3, -1.2, 8.66)]))
pline(k, (0, 0, 9.62), (0, -.25, 1))
cut(k, box((-.14, .14), (-1.7, -1.32), (9.2, 9.27)), box((-.14, .14), (-1.7, -1.32), (9.33, 9.4)))
part("knee_armor", k, "red", (0, 1, 0), (0, -2.4, .7))
conn("knee_armor", "frame_shin", (0, -.72, 9.0), (0, 1, 0), r=.12)
conn("knee_armor", "frame_shin", (0, -.72, 9.4), (0, 1, 0), r=.12)

# 5 front shin armor (two stepped blocks joined by a recessed band)
a = hull(S([(.66, -.52, 8.2), (.62, -.52, 6.25), (.5, -1.0, 8.3), (.2, -1.3, 8.55), (.42, -1.15, 6.9), (.4, -1.05, 6.25), (.7, -.75, 7.6)]))
U(a, box((-.55, .55), (-.9, -.52), (4.9, 6.3)),
  hull(S([(.6, -.52, 4.95), (.5, -.52, 2.95), (.42, -1.1, 4.95), (.45, -1.2, 3.6), (.35, -1.0, 2.9), (.66, -.8, 4.2)])))
pline(a, (0, 0, 7.25), (0, -.2, 1))
pline(a, (0, 0, 3.95), (0, .25, 1))
for z in (7.62, 7.78, 7.94):
    cut(a, box((-.2, .2), (-1.6, -1.07), (z, z + .08)))
part("shin_front", a, "red", (0, 1, 0), (0, -2.6, 0))
conn("shin_front", "frame_shin", (0, -.5, 3.5), (0, 1, 0))
conn("shin_front", "frame_shin", (0, -.5, 7.8), (0, 1, 0))

# 6 shin inlay
i = hull(S([(.5, -.92, 5.0), (.5, -.92, 6.2), (.38, -1.22, 5.1), (.38, -1.26, 6.1), (.6, -1.0, 5.6)]))
pline(i, (0, 0, 5.62), (0, 0, 1))
part("shin_inlay", i, "ivory", (0, 1, 0), (0, -4.4, 0))
conn("shin_inlay", "shin_front", (0, -.9, 5.3), (0, 1, 0))
conn("shin_inlay", "shin_front", (0, -.9, 5.9), (0, 1, 0))

# 7,8 side armor (stepped hexagonal plates overlapping front and rear armor)
OUTL = [(-.85, 7.9), (.5, 8.25), (.9, 6.9), (.75, 4.6), (.1, 3.7), (-.7, 4.3), (-.95, 6.2)]
CY = sum(p[0] for p in OUTL) / len(OUTL); CZ = sum(p[1] for p in OUTL) / len(OUTL)
def ring(x, k):
    return [(x, CY + (y - CY) * k, CZ + (z - CZ) * k) for y, z in OUTL]
for s, tag in ((1, "L"), (-1, "R")):
    p = hull([(s * x, y, z) for x, y, z in ring(.74, 1.0) + ring(.9, 1.0) + ring(.99, .9)])
    U(p, hull([(s * x, y, z) for x in (.48, .76) for y in (-.46, .46) for z in (4.3, 7.9)]),
      hull([(s * x, y, z) for x, y, z in ring(.98, .62) + ring(1.07, .52)]))
    pline(p, (0, 0, 4.75), (0, .3, 1))
    cut(p, cyl((s * 1.02, CY, CZ), (s * 1.2, CY, CZ), .2, n=24))
    part("shin_side_" + tag, p, "ivory", (-s, 0, 0), (s * 2.6, 0, 0))
    conn("shin_side_" + tag, "frame_shin", (s * .45, 0, 4.8), (-s, 0, 0), gap=.03)
    conn("shin_side_" + tag, "frame_shin", (s * .45, 0, 7.0), (-s, 0, 0), gap=.03)

# 9 rear calf armor
c = hull(S([(.6, .52, 8.2), (.55, .52, 4.65), (.45, 1.0, 8.0), (.5, 1.3, 6.6), (.4, 1.15, 5.0), (.3, .9, 4.6), (.68, .85, 6.8)]))
pline(c, (0, 0, 6.0), (0, 0, 1))
for z in (7.1, 7.28, 7.46):
    cut(c, box((-.26, .26), (1.02, 1.6), (z, z + .08)))
part("calf_rear", c, "red", (0, -1, 0), (0, 2.5, 0))
conn("calf_rear", "frame_shin", (0, .5, 5.6), (0, -1, 0))
conn("calf_rear", "frame_shin", (0, .5, 7.5), (0, -1, 0))

# 10 exposed calf mechanism (pistons + nozzle)
t = box((-.5, .5), (.52, .86), (2.75, 4.5))
U(t, cyl((.28, .96, 2.85), (.28, .96, 4.4), .14, n=20), cyl((-.28, .96, 2.85), (-.28, .96, 4.4), .14, n=20),
  cyl((.28, .96, 3.3), (.28, .96, 3.9), .19, n=20), cyl((-.28, .96, 3.3), (-.28, .96, 3.9), .19, n=20),
  cyl((0, .8, 3.0), (0, 1.3, 2.86), .17, .3, n=28), box((-.5, .5), (.8, .95), (4.3, 4.5)))
cut(t, cyl((0, 1.0, 2.944), (0, 1.4, 2.832), .2, .24, n=24))
part("calf_mech", t, "metal", (0, -1, 0), (0, 2.5, -.3))
conn("calf_mech", "frame_shin", (0, .5, 3.25), (0, -1, 0))
conn("calf_mech", "frame_shin", (0, .5, 4.15), (0, -1, 0))

# 11 ankle joint fork, 12 ankle pin
j = box((-.5, .5), (-.5, .5), (1.02, 1.55))
for s in (1, -1):
    U(j, box(sorted((s * .24, s * .5)), (-.4, .4), (1.5, AZ)), cyl((s * .24, 0, AZ), (s * .5, 0, AZ), .42, n=40))
cut(j, cyl((-.7, 0, AZ), (.7, 0, AZ), PEG_R + CLEAR, n=24))
part("ankle_joint", j, "charcoal", (0, 0, 1), (0, 0, -1.3))
pn = U(cyl((-.5, 0, AZ), (.53, 0, AZ), PEG_R, n=24), cyl((.52, 0, AZ), (.64, 0, AZ), .27, n=6))
part("ankle_pin", pn, "metal", (-1, 0, 0), (2.3, 0, -1.3))
conn("ankle_pin", "ankle_joint", (.5, 0, AZ), (-1, 0, 0), L=.26, make=False)
conn("ankle_pin", "frame_shin", (.2, 0, AZ), (-1, 0, 0), L=.4, make=False)

# 13 foot base
b = hull(S([(.92, -1.2, 0), (1, -1.2, .15), (1, -1.2, .7), (.92, 1.3, 0), (1, 1.3, .15), (1, 1.3, .7)]))
U(b, box((-.55, .55), (-.5, .5), (.68, 1.0)), box((-.8, .8), (-2.9, -1.18), (0, .45)))
part("foot_base", b, "charcoal", (0, 0, 1), (0, 0, -2.7))
conn("ankle_joint", "foot_base", (0, 0, 1.0), (0, 0, -1), L=.3, r=.2)

# 14 ankle guard
g = hull(S([(.7, -.57, .78), (.6, -.57, 2.6), (.75, -1.18, .78), (.5, -1.18, 1.5), (.4, -.9, 2.7), (.78, -.9, 1.3)]))
pline(g, (0, 0, 1.95), (0, -.3, 1))
part("ankle_guard", g, "red", (0, 1, 0), (0, -2.3, -1.4))
conn("ankle_guard", "ankle_joint", (.25, -.5, 1.28), (0, 1, 0), gap=.07)
conn("ankle_guard", "ankle_joint", (-.25, -.5, 1.28), (0, 1, 0), gap=.07)

# 15 toe cap
tc = hull(S([(1.05, -1.22, .47), (.95, -1.22, 1.15), (.8, -3.1, .47), (.55, -3.0, .8), (1.1, -2.0, .47), (.85, -2.2, 1.05)]))
U(tc, box((-.75, .75), (-3.12, -2.94), (.02, .5)))
pline(tc, (0, -2.45, 0), (0, 1, .25))
part("toe_cap", tc, "ivory", (0, 0, -1), (0, -1.9, -1.9))
conn("toe_cap", "foot_base", (.4, -2.0, .45), (0, 0, -1))
conn("toe_cap", "foot_base", (-.4, -2.0, .45), (0, 0, -1))

# 16,17 foot side armor
for s, tag in ((1, "L"), (-1, "R")):
    fs = hull([(s * 1.02, y, z) for y, z in [(-1.15, .05), (1.0, .05), (1.0, .95), (-.2, 1.15), (-1.15, .75)]] +
              [(s * 1.28, y, z) for y, z in [(-1.0, .05), (.9, .05), (.85, .7), (-.2, .85), (-1.0, .55)]])
    pline(fs, (0, .25, 0), (0, 1, .2))
    part("foot_side_" + tag, fs, "red", (-s, 0, 0), (s * 1.9, 0, -2.7))
    conn("foot_side_" + tag, "foot_base", (s * 1.0, -.6, .4), (-s, 0, 0))
    conn("foot_side_" + tag, "foot_base", (s * 1.0, .5, .4), (-s, 0, 0))

# 18 heel
h = hull(S([(.8, 1.32, .03), (.75, 1.32, 1.2), (.6, 2.0, .03), (.5, 1.9, .7), (.55, 1.6, 1.3)]))
pline(h, (0, 0, .62), (0, 0, 1))
part("heel", h, "red", (0, -1, 0), (0, 1.9, -2.7))
conn("heel", "foot_base", (.4, 1.3, .4), (0, -1, 0))
conn("heel", "foot_base", (-.4, 1.3, .4), (0, -1, 0))

ORDER = ["frame_shin", "knee_cap_L", "knee_cap_R", "ankle_joint", "ankle_pin", "foot_base", "ankle_guard", "toe_cap",
         "foot_side_L", "foot_side_R", "heel", "calf_mech", "calf_rear", "shin_side_L", "shin_side_R",
         "shin_front", "shin_inlay", "knee_armor"]

# ------------------------------------------------------------------ pegs and sockets
for c in CONN:
    if not c["make"]:
        continue
    P, d = c["P"], c["d"]
    U(PARTS[c["child"]], cyl(P - d * (c["gap"] + .2), P + d * c["L"], c["r"], n=24))
    cut(PARTS[c["parent"]], cyl(P - d * (c["gap"] * .5), P + d * (c["L"] + .05), c["r"] + CLEAR, n=24))

# ------------------------------------------------------------------ finish: bevels, normals, materials
def bake(ob, add):
    add(ob)
    dg = bpy.context.evaluated_depsgraph_get(); dg.update()
    me = bpy.data.meshes.new_from_object(ob.evaluated_get(dg), preserve_all_data_layers=True, depsgraph=dg)
    ob.modifiers.clear()
    old = ob.data; ob.data = me; bpy.data.meshes.remove(old)

def m_bevel(ob):
    m = ob.modifiers.new("bev", "BEVEL"); m.width = 0.035; m.segments = 2
    m.limit_method = "ANGLE"; m.angle_limit = math.radians(30)

def m_wn(ob):
    m = ob.modifiers.new("wn", "WEIGHTED_NORMAL"); m.keep_sharp = True; m.weight = 80

for name, ob in PARTS.items():
    bake(ob, m_bevel)
    for p in ob.data.polygons:
        p.use_smooth = True
    ob.data.set_sharp_from_angle(angle=math.radians(40))
    bake(ob, m_wn)
    ob.data.materials.clear(); ob.data.materials.append(MATS[INFO[name]["mat"]])
    ob.data.name = name

# ------------------------------------------------------------------ validation
def tree(ob, off=Vector()):
    me = ob.data
    me.calc_loop_triangles()
    return BVHTree.FromPolygons([v.co + off for v in me.vertices], [tuple(t.vertices) for t in me.loop_triangles])

def islands(ob):
    bm = bmesh.new(); bm.from_mesh(ob.data)
    seen, n = set(), 0
    for v in bm.verts:
        if v in seen:
            continue
        n += 1; st = [v]; seen.add(v)
        while st:
            for e in st.pop().link_edges:
                o = e.other_vert(st[-1] if False else e.verts[0]) if False else None
                for w in e.verts:
                    if w not in seen:
                        seen.add(w); st.append(w)
    bm.free()
    return n

TREES = {n: tree(o) for n, o in PARTS.items()}
rep, ok_all = [], True
rep.append("PART INVENTORY (name, material, triangles, islands)")
tot = 0
for n in ORDER:
    me = PARTS[n].data; me.calc_loop_triangles()
    k = islands(PARTS[n]); tot += len(me.loop_triangles)
    rep.append(f"  {n:14s} {INFO[n]['mat']:9s} {len(me.loop_triangles):6d} tris  islands={k}{'' if k == 1 else '  FAIL'}")
    ok_all &= k == 1
rep.append(f"  total {len(ORDER)} parts, {tot} triangles")

rep.append("CONNECTORS (child -> parent, measured at mid depth: peg radius, socket radius, clearance)")
for c in CONN:
    M = c["P"] + c["d"] * .08
    dc = TREES[c["child"]].find_nearest(M)[3]
    dp = TREES[c["parent"]].find_nearest(M)[3]
    good = abs(dc - c["r"]) < .02 and .005 < dp - dc < .05
    ok_all &= good
    rep.append(f"  {c['child']:14s} -> {c['parent']:11s} peg {dc:.3f} socket {dp:.3f} clearance {dp - dc:.3f} {'OK' if good else 'FAIL'}")

rep.append("INTERSECTIONS (assembled, every pair)")
names = list(PARTS)
bad = []
for i in range(len(names)):
    for j in range(i + 1, len(names)):
        n = len(TREES[names[i]].overlap(TREES[names[j]]))
        if n:
            ov = TREES[names[i]].overlap(TREES[names[j]])[:400]
            me = PARTS[names[i]].data
            cs = [sum((me.vertices[v].co for v in me.loop_triangles[a].vertices), Vector()) / 3 for a, _ in ov]
            print("DBG", names[i], names[j], [round(min(c[k] for c in cs), 2) for k in range(3)], [round(max(c[k] for c in cs), 2) for k in range(3)])
            bad.append(f"  {names[i]} x {names[j]}: {n} overlapping triangle pairs FAIL")
rep += bad or ["  none"]
ok_all &= not bad

rep.append("ASSEMBLY SEQUENCE (seating direction; approach path swept 1.0 unit against parts already placed)")
placed = []
for step, n in enumerate(ORDER):
    d = INFO[n]["insert"]
    hits = []
    if d.length:
        for k in range(1, 11):
            tr = tree(PARTS[n], -d * (k * .1))
            for p in placed:
                if tr.overlap(TREES[p]):
                    hits.append(p)
    hits = sorted(set(hits))
    ok_all &= not hits
    axis = "base" if not d.length else "move %+d,%+d,%+d" % tuple(int(v) for v in d)
    rep.append(f"  {step + 1:2d}. {n:14s} {axis:12s} {'path clear' if not hits else 'BLOCKED by ' + ','.join(hits)}")
    placed.append(n)
rep.append("RESULT: " + ("ALL CHECKS PASS" if ok_all else "CHECKS FAILED"))

# ------------------------------------------------------------------ export + renders
try:
    bpy.ops.export_scene.gltf(filepath=os.path.join(OUT, "leg_parts.glb"), export_format="GLB")
except Exception as e:
    rep.append("glb export failed: %s" % e)
t_build = time.time() - T0

if RENDER and ok_all:
    try:
        scene.render.engine = "BLENDER_EEVEE"
    except Exception:
        scene.render.engine = "BLENDER_EEVEE_NEXT"
    scene.view_settings.view_transform = "Standard"
    w = bpy.data.worlds.new("w"); scene.world = w; w.use_nodes = True
    w.node_tree.nodes["Background"].inputs[0].default_value = (1, 1, 1, 1)
    w.node_tree.nodes["Background"].inputs[1].default_value = 0.3
    def light(kind, loc, energy, size=6):
        l = bpy.data.lights.new(kind, kind); l.energy = energy
        if kind == "AREA":
            l.size = size
        o = bpy.data.objects.new(kind, l); col.objects.link(o); o.location = loc
        o.rotation_euler = (Vector((0, 0, 4.5)) - Vector(loc)).to_track_quat("-Z", "Y").to_euler()
        return o
    light("SUN", (-6, -9, 14), 1.6)
    light("AREA", (9, -8, 6), 120)
    light("AREA", (-3, 9, 9), 80)
    bm = bmesh.new(); bmesh.ops.create_grid(bm, x_segments=1, y_segments=1, size=60)
    floor = link("floor", bm)
    fm = mat("floor", (1, 1, 1), 0.9); floor.data.materials.append(fm)
    cam = bpy.data.cameras.new("cam"); cam.type = "ORTHO"
    co = bpy.data.objects.new("cam", cam); col.objects.link(co); scene.camera = co
    def shot(fn, target, scale, res):
        t = Vector(target)
        co.location = t + Vector((-11, -15, 5.5)) * 2
        co.rotation_euler = (t - co.location).to_track_quat("-Z", "Y").to_euler()
        cam.ortho_scale = scale; cam.clip_end = 200
        scene.render.resolution_x, scene.render.resolution_y = res
        scene.render.filepath = os.path.join(OUT, fn)
        bpy.ops.render.render(write_still=True)
    shot("leg_assembled.png", (0, -.3, 5.1), 12.4, (760, 1000))
    for n, ob in PARTS.items():
        ob.location = INFO[n]["explode"] + Vector((0, 0, 2.7))
    floor.location.z = -.4
    shot("leg_exploded.png", (.3, -.6, 5.6), 18.5, (1000, 1000))

rep.append(f"build+checks {t_build:.1f}s, total {time.time() - T0:.1f}s")
open(os.path.join(OUT, "report.txt"), "w").write("\n".join(rep) + "\n")
print("\n".join(rep))
