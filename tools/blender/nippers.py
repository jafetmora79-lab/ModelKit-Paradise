"""Procedural sprue nippers, three variants from ONE construction system (assets/props/nippers_<variant>.glb).
    blender -b -P tools/blender/nippers.py [-- <preview_dir>]
Variants: basic (double blade, red grips), precision (double blade, slim jaws, blue grooved grips),
          pro (single blade + flat anvil, black grips with cyan accents).

Anatomy (dimensions in mm, pivot-relative design space: x across, z along the tool, jaws toward +z, y = pivot axis):
  * overall 120 mm, cutting tip 22 mm in front of the pivot (compact angled jaws, not plier jaws)
  * two forged steel plates in a lap joint: each plate is half thickness inside the shoulder disc (radius 9) and full
    thickness outside it, so the plates stack on the pivot axis and rotate about the SAME axis
  * each plate = jaw + shoulder + tang that crosses the pivot, so each handle is part of the jaw on the opposite side
  * a riveted pivot (domed head on one plate, peened end on the other)
  * a bowed leaf V-spring: each leg is fixed to the inside of one handle and both legs share one hinge pin at the apex;
    the leg re-aims and changes length every frame (the same maths runs in Blender keys and in scripts/nippers.gd)
  * soft grips: flattened superellipse sleeves with a domed end
Node names exported: HalfA, HalfB (pivot at their origin, rotate about +y), LegA, LegB (children of the halves), Apex.
Closed pose (opening 0) is the rest pose: cutting edges meet on x = 0. Opening 1 turns each half by OPEN radians.
Game units: the tool is 3.28 long (1 unit = 36.6 mm), cutting tip at the origin, extending toward -z (Godot)."""
import math
import os
import sys

import bpy
import bmesh
from mathutils import Matrix, Vector

OUT = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "..", "assets", "props")
S = 1.0 / 36.6          # mm -> game units
TIPZ = 22.0             # cutting tip in front of the pivot
R_SH = 9.0              # shoulder disc radius
T = 4.4                 # full plate thickness
H = T / 2.0
OPEN = 0.14             # radians per half at opening 1
APEX = (0.0, -17.0)     # spring hinge (x, z), pivot-relative
ATTACH = -30.0          # z of the spring feet


def G(x, y, z):
    """Pivot-relative Godot-style mm -> Blender location (model units, cutting tip at the origin)."""
    return Vector((x * S, -(z - TIPZ) * S, y * S))


# ------------------------------------------------------------------ materials
def lin(c):
    return c / 12.92 if c <= 0.04045 else ((c + 0.055) / 1.055) ** 2.4


def mat(name, rgb, rough, metal=0.0, emit=0.0):
    m = bpy.data.materials.get(name)
    if m:
        return m
    m = bpy.data.materials.new(name)
    m.use_nodes = True
    b = m.node_tree.nodes["Principled BSDF"]
    c = [lin(v) for v in rgb]
    b.inputs["Base Color"].default_value = (*c, 1)
    b.inputs["Roughness"].default_value = rough
    b.inputs["Metallic"].default_value = metal
    if emit > 0:
        b.inputs["Emission Color"].default_value = (*c, 1)
        b.inputs["Emission Strength"].default_value = emit
    return m


VARIANTS = {
    "basic": dict(blade="double", grip=(0.78, 0.09, 0.08), accent=None, a=6.3, b=4.6, grooves=0, ribs=3, jaw_w=1.0,
                  steel=(0.70, 0.72, 0.75), steel_rough=0.34, head_trim=None, name="red"),
    "precision": dict(blade="double", grip=(0.10, 0.30, 0.78), accent=None, a=5.5, b=4.2, grooves=5, ribs=0, jaw_w=0.84,
                      steel=(0.80, 0.82, 0.85), steel_rough=0.24, head_trim=None, name="blue"),
    "pro": dict(blade="single", grip=(0.055, 0.06, 0.07), accent=(0.10, 0.80, 0.98), a=5.9, b=4.4, grooves=0, ribs=4, jaw_w=0.92,
                steel=(0.62, 0.64, 0.68), steel_rough=0.30, head_trim=(0.10, 0.80, 0.98), name="black"),
}


# ------------------------------------------------------------------ mesh helpers
def new_obj(name, bm, material, smooth=True):
    me = bpy.data.meshes.new(name)
    bm.normal_update()
    bm.to_mesh(me)
    bm.free()
    me.materials.append(material)
    for f in me.polygons:
        f.use_smooth = smooth
    o = bpy.data.objects.new(name, me)
    bpy.context.collection.objects.link(o)
    return o


