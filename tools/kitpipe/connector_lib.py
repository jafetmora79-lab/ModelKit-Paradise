"""Parametric connector library (Manufacturing Standard V2, see docs/MANUFACTURING_STANDARD_V2.md). Runs inside Blender (bpy), reuses the helpers' conventions of kit_build.py / kit_add_pegs.py.
All lengths are in the kit's game units. `ax` is the INSERTION axis: from the child (peg) toward the parent (socket).
  contact_patch(child, parent)      -> where the two parts really touch (centre on each part, surface normal, gap)
  build_connection(...)             -> male (boss + land + peg) for the child, female (socket boss + bore) for the parent, hole cut in the parent skin
  compatible_axes(axes)             -> do several connectors of one part share an assembly direction
  metadata(...)                     -> one record per connection for validation / manuals / hints / posing
Nothing here knows about a particular kit."""
import math
from dataclasses import dataclass, asdict, field
import numpy as np
import bpy, bmesh
from mathutils import Vector, Matrix, kdtree
from mathutils.bvhtree import BVHTree


@dataclass
class ConnSpec:
    kind: str = "dpeg"            # dpeg | dual | axle
    diameter: float = 0.30        # peg diameter
    depth: float = 0.55           # insertion depth beyond the parent's surface
    clearance: float = 0.04       # socket is this fraction of d larger (per side)
    chamfer: float = 0.25         # entry cone, fraction of d
    key_flat: float = 0.35        # D flat offset from the axis, fraction of d (dpeg)
    boss_d: float = 2.4           # boss diameter in d
    boss_h: float = 0.85          # boss height in d (embedded in the part, 0.35 d stands proud)
    min_wall: float = 0.3         # minimum surrounding material, in d
    dual_gap: float = 2.6         # distance between the two pegs of a dual mount, in d
    key_dir: tuple = (0.0, 0.0, 1.0)   # preferred key direction (projected on the plane normal to the axis)

    def as_dict(self): return asdict(self)


# ---------------------------------------------------------------- geometry helpers
def frame_of(ax, hint=(0, 0, 1)):
    ax = np.asarray(ax, float); ax = ax / np.linalg.norm(ax); h = np.asarray(hint, float)
    side = np.cross(ax, h)
    if np.linalg.norm(side) < 1e-6: side = np.cross(ax, [1, 0, 0])
    side = side / np.linalg.norm(side); up = np.cross(side, ax); return side, up / np.linalg.norm(up)

def circle(n=28): return [(math.cos(a), math.sin(a)) for a in np.linspace(0, 2 * math.pi, n, endpoint=False)]
def d_profile(flat, n=28):
    """unit circle with a flat chord at x = flat (|flat| < 1): the 'D' of a keyed peg"""
    a0 = math.acos(max(-0.95, min(0.95, flat))); pts = [(math.cos(a), math.sin(a)) for a in np.linspace(a0, 2 * math.pi - a0, n)]
    return pts

def prism(origin, ax, side, up, poly, stations, radius):
    """loft a 2D profile (unit coordinates) along ax. stations = [(t, scale)] ; returns a Blender object with end caps"""
    bm = bmesh.new(); rings = []
    for t, sc in stations:
        rings.append([bm.verts.new(Vector(origin) + Vector(ax) * t + (Vector(side) * x + Vector(up) * y) * radius * sc) for x, y in poly])
    n = len(poly)
    for r0, r1 in zip(rings[:-1], rings[1:]):
        for i in range(n): bm.faces.new((r0[i], r0[(i + 1) % n], r1[(i + 1) % n], r1[i]))
    bm.faces.new(rings[0][::-1]); bm.faces.new(rings[-1])
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces[:])
    me = bpy.data.meshes.new("c"); bm.to_mesh(me); bm.free(); ob = bpy.data.objects.new("c", me); bpy.context.scene.collection.objects.link(ob); return ob

def boolean(a, b, op="DIFFERENCE", delete=True):
    md = a.modifiers.new("b", "BOOLEAN"); md.operation = op; md.solver = "EXACT"; md.object = b
    bpy.context.view_layer.objects.active = a; bpy.ops.object.modifier_apply(modifier=md.name)
    if delete: bpy.data.objects.remove(b)