def bevel(o, width_mm, segments=2, angle=35):
    for p in o.data.polygons:
        p.use_smooth = True
    mod = o.modifiers.new("bevel", "BEVEL")
    mod.width = width_mm * S
    mod.segments = segments
    mod.limit_method = "ANGLE"
    mod.angle_limit = math.radians(angle)
    mod.harden_normals = True
    return o


def prism(name, pts, y0, y1, material):
    """Extrude an (x, z) outline (pivot-relative mm) from y0 to y1."""
    bm = bmesh.new()
    lo = [bm.verts.new(G(x, y0, z)) for x, z in pts]
    hi = [bm.verts.new(G(x, y1, z)) for x, z in pts]
    n = len(pts)
    bm.faces.new(lo)
    bm.faces.new(hi)
    for i in range(n):
        bm.faces.new((lo[i], lo[(i + 1) % n], hi[(i + 1) % n], hi[i]))
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    return new_obj(name, bm, material)


def disc(name, r, y0, y1, material, seg=48, cx=0.0, cz=0.0):
    pts = [(cx + math.cos(i * math.tau / seg) * r, cz + math.sin(i * math.tau / seg) * r) for i in range(seg)]
    return prism(name, pts, y0, y1, material)


def boolean(o, other, op):
    mod = o.modifiers.new("bool", "BOOLEAN")
    mod.operation = op
    mod.object = other
    mod.solver = "EXACT"
    with bpy.context.temp_override(object=o, active_object=o, selected_objects=[o]):
        bpy.ops.object.modifier_apply(modifier=mod.name)


def catmull(pts, per=8):
    out = []
    n = len(pts)
    for i in range(n - 1):
        p0 = pts[max(i - 1, 0)]
        p1, p2 = pts[i], pts[i + 1]
        p3 = pts[min(i + 2, n - 1)]
        for k in range(per):
            t = k / per
            t2, t3 = t * t, t * t * t
            out.append(tuple(0.5 * ((2 * p1[j]) + (-p0[j] + p2[j]) * t + (2 * p0[j] - 5 * p1[j] + 4 * p2[j] - p3[j]) * t2
                                    + (-p0[j] + 3 * p1[j] - 3 * p2[j] + p3[j]) * t3) for j in range(2)))
    out.append(pts[-1])
    return out


def resample(poly, step):
    """Even arclength spacing along a polyline; returns [(x, z, tx, tz, s)]."""
    seg = [0.0]
    for i in range(1, len(poly)):
        seg.append(seg[-1] + math.hypot(poly[i][0] - poly[i - 1][0], poly[i][1] - poly[i - 1][1]))
    total = seg[-1]
    out = []
    n = max(2, int(total / step) + 1)
    j = 0
    for k in range(n + 1):
        s = min(total, k * total / n)
        while j < len(seg) - 2 and seg[j + 1] < s:
            j += 1
        t = (s - seg[j]) / max(seg[j + 1] - seg[j], 1e-9)
        x = poly[j][0] + (poly[j + 1][0] - poly[j][0]) * t
        z = poly[j][1] + (poly[j + 1][1] - poly[j][1]) * t
        tx, tz = poly[j + 1][0] - poly[j][0], poly[j + 1][1] - poly[j][1]
        ln = math.hypot(tx, tz) or 1.0
        out.append((x, z, tx / ln, tz / ln, s))
    return out


# ------------------------------------------------------------------ the plate (jaw + shoulder + tang)
HEEL = 9.5  # clear of the lap joint


def jaw_blank(name, side, v, role, steel):
    """Loft the working end onto the forged root. Sections are in mm from the pivot.
    The edge runs to G(0, 0, TIPZ). The gate seats 3 mm back along this edge.
    """
    w = v["jaw_w"]
    root = [(0.03, 0), (0.03, HEEL), (5.8, HEEL), (6.9, 6.3), (8, 4.12), (6, 0)]
    jaw = prism(name, [(side*x, z) for x, z in root], -H, H, steel)
    bm = bmesh.new()
    bm.from_mesh(jaw.data)
    cap = next(f for f in bm.faces if all(abs(p.co.y - G(0, 0, HEEL).y) < 1e-6 for p in f.verts))
    prev = [min(cap.verts, key=lambda p: (p.co - G(side*x, y, HEEL)).length)
            for x, y in [(0.03, -H), (5.8, -H), (5.8, H), (0.03, H)]]
    bm.faces.remove(cap)
    # Width, spine thickness and grind differ by tier. No vertical land at the edge.
    anvil = role == "anvil"
    if anvil:
        stations = [(11.8, 4.6, 2.2), (16, 3.15, 1.95), (20.8, 1.6, 1.36), (TIPZ, 1.06, 1.08)]
    elif v["blade"] == "single":
        stations = [(11.8, 4.2, 1.48), (16, 2.8, 0.94), (20.8, 1.16, 0.42), (TIPZ, 0.68, 0.26)]
    else:
        stations = [(11.8, 4.9*w, 2.18*w), (16, 3.5*w, 1.68*w*w),
                    (20.8, 1.8*w, 0.91*w*w), (TIPZ, 1.18*w, 0.62*w*w)]
    for z, width, h in stations:
        # Flat sole, relieved outside corner, spine, then the ground face.
        # The anvil instead has a vertical bearing face with a chamfer above it.
        section = [(0, 0), (width, 0), (width, 0.73*h), (0.87*width, h)]
        section.append((0, 0.76*h) if anvil else (0.65*width, h))
        ring = [bm.verts.new(G(side*x, y, z)) for x, y in section]
        if len(prev) == 4:
            bm.faces.new((prev[-1], ring[3], ring[4]))
            prev.append(prev[-1])
        for k in range(5):
            if prev[k-1] != prev[k]:
                bm.faces.new((prev[k-1], prev[k], ring[k], ring[k-1]))
        prev = ring
    bm.faces.new(prev)
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    assert all(e.is_manifold for e in bm.edges)
    bm.to_mesh(jaw.data)
    bm.free()
    return jaw


HANDLE = [(-4.0, -8.1), (-5.4, -18.0), (-7.2, -32.0), (-8.6, -50.0), (-9.0, -70.0), (-8.4, -86.0), (-7.6, -96.0)]


def handle_path(side):
    """Centreline of the handle belonging to the plate whose jaw is on +x*side (handle on the other side)."""
    return catmull([(side * x, z) for x, z in HANDLE], 8)


def tang_outline(side, hw=3.0, z_end=-72.0):
    pts = [(side * 1.6, 0.0)] + [(side * x, z) for x, z in HANDLE]
    dense = catmull(pts, 8)
    path = [p for p in dense if p[1] >= z_end]
    rs = resample(path, 2.5)
    left, right = [], []
    for x, z, tx, tz, s in rs:
        nx, nz = -tz, tx
        left.append((x + nx * hw, z + nz * hw))
        right.append((x - nx * hw, z - nz * hw))
    return left + right[::-1]



def plate(name, side, role, v, steel, upper):
    """One steel half: jaw + tang + half-thickness shoulder disc. upper=True stacks the disc on +y."""
    jaw = jaw_blank(name + "_jaw", side, v, role, steel)
    tang = prism(name + "_tang", tang_outline(side), -H, H, steel)
    boolean(jaw, tang, "UNION")
    bpy.data.objects.remove(tang)
    # carve the stacked half inside the shoulder radius so the two plates can share the pivot
    y0, y1 = (-H - 0.3, 0.0) if upper else (0.0, H + 0.3)
    cut = disc(name + "_cut", R_SH, y0, y1, steel)
    boolean(jaw, cut, "DIFFERENCE")
    bpy.data.objects.remove(cut)
    sh = disc(name + "_sh", R_SH, 0.0 if upper else -H, H if upper else 0.0, steel)
    boolean(jaw, sh, "UNION")
    bpy.data.objects.remove(sh)
    jaw.name = name
    bevel(jaw, 0.22, 2, 36)
    # Keep the shoulder fillet off the machined faces, especially the tip.
    mod = jaw.modifiers[-1]
    mod.limit_method = "WEIGHT"
    bm = bmesh.new()
    bm.from_mesh(jaw.data)
    weight = bm.edges.layers.float.new("bevel_weight_edge")
    bm.normal_update()
    for e in bm.edges:
        if min(p.co.y for p in e.verts) > G(0, 0, HEEL).y + 1e-6 and e.calc_face_angle(0) > math.radians(36):
            e[weight] = 1
    for f in bm.faces:
        if any(p.co.y < G(0, 0, HEEL).y - 1e-6 for p in f.verts):
            f.smooth = False
    bm.to_mesh(jaw.data)
    bm.free()
    return jaw