def merge_objects(objs):
    for o in bpy.data.objects: o.select_set(False)
    for o in objs: o.select_set(True)
    bpy.context.view_layer.objects.active = objs[0]; bpy.ops.object.join(); return objs[0]

def plastic_uv(ob, pt):
    """UV of the original vertex nearest to pt: new surfaces take ONE texel of the part's own colour (never a stretched exterior texture)."""
    me = ob.data; kd = kdtree.KDTree(len(me.vertices))
    for v in me.vertices: kd.insert(v.co, v.index)
    kd.balance(); _, vi, _ = kd.find(Vector(pt)); uv = me.uv_layers.active
    for l in me.loops:
        if l.vertex_index == vi: return tuple(uv.data[l.index].uv)
    return (0.5, 0.5)

def finish(ob, uv, name):
    me = ob.data; me.name = name; ob.name = name
    layer = me.uv_layers.new(name="UVMap")
    for l in me.loops: layer.data[l.index].uv = uv
    for p in me.polygons: p.use_smooth = False
    return ob

def bvh_of(ob):
    me = ob.data; me.calc_loop_triangles(); return BVHTree.FromPolygons([v.co[:] for v in me.vertices], [tuple(t.vertices) for t in me.loop_triangles], epsilon=0.0)

def enclosed(p, bvh, far=100.0):
    dirs = [Vector(v) for v in ((1, 0, 0), (-1, 0, 0), (0, 1, 0), (0, -1, 0), (0, 0, 1), (0, 0, -1))]
    return sum(bvh.ray_cast(Vector(p) + d * 1e-5, d, far)[0] is not None for d in dirs)


# ---------------------------------------------------------------- placement from real mating geometry
def contact_patch(child, parent, tol=0.12, fallback=None):
    """Child vertices within `tol` of the parent surface = the real mating patch. Returns centre on the child (cc), on the parent (cp), the insertion
    axis (child -> parent = the parent surface normal reversed so that it points into the parent), the gap along it and the patch size."""
    bp = bvh_of(parent); pts = []; nrm = []; onp = []
    for v in child.data.vertices:
        loc, n, idx, d = bp.find_nearest(v.co)
        if loc is not None and d < tol: pts.append(v.co[:]); onp.append(loc[:]); nrm.append(n[:])
    if len(pts) >= 12:
        pts = np.array(pts); onp = np.array(onp); nm = np.array(nrm).mean(0); nm = nm / np.linalg.norm(nm)
        cc = pts.mean(0); cp = onp.mean(0)
        if enclosed(cp + nm * 0.05, bp) >= 4: nm = -nm              # make the axis point INTO the parent (the side the parent material lies on)
        elif enclosed(cp - nm * 0.05, bp) < 4 and np.dot(cp - cc, nm) < 0: nm = -nm
        ev = np.linalg.eigvalsh(np.cov((pts - cc).T)); size = float(2 * math.sqrt(max(ev[-1], 1e-12)))
        return dict(source="contact_patch", cc=cc, cp=cp, axis=nm, gap=float(np.dot(cp - cc, nm)), patch_n=len(pts), patch_size=size)
    if fallback is None: return None
    ax = np.asarray(fallback["d"], float); ax /= np.linalg.norm(ax); c = np.asarray(fallback["p"], float)
    return dict(source="fallback_marker", cc=c, cp=c, axis=ax, gap=0.0, patch_n=len(pts), patch_size=0.0)

def compatible_axes(axes, max_deg=35.0):
    """one-direction assembly: every insertion axis of a part must lie within max_deg of the mean axis"""
    a = np.array([np.asarray(x) / np.linalg.norm(x) for x in axes]); m = a.mean(0); m /= np.linalg.norm(m)
    worst = max(math.degrees(math.acos(max(-1, min(1, float(x @ m))))) for x in a); return worst <= max_deg, worst