# ------------------------------------------------------------------ rubber grip
def grip_sleeve(name, side, v, rubber, s_start=26.0):
    path = resample(handle_path(side), 1.2)
    total = path[-1][4]
    rings = []
    a0, b0 = v["a"], v["b"]
    end_r = a0 * 1.05
    n_ring = 28
    p = 2.6
    for x, z, tx, tz, s in path:
        if s < s_start:
            continue
        u = (s - s_start) / (total - s_start)
        # ergonomic swell: slightly fuller around 55% of the grip, narrower near the collar
        swell = 1.0 + 0.10 * math.sin(math.pi * min(1.0, u * 1.1)) - 0.06 * (1 - u) ** 3
        a, b = a0 * swell, b0 * swell
        groove = 1.0
        if v["grooves"]:
            g = (u * v["grooves"] * 1.6) % 1.0
            groove = 1.0 - 0.075 * math.exp(-((g - 0.5) / 0.14) ** 2) if 0.12 < u < 0.92 else 1.0
        f = 1.0
        d_end = total - s
        if d_end < end_r:
            f = math.sqrt(max(0.0, 1 - ((end_r - d_end) / end_r) ** 2))
        d_start = s - s_start
        if d_start < 1.4:
            f = min(f, math.sqrt(max(0.0, 1 - ((1.4 - d_start) / 1.4) ** 2)) * 0.18 + 0.82)
        nx, nz = -tz, tx
        ring = []
        for k in range(n_ring):
            ang = k * math.tau / n_ring
            c, sn = math.cos(ang), math.sin(ang)
            ex = a * f * groove * math.copysign(abs(c) ** (2.0 / p), c)
            ey = b * f * groove * math.copysign(abs(sn) ** (2.0 / p), sn)
            ring.append((x + nx * ex, ey, z + nz * ex))
        rings.append(ring)
    bm = bmesh.new()
    vr = [[bm.verts.new(G(*pt)) for pt in ring] for ring in rings]
    for i in range(len(vr) - 1):
        for k in range(n_ring):
            k2 = (k + 1) % n_ring
            bm.faces.new((vr[i][k], vr[i][k2], vr[i + 1][k2], vr[i + 1][k]))
    # caps
    for end, flip in ((0, True), (len(vr) - 1, False)):
        ring = vr[end]
        cx = sum(q.co.x for q in ring) / n_ring
        cy = sum(q.co.y for q in ring) / n_ring
        cz = sum(q.co.z for q in ring) / n_ring
        ctr = bm.verts.new((cx, cy, cz))
        for k in range(n_ring):
            k2 = (k + 1) % n_ring
            bm.faces.new((ctr, ring[k2], ring[k]) if flip else (ctr, ring[k], ring[k2]))
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    o = new_obj(name, bm, rubber)
    return o, path, total, s_start


def band(name, side, path, s0, s1, grow, material, v):
    """A thin raised band on the grip between arclength s0..s1 (accent ring or rib)."""
    rows = [q for q in path if s0 <= q[4] <= s1]
    if len(rows) < 2:
        return None
    total = path[-1][4]
    a0, b0 = v["a"], v["b"]
    n_ring = 28
    p = 2.6
    bm = bmesh.new()
    vr = []
    for x, z, tx, tz, s in rows:
        u = (s - 26.0) / (total - 26.0)
        swell = 1.0 + 0.10 * math.sin(math.pi * min(1.0, u * 1.1)) - 0.06 * (1 - u) ** 3
        a, b = a0 * swell + grow, b0 * swell + grow
        nx, nz = -tz, tx
        ring = []
        for k in range(n_ring):
            ang = k * math.tau / n_ring
            c, sn = math.cos(ang), math.sin(ang)
            ring.append(bm.verts.new(G(x + nx * a * math.copysign(abs(c) ** (2.0 / p), c),
                                       b * math.copysign(abs(sn) ** (2.0 / p), sn), z + nz * a * math.copysign(abs(c) ** (2.0 / p), c))))
        vr.append(ring)
    for i in range(len(vr) - 1):
        for k in range(n_ring):
            k2 = (k + 1) % n_ring
            bm.faces.new((vr[i][k], vr[i][k2], vr[i + 1][k2], vr[i + 1][k]))
    for ring, flip in ((vr[0], True), (vr[-1], False)):
        pts = [q.co for q in ring]
        ctr = bm.verts.new(sum(pts, Vector()) / n_ring)
        for k in range(n_ring):
            k2 = (k + 1) % n_ring
            bm.faces.new((ctr, ring[k2], ring[k]) if flip else (ctr, ring[k], ring[k2]))
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    return new_obj(name, bm, material)


# ------------------------------------------------------------------ spring
def leg_dir(a_xz):
    dx, dz = APEX[0] - a_xz[0], APEX[1] - a_xz[1]
    return dx, dz, math.hypot(dx, dz)


def leg_mesh(name, L0, material):
    """Bowed leaf leg in its own frame: origin at the foot, +z (Godot) toward the apex hinge. Authored in Blender local coords."""
    bm = bmesh.new()
    n = 14
    w, h = 0.55, 1.15           # half width (x), half thickness (y)
    rows = []
    for i in range(n + 1):
        t = i / n
        z = L0 * t
        bow = 1.5 * math.sin(math.pi * t)
        rows.append([(bow + sx * w, sy * h, z) for sx, sy in ((-1, -1), (1, -1), (1, 1), (-1, 1))])
    vr = [[bm.verts.new(Vector((x * S, -z * S, y * S))) for x, y, z in r] for r in rows]
    for i in range(n):
        for k in range(4):
            k2 = (k + 1) % 4
            bm.faces.new((vr[i][k], vr[i][k2], vr[i + 1][k2], vr[i + 1][k]))
    bm.faces.new(vr[0][::-1])
    bm.faces.new(vr[-1])
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    o = new_obj(name, bm, material)
    bevel(o, 0.18, 1, 60)
    return o


def cyl_local(name, r, y0, y1, material, loc_local=(0, 0), seg=24):
    """Cylinder on the pivot axis direction (y in design space) at an (x, z) design position, built in local coords."""
    bm = bmesh.new()
    bmesh.ops.create_cone(bm, cap_ends=True, segments=seg, radius1=r * S, radius2=r * S, depth=(y1 - y0) * S)
    for v in bm.verts:
        v.co.z += (y0 + y1) * 0.5 * S
        v.co.x += loc_local[0] * S
        v.co.y += -loc_local[1] * S
    o = new_obj(name, bm, material)
    bevel(o, 0.2, 2, 40)
    return o


# ------------------------------------------------------------------ the tool
def build(vname):
    bpy.ops.wm.read_factory_settings(use_empty=True)
    v = VARIANTS[vname]
    steel = mat("steel_" + vname, v["steel"], v["steel_rough"], 1.0)
    steel_dark = mat("spring_steel", (0.45, 0.47, 0.5), 0.28, 1.0)
    rubber = mat("rubber_" + v["name"], v["grip"], 0.72)
    accent = mat("accent_" + vname, v["accent"], 0.4, 0.0, 0.6) if v["accent"] else None
    piv = G(0, 0, 0)

    objs = {"A": [], "B": []}
    for key, side, role, upper in (("A", +1, "blade", True), ("B", -1, "anvil" if v["blade"] == "single" else "blade", False)):
        p = plate("Plate" + key, side, role, v, steel, upper)
        objs[key].append(p)
        sleeve, path, total, s0 = grip_sleeve("Grip" + key, side, v, rubber)
        objs[key].append(sleeve)
        if v["accent"]:
            b = band("Band" + key, side, path, s0 + 5.0, s0 + 8.0, 0.12, accent, v)
            if b:
                objs[key].append(b)
            for k in range(v["ribs"]):
                z0 = s0 + 22.0 + k * 4.2
                r = band("Rib" + key + str(k), side, path, z0, z0 + 1.5, 0.10, rubber, v)
                if r:
                    objs[key].append(r)
        elif v["ribs"]:
            for k in range(v["ribs"]):
                z0 = total - 14.0 - k * 4.4
                r = band("Rib" + key + str(k), side, path, z0, z0 + 1.6, 0.10, rubber, v)
                if r:
                    objs[key].append(r)
    # pivot rivet: domed head on A (upper), peened end on B (lower)
    head_mat = steel
    objs["A"].append(cyl_local("RivetHeadA", 4.3, H, H + 0.7, head_mat))
    dome = bmesh.new()
    bmesh.ops.create_uvsphere(dome, u_segments=24, v_segments=10, radius=3.7 * S)
    for q in dome.verts:
        q.co.z = q.co.z * 0.32 + (H + 0.7) * S
        if q.co.z < (H + 0.7) * S - 0.001:
            q.co.z = (H + 0.7) * S
    od = new_obj("RivetDomeA", dome, steel)
    objs["A"].append(od)
    if v["head_trim"]:
        trim = mat("trim_" + vname, v["head_trim"], 0.4, 0.0, 0.6)
        ring = cyl_local("RivetTrimA", 3.0, H + 0.62, H + 0.85, trim)
        objs["A"].append(ring)
    objs["B"].append(cyl_local("RivetPeenB", 3.6, -H - 0.6, -H, steel))
    objs["B"].append(cyl_local("RivetNubB", 1.7, -H - 1.0, -H - 0.6, steel))

    for key in "AB":
        for o in objs[key]:
            if o.name.startswith("Rivet"):
                o.location = piv
    # empties: halves, legs, apex
    halves = {}
    for key in "AB":
        e = bpy.data.objects.new("Half" + key, None)
        e.empty_display_type = "ARROWS"
        e.location = piv
        bpy.context.collection.objects.link(e)
        halves[key] = e
    bpy.context.view_layer.update()
    for key in "AB":
        for o in objs[key]:
            o.parent = halves[key]
            o.matrix_parent_inverse = halves[key].matrix_world.inverted()

    apex = bpy.data.objects.new("Apex", None)
    apex.location = G(APEX[0], 0, APEX[1])
    bpy.context.collection.objects.link(apex)

    # spring legs: foot on the inner face of each handle, both ends meet at the apex hinge
    legs = {}
    feet = {}
    for key, side in (("A", +1), ("B", -1)):
        path = resample(handle_path(side), 0.5)
        cx = min(path, key=lambda q: abs(q[1] - ATTACH))[0]
        fx = cx + side * 3.0                              # inner face of the 3 mm half-width tang (toward the centre line)
        feet[key] = (fx, ATTACH)
        dx, dz, L0 = leg_dir(feet[key])
        leg = leg_mesh("Leg" + key + "_mesh", L0, steel_dark)
        e = bpy.data.objects.new("Leg" + key, None)
        e.empty_display_type = "PLAIN_AXES"
        bpy.context.collection.objects.link(e)
        e.location = G(fx, 0, ATTACH)
        e.rotation_euler = (0, 0, math.atan2(dx, dz))
        bpy.context.view_layer.update()
        leg.parent = e
        leg.matrix_parent_inverse = Matrix.Identity(4)
        # the foot boss (sunk into the tang) and the hinge hub at the far end
        foot = cyl_local("Leg" + key + "_foot", 1.5, -1.3, 1.3, steel_dark)
        foot.parent = e
        foot.matrix_parent_inverse = Matrix.Identity(4)
        hub = cyl_local("Leg" + key + "_hub", 1.45, -1.4, 1.4, steel_dark)
        hub.location = Vector((0, -L0 * S, 0))
        hub.parent = e
        hub.matrix_parent_inverse = Matrix.Identity(4)
        e.parent = halves[key]
        e.matrix_parent_inverse = halves[key].matrix_world.inverted()
        legs[key] = (e, L0, feet[key])
    bpy.context.view_layer.update()
    return v, halves, legs, apex