# ---------------------------------------------------------------- build
def _guarded_hole(parent, cutter, snapshot_ok_area_factor=4.0):
    """cut the socket bore through the parent's skin with an exact boolean; refuse (restore) if it re-cuts a lot of the visible surface"""
    me = parent.data; snap = me.copy(); n0 = len(me.polygons); a0 = sum(p.area for p in me.polygons)
    co = np.array([v.co[:] for v in cutter.data.vertices]); lo, hi = co.min(0) - 1e-4, co.max(0) + 1e-4
    carea = sum(p.area for p in cutter.data.polygons)
    boolean(parent, cutter, "DIFFERENCE", delete=False)
    me1 = parent.data; a1 = sum(p.area for p in me1.polygons); ok = (len(me1.polygons) - n0) < 400 and abs(a1 - a0) <= carea
    if ok:
        carry_normals(snap, parent)
        bpy.data.meshes.remove(snap); return True
    parent.data = snap; bpy.data.meshes.remove(me1); return False

def bmesh_volume(ob):
    bm = bmesh.new(); bm.from_mesh(ob.data); v = bm.calc_volume(); bm.free(); return v

def carry_normals(old_me, ob):
    """after a boolean: custom normals of untouched loops come from the nearest original vertex, new faces use their flat normal"""
    kd = kdtree.KDTree(len(old_me.vertices)); onr = {}
    for v in old_me.vertices: kd.insert(v.co, v.index)
    kd.balance()
    for l in old_me.loops: onr.setdefault(l.vertex_index, old_me.corner_normals[l.index].vector[:])
    me = ob.data; out = []
    for poly in me.polygons:
        for li in poly.loop_indices:
            co = me.vertices[me.loops[li].vertex_index].co; _, vi, d = kd.find(co)
            out.append(Vector(onr[vi]) if d < 1e-4 and vi in onr else Vector(poly.normal))
    me.normals_split_custom_set(out); me.update()

def attach(part, solids):
    """join solids into the part keeping the part's custom normals (new faces flat)"""
    if not solids: return part
    nrm = [Vector(n.vector) for n in part.data.corner_normals]; mat = part.data.materials[0] if len(part.data.materials) else None
    for s in solids:
        if mat is not None: s.data.materials.clear(); s.data.materials.append(mat)
        for poly in s.data.polygons: nrm += [Vector(poly.normal)] * poly.loop_total
    ob = merge_objects([part] + list(solids)); ob.data.normals_split_custom_set(nrm); ob.data.update(); return ob