def pose(halves, legs, o):
    """Set the opening (0 closed ... 1 open) and re-aim the spring legs. Same maths as scripts/nippers.gd."""
    th = OPEN * o
    for key, sgn in (("A", 1.0), ("B", -1.0)):
        halves[key].rotation_euler = (0, 0, sgn * th)
    bpy.context.view_layer.update()
    for key, sgn in (("A", 1.0), ("B", -1.0)):
        e, L0, foot = legs[key]
        piv = G(0, 0, 0)
        a_w = G(foot[0], 0, foot[1]) - piv
        c, s = math.cos(sgn * th), math.sin(sgn * th)
        a_w = Vector((a_w.x * c - a_w.y * s, a_w.x * s + a_w.y * c, 0)) + piv
        apex = G(APEX[0], 0, APEX[1])
        d = apex - a_w
        ln = math.hypot(d.x, d.y)
        alpha = math.atan2(d.x, -d.y)
        m = Matrix.Translation(a_w) @ Matrix.Rotation(alpha, 4, "Z") @ Matrix.Diagonal((1.0, ln / (L0 * S), 1.0, 1.0))
        e.matrix_world = m
    bpy.context.view_layer.update()


def keyframes(halves, legs):
    """One clip: open -> approach -> close on the gate -> closed -> back to open (24 fps)."""
    scn = bpy.context.scene
    scn.render.fps = 24
    keys = [(1, 1.0), (14, 1.0), (40, 0.62), (54, 0.38), (64, 0.0), (72, 0.0), (100, 1.0)]
    for e in list(halves.values()) + [l[0] for l in legs.values()]:
        e.rotation_mode = "XYZ"
    for f, o in keys:
        pose(halves, legs, o)
        for e in halves.values():
            e.keyframe_insert("rotation_euler", frame=f)
        for key in "AB":
            e = legs[key][0]
            e.keyframe_insert("location", frame=f)
            e.keyframe_insert("rotation_euler", frame=f)
            e.keyframe_insert("scale", frame=f)
    scn.frame_start, scn.frame_end = 1, 100
    for act in bpy.data.actions:
        act.name = "cut"


def export(vname):
    os.makedirs(OUT, exist_ok=True)
    path = os.path.join(OUT, "nippers_%s.glb" % vname)
    bpy.ops.export_scene.gltf(filepath=path, export_format="GLB", export_apply=True, export_yup=True,
                              export_materials="EXPORT", export_animations=True, export_animation_mode="ACTIONS",
                              export_force_sampling=True, export_cameras=False, export_lights=False)
    tris = 0
    dg = bpy.context.evaluated_depsgraph_get()
    for o in bpy.context.scene.objects:
        if o.type == "MESH":
            me = o.evaluated_get(dg).to_mesh()
            me.calc_loop_triangles()
            tris += len(me.loop_triangles)
    print("NIPPERS %-10s %6d tris %7d bytes" % (vname, tris, os.path.getsize(path)))


# ------------------------------------------------------------------ previews and mechanical checks
def check(halves, legs, v):
    """Mechanical validation in Blender: shared axis, edge contact, spring hinge coincidence, nothing floating."""
    ok = True
    for key in "AB":
        loc = halves[key].location
        assert (loc - G(0, 0, 0)).length < 1e-9, "pivot mismatch"
    worst_hub = 0.0
    for o in (0.0, 0.25, 0.5, 0.75, 1.0):
        pose(halves, legs, o)
        hubs = []
        for key in "AB":
            e, L0, foot = legs[key]
            hubs.append(e.matrix_world @ Vector((0, -L0 * S, 0)))
        worst_hub = max(worst_hub, (hubs[0] - hubs[1]).length / S)
    print("  spring hinge mismatch (worst, mm): %.4f" % worst_hub)
    ok &= worst_hub < 0.05
    pose(halves, legs, 0.0)
    # cutting edges at closed: find the jaw extremes in x for each plate near the tip
    dg = bpy.context.evaluated_depsgraph_get()
    gap = {}
    for key in "AB":
        pl = bpy.data.objects["Plate" + key].evaluated_get(dg)
        vs = [pl.matrix_world @ q.co for q in pl.data.vertices]
        for z in (11.8, 16, 20.8, TIPZ):
            assert any((q - G(0, 0, z)).length < 1e-5 for q in vs), "missing flush edge"
        xs = [q.x for q in vs if q.y < 1e-5]
        gap[key] = (min(xs), max(xs))
    print("  closed tip x-range A %.3f..%.3f mm, B %.3f..%.3f mm" % (gap["A"][0] / S, gap["A"][1] / S, gap["B"][0] / S, gap["B"][1] / S))
    ok &= gap["A"][0] / S > -0.2 and gap["B"][1] / S < 0.2                  # no overlap past the centre line
    # connectivity: every mesh must touch its half (bounding check against the plate) - verified by parenting; report count
    meshes = [o for o in bpy.data.objects if o.type == "MESH"]
    print("  meshes: %d (all parented to a half or a leg)" % len(meshes))
    for o in meshes:
        p = o.parent
        while p is not None and p.name not in ("HalfA", "HalfB"):
            p = p.parent
        if p is None:
            print("  FLOATING:", o.name)
            ok = False
    return ok


def setup_preview(sprue=True):
    scn = bpy.context.scene
    w = bpy.data.worlds.new("w")
    w.use_nodes = True
    nt = w.node_tree
    for n in list(nt.nodes):
        if n.name != "World Output":
            nt.nodes.remove(n)
    out = nt.nodes["World Output"]
    bg = nt.nodes.new("ShaderNodeBackground")
    # studio environment: a vertical gradient with a bright softbox band, so brushed steel has something to reflect
    tc = nt.nodes.new("ShaderNodeTexCoord")
    sep = nt.nodes.new("ShaderNodeSeparateXYZ")
    ramp = nt.nodes.new("ShaderNodeValToRGB")
    nt.links.new(tc.outputs["Generated"], sep.inputs[0])
    nt.links.new(sep.outputs[2], ramp.inputs[0])
    el = ramp.color_ramp.elements
    el[0].position, el[0].color = 0.0, (0.22, 0.23, 0.26, 1)
    el[1].position, el[1].color = 1.0, (0.95, 0.96, 1.0, 1)
    e2 = el.new(0.42)
    e2.color = (0.5, 0.52, 0.56, 1)
    e3 = el.new(0.62)
    e3.color = (1.6, 1.6, 1.65, 1)
    e4 = el.new(0.72)
    e4.color = (0.25, 0.27, 0.3, 1)
    nt.links.new(ramp.outputs[0], bg.inputs[0])
    bg.inputs[1].default_value = 1.0
    nt.links.new(bg.outputs[0], out.inputs[0])
    scn.world = w
    sun = bpy.data.objects.new("sun", bpy.data.lights.new("sun", "SUN"))
    sun.data.energy = 2.4
    sun.rotation_euler = (math.radians(50), math.radians(10), math.radians(35))
    scn.collection.objects.link(sun)
    fill = bpy.data.objects.new("fill", bpy.data.lights.new("fill", "AREA"))
    fill.data.energy = 60
    fill.data.size = 4
    fill.location = (-2.5, 4.0, 3.0)
    fill.rotation_euler = (math.radians(60), 0, math.radians(-30))
    scn.collection.objects.link(fill)
    scn.view_settings.view_transform = "Standard"
    try:
        scn.render.engine = "BLENDER_EEVEE"
    except TypeError:
        scn.render.engine = "BLENDER_EEVEE_NEXT"
    scn.render.resolution_x = 700
    scn.render.resolution_y = 700
    cam = bpy.data.objects.new("cam", bpy.data.cameras.new("cam"))
    scn.collection.objects.link(cam)
    scn.camera = cam
    rod = None
    if sprue:
        bm = bmesh.new()
        bmesh.ops.create_cone(bm, cap_ends=True, segments=16, radius1=1.1 * S, radius2=1.1 * S, depth=9 * S)
        rod = new_obj("sprue", bm, mat("sprue_grey", (0.55, 0.57, 0.6), 0.5))
        rod.location = G(0, 0, TIPZ - 3.5)
    # a flat grey ground plane below the tool for contact shadows
    bm = bmesh.new()
    bmesh.ops.create_grid(bm, x_segments=1, y_segments=1, size=6)
    gp = new_obj("ground", bm, mat("ground", (0.30, 0.32, 0.36), 0.9))
    gp.location = (0, 1.6, -0.12)
    return cam, rod