def build_connection(child, parent, patch, spec: ConnSpec, key_dir=None):
    """Create male (child) and female (parent) for one connection. Returns dict(male=[objs], female=[objs], record=dict). The objects are NOT yet joined: call attach()."""
    d = spec.diameter; ax = np.asarray(patch["axis"], float); cc = np.asarray(patch["cc"], float); gap = max(patch["gap"], 0.0)
    side, up = frame_of(ax, key_dir or spec.key_dir); r = d / 2; cl = 1 + 2 * spec.clearance
    uv_c = plastic_uv(child, cc); uv_p = plastic_uv(parent, patch["cp"]); male = []; female = []; cutters = []; rec_pegs = []
    offs = [0.0] if spec.kind != "dual" else [-spec.dual_gap * d / 2, spec.dual_gap * d / 2]
    for k, off in enumerate(offs):
        o = cc + side * off
        peg_poly = d_profile(spec.key_flat * 2) if spec.kind == "dpeg" else circle()
        tip = gap + spec.depth
        peg_st = [(0.2 * d, 1.0), (tip - spec.chamfer * d, 1.0), (tip, 0.7)]
        boss = prism(o, ax, side, up, circle(), [(-spec.boss_h * d + 0.35 * d, 1.0), (0.35 * d, 1.0)], spec.boss_d * r)           # boss: solid cylinder, flat land proud by 0.35 d
        land = prism(o, ax, side, up, circle(), [(0.15 * d, 1.0), (0.35 * d, 1.0)], spec.boss_d * r * 1.12)                        # flat mating land (wider than the boss)
        peg = prism(o, ax, side, up, peg_poly, peg_st, r)
        if spec.kind == "axle":
            head = prism(o, ax, side, up, circle(), [(0.05 * d, 1.0), (0.35 * d, 1.0)], 0.95 * d); cap = prism(o, ax, side, up, circle(), [(tip - 0.1 * d, 1.0), (tip + 0.25 * d, 1.0)], 0.78 * d)
            m = merge_objects([boss, land, peg, head, cap])
        else: m = merge_objects([boss, land, peg])
        male.append(finish(m, uv_c, f"male{k}"))
        # socket: boss behind the parent's skin, D bore with clearance + entry chamfer, hole cut through the skin
        s0 = gap; bore_poly = d_profile(spec.key_flat * 2) if spec.kind == "dpeg" else circle()
        sboss = prism(o, ax, side, up, circle(), [(s0 - 0.15 * d, 1.0), (s0 + spec.depth + 0.5 * d, 1.0)], 1.0 * spec.boss_d * r * 0.8)
        bore_st = [(s0 - 0.6 * d, 1 + spec.chamfer + 0.04), (s0, 1 + spec.chamfer + 0.04), (s0 + spec.chamfer * d, cl), (s0 + spec.depth + 0.1 * d, cl)]
        bore = prism(o, ax, side, up, bore_poly, bore_st, r)
        bore2 = prism(o, ax, side, up, bore_poly, bore_st, r)
        boolean(sboss, bore, "DIFFERENCE"); female.append(finish(sboss, uv_p, f"female{k}")); cutters.append(finish(bore2, uv_p, f"cutter{k}"))
        rec_pegs.append(dict(offset=float(off), position=(o).tolist(), tip=(o + ax * tip).tolist()))
    return dict(male=male, female=female, cutters=cutters, pegs=rec_pegs, side=side.tolist(), up=up.tolist())

def checks(child, parent, patch, spec, built):
    """wall material around the base (child) and the socket (parent), clearance, entry chamfer"""
    d = spec.diameter; ax = np.asarray(patch["axis"]); side, up = frame_of(ax, spec.key_dir); bc = bvh_of(child); bp = bvh_of(parent); res = []
    for pg in built["pegs"]:
        o = np.asarray(pg["position"]); ring = lambda t, k: [o + ax * t + (side * math.cos(a) + up * math.sin(a)) * k * d for a in np.linspace(0, 2 * math.pi, 8, endpoint=False)]
        wc = float(np.mean([enclosed(x, bc) >= 3 for x in ring(-0.3 * d, 1.0 + spec.min_wall)])); wp = float(np.mean([enclosed(x, bp) >= 3 for x in ring(patch["gap"] + spec.depth * 0.5, 1.0 + spec.min_wall)]))
        res.append(dict(wall_child=round(wc, 2), wall_parent=round(wp, 2)))
    return dict(per_peg=res, clearance_per_side=round(spec.clearance * d, 4), entry_chamfer=round(spec.chamfer * d, 4))

def metadata(cid, parent, child, spec, patch, built, chk, part_ids, depends_on, articulated, hole_cut, retaining_cap=False, explode=3.0):
    ax = np.asarray(patch["axis"]); up = built["up"]
    return dict(id=cid, parent=parent, child=child, parent_id=part_ids[parent], child_id=part_ids[child], type=spec.kind, spec=spec.as_dict(),
                position=[round(float(x), 4) for x in patch["cc"]], orientation=dict(insertion_axis=[round(float(x), 4) for x in ax], key_direction=[round(float(x), 4) for x in up], up=[round(float(x), 4) for x in up]),
                insertion_direction=[round(float(x), 4) for x in ax], assembled_transform=[[1, 0, 0, 0], [0, 1, 0, 0], [0, 0, 1, 0], [0, 0, 0, 1]],
                exploded_offset=[round(float(x), 4) for x in (-ax * (spec.depth + explode))], depends_on=depends_on, articulated=articulated, retaining_cap=retaining_cap,
                placement_source=patch["source"], patch=dict(points=patch["patch_n"], size=round(patch["patch_size"], 3), gap=round(patch["gap"], 4)),
                pegs=built["pegs"], checks=dict(chk, hole_cut=hole_cut))