def look(cam, loc, target, ortho=None, flip=False):
    cam.location = loc
    d = Vector(target) - Vector(loc)
    cam.rotation_euler = d.to_track_quat("-Z", "Y").to_euler()
    if ortho:
        cam.data.type = "ORTHO"
        cam.data.ortho_scale = ortho
    else:
        cam.data.type = "PERSP"
        cam.data.lens = 55


def render(path):
    bpy.context.scene.render.filepath = path
    bpy.ops.render.render(write_still=True)


def previews(vname, halves, legs, outdir):
    cam, rod = setup_preview(sprue=False)
    c = Vector((0, 1.64, 0))
    shots = {
        "front": (Vector((0, 1.64, 6)), Vector((0, 1.64, 0)), 3.9),
        "side": (Vector((7, 1.64, 0.1)), Vector((0, 1.64, 0.1)), 3.9),
        "three": (Vector((2.6, -2.6, 2.4)), Vector((0, 1.3, 0.0)), None),
    }
    os.makedirs(outdir, exist_ok=True)
    for state, o in (("open", 1.0), ("closed", 0.0)):
        pose(halves, legs, o)
        for name, (loc, tgt, ortho) in shots.items():
            look(cam, loc, tgt, ortho)
            if name == "front":
                cam.rotation_euler = (0, 0, math.pi)
            render(os.path.join(outdir, "%s_%s_%s.png" % (vname, name, state)))
    for st, o in (("open", 1.0), ("closed", 0.0)):
        pose(halves, legs, o)
        look(cam, Vector((0.75, -0.62, 0.62)), Vector((0, 0.16, 0.03)), None)
        cam.data.lens = 90
        render(os.path.join(outdir, "%s_jaws_%s.png" % (vname, st)))
    cam.data.lens = 55
    # head close-up three-quarter, closed
    pose(halves, legs, 0.0)
    look(cam, Vector((1.2, -0.9, 0.9)), Vector((0, 0.35, 0.05)), None)
    render(os.path.join(outdir, "%s_head_closed.png" % vname))
    pose(halves, legs, 1.0)
    render(os.path.join(outdir, "%s_head_open.png" % vname))


def filmstrip(vname, halves, legs, outdir):
    """The five phases with a sprue rod, top-down close-up on the jaws."""
    cam, rod = setup_preview(sprue=True)
    phases = [("1_open", 1.0, True), ("2_approach", 0.62, True), ("3_on_gate", 0.38, True), ("4_closed", 0.0, False), ("5_return", 0.62, False)]
    for name, o, vis in phases:
        pose(halves, legs, o)
        rod.hide_render = not vis
        look(cam, Vector((0, 0.35, 6)), Vector((0, 0.35, 0)), 1.5)
        cam.rotation_euler = (0, 0, math.pi)
        render(os.path.join(outdir, "%s_phase_%s.png" % (vname, name)))


def main():
    outdir = None
    if "--" in sys.argv:
        args = sys.argv[sys.argv.index("--") + 1:]
        outdir = args[0] if args else None
    only = os.environ.get("NIP_ONLY")
    for vname in VARIANTS:
        if only and vname != only:
            continue
        v, halves, legs, apex = build(vname)
        ok = check(halves, legs, v)
        assert ok
        pose(halves, legs, 0.0)
        keyframes(halves, legs)
        bpy.context.scene.frame_set(1)
        pose(halves, legs, 0.0)
        export(vname)
        print("  mechanics check:", "OK" if ok else "FAILED")
        if outdir:
            bpy.context.scene.animation_data_clear() if bpy.context.scene.animation_data else None
            for e in list(halves.values()) + [l[0] for l in legs.values()]:
                e.animation_data_clear()
            previews(vname, halves, legs, outdir)
            if vname == "pro":
                filmstrip(vname, halves, legs, outdir)


main()
