"""Parametric connector library (Manufacturing Standard V2.1, see docs/MANUFACTURING_STANDARD_V2.md). Runs inside Blender (bpy).
All lengths are game units. `ax` is the INSERTION axis: from the child (peg) into the parent (socket).
  contact_patch      where the two parts really touch -> centre, insertion axis (sign decided by which side is parent material), major direction
  build_connection   boss + chamfered collar + keyed/round peg (child), socket boss + bore + chamfered countersink (parent), guarded localized hole cut
  build_cap          retaining cap as its OWN part (head + push-in pin) for an axle stub with a blind bore
  validate           mechanical fit: dimensions, clearance, axis, insertion-path collision sweep, seating, walls, exterior protrusion
  compatible_axes    one-direction assembly check for several connectors on one part
  metadata           one record per connection
Only localized primitive-solid operations are used; the Meshy meshes are never rebuilt."""
import math
from dataclasses import dataclass, asdict
import numpy as np
import bpy, bmesh
from mathutils import Vector, kdtree
from mathutils.bvhtree import BVHTree

PLASTIC = None   # (u, v) of the kit's neutral plastic texel; set with set_plastic()


@dataclass
class ConnSpec:
    kind: str = "dpeg"            # dpeg | dual | axle
    diameter: float = 0.30
    depth: float = 0.55           # insertion depth beyond the parent's surface
    clearance: float = 0.04       # socket radius is larger than the peg by this fraction of d
    chamfer: float = 0.25         # entry cone / tip chamfer, fraction of d
    key_flat: float = 0.35        # D flat offset from the axis (fraction of d, dpeg)
    boss_d: float = 2.4           # boss diameter in d (auto-shrunk until it lies inside the part)
    boss_h: float = 0.85          # boss depth inside the part, in d
    min_wall: float = 0.3         # minimum surrounding material, in d
    dual_gap: float = 2.6         # distance between the two pegs of a dual mount, in d
    key_dir: tuple = (0.0, 0.0, 1.0)
    cap: bool = False             # axle only: stub + separate retaining cap
    pad: float = 0.0              # >0: internal reinforcement pad (standoff, in d) that sits in a recess of the PARENT; for thin child parts

    def as_dict(self): return asdict(self)


# ------------------------------------------------------------------ small helpers
def set_plastic(albedo_path):
    """neutral grey texel of the real albedo: every new surface uses exactly this one texel (clean uniform plastic, nothing stretched)"""
    global PLASTIC, ALBEDO_PX
    img = bpy.data.images.load(albedo_path); w, h = img.size; px = np.array(img.pixels[:]).reshape(h, w, 4)[:, :, :3]; ALBEDO_PX = px
    mx, mn = px.max(2), px.min(2); sat = (mx - mn) / (mx + 1e-6); m = (sat < 0.15) & (mx > 0.12) & (mx < 0.4); ys, xs = np.nonzero(m)
    med = np.median(px[ys, xs], axis=0); k = np.argmin(np.abs(px[ys, xs] - med).sum(1)); PLASTIC = ((xs[k] + 0.5) / w, (ys[k] + 0.5) / h); bpy.data.images.remove(img)
    return PLASTIC

def frame_of(ax, hint=(0, 0, 1)):
    ax = np.asarray(ax, float); ax = ax / np.linalg.norm(ax); h = np.asarray(hint, float); side = np.cross(ax, h)
    if np.linalg.norm(side) < 1e-6: side = np.cross(ax, [1, 0, 0])
    side = side / np.linalg.norm(side); up = np.cross(side, ax); return side, up / np.linalg.norm(up)

def circle(n=32): return [(math.cos(a), math.sin(a)) for a in np.linspace(0, 2 * math.pi, n, endpoint=False)]
def d_profile(flat, n=32):
    """unit circle with a flat chord at x = flat: the 'D' of a keyed peg"""
    a0 = math.acos(max(-0.95, min(0.95, flat))); return [(math.cos(a), math.sin(a)) for a in np.linspace(a0, 2 * math.pi - a0, n)]

def prism(origin, ax, side, up, poly, stations, radius, name="c"):
    """loft a 2D unit profile along ax; stations = [(t, scale)]; closed with end caps"""
    bm = bmesh.new(); rings = []
    for t, sc in stations:
        rings.append([bm.verts.new(Vector(origin) + Vector(ax) * t + (Vector(side) * x + Vector(up) * y) * radius * sc) for x, y in poly])
    n = len(poly)
    for r0, r1 in zip(rings[:-1], rings[1:]):
        for i in range(n): bm.faces.new((r0[i], r0[(i + 1) % n], r1[(i + 1) % n], r1[i]))
    bm.faces.new(rings[0][::-1]); bm.faces.new(rings[-1])
    bmesh.ops.remove_doubles(bm, verts=bm.verts[:], dist=1e-6); bmesh.ops.recalc_face_normals(bm, faces=bm.faces[:])
    me = bpy.data.meshes.new(name); bm.to_mesh(me); bm.free(); ob = bpy.data.objects.new(name, me); bpy.context.scene.collection.objects.link(ob); return ob

def boolean(a, b, op="DIFFERENCE", delete=True):
    md = a.modifiers.new("b", "BOOLEAN"); md.operation = op; md.solver = "EXACT"; md.object = b
    bpy.context.view_layer.objects.active = a; bpy.ops.object.modifier_apply(modifier=md.name)
    if delete: bpy.data.objects.remove(b)

def merge_objects(objs):
    for o in bpy.data.objects: o.select_set(False)
    for o in objs: o.select_set(True)
    bpy.context.view_layer.objects.active = objs[0]; bpy.ops.object.join(); return objs[0]

def plastic_uv(ob, pt):
    if PLASTIC is not None: return PLASTIC
    me = ob.data; kd = kdtree.KDTree(len(me.vertices))
    for v in me.vertices: kd.insert(v.co, v.index)
    kd.balance(); _, vi, _ = kd.find(Vector(pt)); uv = me.uv_layers.active
    for l in me.loops:
        if l.vertex_index == vi: return tuple(uv.data[l.index].uv)
    return (0.5, 0.5)

def finish(ob, uv, name):
    me = ob.data; me.name = name; ob.name = name; layer = me.uv_layers.new(name="UVMap")
    for l in me.loops: layer.data[l.index].uv = uv
    for p in me.polygons: p.use_smooth = False
    return ob

def bvh_of(ob):
    me = ob.data; me.calc_loop_triangles(); return BVHTree.FromPolygons([v.co[:] for v in me.vertices], [tuple(t.vertices) for t in me.loop_triangles], epsilon=0.0)

def bvh_from(verts, tris): return BVHTree.FromPolygons([tuple(v) for v in verts], tris, epsilon=0.0)

def enclosed(p, bvh, far=100.0):
    return sum(bvh.ray_cast(Vector(p) + Vector(d) * 1e-5, Vector(d), far)[0] is not None for d in ((1, 0, 0), (-1, 0, 0), (0, 1, 0), (0, -1, 0), (0, 0, 1), (0, 0, -1)))

def ring_pts(o, ax, side, up, rad, t, n=8):
    return [np.asarray(o) + ax * t + (side * math.cos(a) + up * math.sin(a)) * rad for a in np.linspace(0, 2 * math.pi, n, endpoint=False)]


# ------------------------------------------------------------------ placement from real mating geometry
def contact_patch(child, parent, parent_bvh, tol=0.12, fallback=None, d=0.25, trust_marker=False):
    """Child vertices within `tol` of the parent surface = the mating patch. The insertion axis is the surface normal with its sign chosen by which side
    holds parent material; when the patch is small/curved (axis disagrees >30 deg with the kit's analysed marker) the marker axis is used and flagged."""
    pts = []; onp = []; nrm = []
    for v in child.data.vertices:
        loc, n, idx, dist = parent_bvh.find_nearest(v.co)
        if loc is not None and dist < tol: pts.append(v.co[:]); onp.append(loc[:]); nrm.append(n[:])
    fb = None
    if fallback is not None: fb = np.asarray(fallback["d"], float); fb = fb / np.linalg.norm(fb)
    if len(pts) < 12:
        if fb is None: return None
        c = np.asarray(fallback["p"], float); return dict(source="fallback_marker", cc=c, cp=c, axis=fb, gap=0.0, patch_n=len(pts), patch_size=0.0, major=frame_of(fb)[0], angle_to_marker=0.0)
    pts = np.array(pts); onp = np.array(onp); nm = np.array(nrm).mean(0); nm = nm / np.linalg.norm(nm); cc = pts.mean(0); cp = onp.mean(0)
    score = lambda a: sum(enclosed(cp + a * k * d, parent_bvh) for k in (0.4, 0.8, 1.2))
    sp, sm = score(nm), score(-nm); ax = nm if sp > sm else -nm
    if abs(sp - sm) <= 2 and fb is not None: ax = nm if float(nm @ fb) > 0 else -nm
    ang = math.degrees(math.acos(max(-1, min(1, float(ax @ fb))))) if fb is not None else 0.0; src = "contact_patch"
    if fb is not None and ang > 30 and trust_marker: ax = fb; src = "contact_patch+marker_axis"
    cov = np.cov((pts - cc).T); ev, evec = np.linalg.eigh(cov); maj = evec[:, -1] - ax * float(evec[:, -1] @ ax); maj = maj / np.linalg.norm(maj) if np.linalg.norm(maj) > 1e-6 else frame_of(ax)[0]
    return dict(source=src, cc=cc, cp=cp, axis=ax, gap=float((cp - cc) @ ax), patch_n=len(pts), patch_size=float(2 * math.sqrt(max(ev[-1], 1e-12))), major=maj, angle_to_marker=round(ang, 1))

def compatible_axes(axes, max_deg=35.0):
    """one-direction assembly: every insertion axis of a part lies within max_deg of the mean axis"""
    a = np.array([np.asarray(x, float) / np.linalg.norm(x) for x in axes]); m = a.mean(0); m /= np.linalg.norm(m)
    worst = max(math.degrees(math.acos(max(-1, min(1, float(x @ m))))) for x in a); return worst <= max_deg, worst

def far_exit(parent_bvh, start, ax, maxlen=3.0):
    """distance along ax to the LAST surface crossing within maxlen (far side of the parent) or None"""
    pos = Vector(start); tot = 0.0; last = None
    for _ in range(8):
        h = parent_bvh.ray_cast(pos, Vector(ax), maxlen - tot)
        if h[0] is None: break
        tot += h[3] + 1e-4; last = tot; pos = h[0] + Vector(ax) * 1e-4
    return last


# ------------------------------------------------------------------ localized geometry operations
def remove_slivers(ob, center, radius, max_faces=30):
    """delete tiny loose islands left around a boolean cut (irregular fragments); only islands near the cut"""
    bm = bmesh.new(); bm.from_mesh(ob.data); bm.faces.ensure_lookup_table(); seen = set(); kill = []
    for f in bm.faces:
        if f.index in seen: continue
        comp = [f]; seen.add(f.index); st = [f]
        while st:
            g = st.pop()
            for e in g.edges:
                for h in e.link_faces:
                    if h.index not in seen: seen.add(h.index); comp.append(h); st.append(h)
        if len(comp) <= max_faces:
            c = sum((x.calc_center_median() for x in comp), Vector()) / len(comp)
            if (c - Vector(center)).length < radius: kill += comp
    n = len(kill)
    if kill: bmesh.ops.delete(bm, geom=kill, context="FACES")
    bm.to_mesh(ob.data); bm.free(); ob.data.update(); return n

def carry_normals(old_me, ob):
    """after a boolean: untouched loops keep the nearest original vertex's custom normal, new faces use their flat normal"""
    kd = kdtree.KDTree(len(old_me.vertices)); onr = {}
    for v in old_me.vertices: kd.insert(v.co, v.index)
    kd.balance()
    for l in old_me.loops: onr.setdefault(l.vertex_index, old_me.corner_normals[l.index].vector[:])
    me = ob.data; out = []
    for poly in me.polygons:
        for li in poly.loop_indices:
            co = me.vertices[me.loops[li].vertex_index].co; _, vi, dd = kd.find(co)
            out.append(Vector(onr[vi]) if dd < 1e-4 and vi in onr else Vector(poly.normal))
    me.normals_split_custom_set(out); me.update()

def guarded_hole(parent, cutter, center, radius):
    """cut the bore through the parent's skin with an exact boolean on a small primitive; refuse (restore) if it changes more surface than the cutter itself"""
    me = parent.data; snap = me.copy(); n0 = len(me.polygons); a0 = sum(p.area for p in me.polygons); carea = sum(p.area for p in cutter.data.polygons)
    boolean(parent, cutter, "DIFFERENCE", delete=False); cut = remove_slivers(parent, center, radius)
    me1 = parent.data; a1 = sum(p.area for p in me1.polygons); ok = (len(me1.polygons) - n0) < 400 and abs(a1 - a0) <= carea
    if ok: carry_normals(snap, parent); bpy.data.meshes.remove(snap); return True, cut
    parent.data = snap; bpy.data.meshes.remove(me1); return False, 0

def attach(part, solids):
    """join solids into the part keeping its custom normals (new faces flat)"""
    if not solids: return part
    nrm = [Vector(n.vector) for n in part.data.corner_normals]; mat = part.data.materials[0] if len(part.data.materials) else None
    for s in solids:
        if mat is not None: s.data.materials.clear(); s.data.materials.append(mat)
        for poly in s.data.polygons: nrm += [Vector(poly.normal)] * poly.loop_total
    ob = merge_objects([part] + list(solids)); ob.data.normals_split_custom_set(nrm); ob.data.update(); return ob

def fit_boss(orig_bvh, o, ax, side, up, d, spec, r_boss0, cands):
    """largest boss (1.0, .8, .65, .5 of nominal) with a depth from cands [(t1, t2, H)] whose rim rings lie inside the ORIGINAL part (no poke-through)."""
    for k in (1.0, 0.8, 0.65, 0.5):
        rad = r_boss0 * k
        if rad < 0.5 * d * (1 + 2 * spec.min_wall) - 1e-9: break
        for t1, t2, H in cands:
            pts = ring_pts(o, ax, side, up, rad, t1) + ring_pts(o, ax, side, up, rad, t2)
            if np.mean([enclosed(p, orig_bvh) >= 3 for p in pts]) >= 0.85: return rad, k, H
    return None, 0, None

def find_site(bvh_c, bvh_p, cc, ax, side, up, d, spec, offs, s0, end_depth, thr_end):
    """search the mating patch (small in-plane shifts, nearest first) for the first site where the child boss AND the parent socket boss fit for every peg of the connector"""
    grid = sorted([(a * 0.06 * d / 0.2, b * 0.06 * d / 0.2) for a in range(-3, 4) for b in range(-3, 4)], key=lambda x: x[0] ** 2 + x[1] ** 2)
    hs = [h for h in (spec.boss_h, 0.6, 0.4, 0.25)]; why = dict(child=0, parent=0)
    for da, db in grid:
        c2 = cc + side * da + up * db; fits = []
        for off in offs:
            o = c2 + side * off
            rb, kb, H = fit_boss(bvh_c, o, ax, side, up, d, spec, spec.boss_d * d / 2, [(-0.25 * h * d, -h * d, h) for h in hs])
            if rb is None: why['child'] += 1; break
            rs, ks, _ = fit_boss(bvh_p, o, ax, side, up, d, spec, 0.8 * spec.boss_d * d / 2, [(s0 + 0.5 * d, thr_end if thr_end else s0 + end_depth, None)])
            if rs is None: why['parent'] += 1; break
            fits.append((rb, kb, H, rs, ks))
        else: return c2, fits, why
    return None, None, why


def find_site_pad(bvh_c, bvh_p, cc, ax, side, up, d, spec, offs, s0):
    """thin child: the reinforcement pad stands off the child's back into a recess of the parent, so the material that must exist is the PARENT's around the recess
    and floor; the child only needs its back surface at the pad (rim of the pad base mostly inside the child's outline)."""
    grid = sorted([(a * 0.06 * d / 0.2, b * 0.06 * d / 0.2) for a in range(-3, 4) for b in range(-3, 4)], key=lambda x: x[0] ** 2 + x[1] ** 2); why = dict(child=0, parent=0)
    for da, db in grid:
        c2 = cc + side * da + up * db; fits = []
        for off in offs:
            o = c2 + side * off; found = None
            for k in (1.0, 0.8, 0.65):
                rb = spec.boss_d * d / 2 * k
                if rb < 0.8 * d - 1e-9: break
                rw = rb * 1.06 + spec.min_wall * d
                pp = ring_pts(o, ax, side, up, rw, s0 + 0.5 * spec.pad * d) + ring_pts(o, ax, side, up, rw, s0 + spec.pad * d + spec.depth)
                if np.mean([enclosed(p, bvh_p) >= 3 for p in pp]) < 0.85: why['parent'] += 1; continue
                cp_ = ring_pts(o, ax, side, up, 0.9 * rb, 0.0, n=12) + [np.asarray(o)]
                if np.mean([bvh_c.find_nearest(Vector(p))[3] <= 0.15 * d for p in cp_]) < 0.8: why['child'] += 1; continue      # the pad footprint lies ON the child's back surface (inside its outline)
                found = (rb, k, spec.pad, rw, 1.0); break
            if found is None: break
            fits.append(found)
        else: return c2, fits, why
    return None, None, why

def neighbors_hit(solids, others):
    """names of OTHER parts (original meshes) that the new solids intersect: reinforcement must not interfere with neighbours"""
    tris = []; verts = []; base = 0
    for s in solids:
        s.data.calc_loop_triangles(); verts += [v.co[:] for v in s.data.vertices]; tris += [tuple(base + i for i in tr.vertices) for tr in s.data.loop_triangles]; base += len(s.data.vertices)
    mine = bvh_from(verts, tris); return [n for n, b in others.items() if mine.overlap(b)]


# ------------------------------------------------------------------ build
def _build(child, parent, patch, spec, bvh_child0, bvh_parent0, key_dir=None, through=None, with_cap=False):
    """male (child) + female (parent) solids for one connection. through = distance (from cc) where the axle leaves the far side of the parent."""
    d = spec.diameter; r = d / 2; ax = np.asarray(patch["axis"], float); cc = np.asarray(patch["cc"], float); gap = min(max(patch["gap"], 0.0), 0.3)
    kd = key_dir or spec.key_dir; side, up = frame_of(ax, kd)
    if spec.kind == "dual": side = np.asarray(patch["major"], float); up = np.cross(ax, side); up /= np.linalg.norm(up)
    uv_c = plastic_uv(child, cc); uv_p = plastic_uv(parent, patch["cp"]); cl = 1 + 2 * spec.clearance; ch = spec.chamfer
    offs = [0.0] if spec.kind != "dual" else [-spec.dual_gap * d / 2, spec.dual_gap * d / 2]
    key = d_profile(spec.key_flat * 2) if spec.kind in ("dpeg",) else circle()
    male = []; female = []; cutters = []; pegs = []; probes = []; info = dict(boss_scale=None, sboss_scale=None)
    thr = through is not None; s0 = gap; pad = spec.pad; PADD = pad * d
    if spec.kind == "tab": key = [(-1.5, -0.5), (1.5, -0.5), (1.5, 0.5), (-1.5, 0.5)]
    if pad > 0 and not thr: c2, fits, why = find_site_pad(bvh_child0, bvh_parent0, cc, ax, side, up, d, spec, offs, s0)
    else: c2, fits, why = find_site(bvh_child0, bvh_parent0, cc, ax, side, up, d, spec, offs, s0, spec.depth, (through - 0.1 * d) if thr else None)
    if c2 is None: return dict(error=f"no_room (thin part): child {why['child']}, parent {why['parent']} of 49 sites")
    patch["cc"] = c2; cc = c2; collar_t = PADD
    for k, off in enumerate(offs):
        if pad > 0 and not thr: rb, kb, H, rw, ks = fits[k]; rs = rw
        else: rb, kb, H, rs, ks = fits[k]
        o = cc + side * off; tip = s0 + PADD + spec.depth if not thr else through + (0.62 * d if with_cap else 0.0)
        end = (through if thr else tip + 0.5 * d)
        info["boss_scale"], info["sboss_scale"], info["boss_depth_d"], info["pad"] = kb, ks, (H if pad == 0 else 0.1), pad
        if pad > 0 and not thr: boss = prism(o, ax, side, up, circle(), [(-0.05 * d, 1.0), (PADD, 1.0)], rb, "boss")
        else: boss = prism(o, ax, side, up, circle(), [(-H * d, 1.0), (0.0, 1.0)], rb, "boss")
        collar = prism(o, ax, side, up, circle(), [(collar_t, 1.0), (collar_t + 0.07 * d, 1.0), (collar_t + 0.13 * d, 0.86)], rb, "collar")
        st = [(collar_t + 0.05 * d, 1.18), (collar_t + 0.2 * d, 1.0)] if spec.kind != "tab" else [(collar_t + 0.1 * d, 1.0)]
        if thr and with_cap: st += [(through - 0.01 * d, 1.0), (through, 0.85), (tip - 0.1 * d, 0.85), (tip, 0.74)]
        else: st += [(tip - ch * d, 1.0), (tip, 0.7)]
        peg = prism(o, ax, side, up, key, st, r, "peg")
        if thr and with_cap:
            pd = 0.55 * d; sb = prism(o, ax, side, up, circle(), [(tip - pd, 1.0), (tip + 0.2 * d, 1.0)], 0.2 * d * 1.1, "sb"); boolean(peg, sb)
        probe = peg.copy(); probe.data = peg.data.copy(); bpy.context.scene.collection.objects.link(probe)
        if pad > 0 and not thr:
            pb = boss.copy(); pb.data = boss.data.copy(); bpy.context.scene.collection.objects.link(pb); probe = merge_objects([probe, pb])
        probes.append(probe)
        m = merge_objects([boss, collar, peg]); male.append(finish(m, uv_c, f"male{k}"))
        sboss = prism(o, ax, side, up, circle(), [(s0 + 0.05 * d, 1.0), (end, 1.0)], rs, "sboss")
        if pad > 0 and not thr:
            floor = s0 + PADD + 0.14 * d; rcut = rb * 1.06
            rec = prism(o, ax, side, up, circle(), [(s0 - 0.6 * d, 1.0 + 0.04 / (rcut / (d / 2))), (s0, 1.0 + 0.04 / (rcut / (d / 2))), (s0 + 0.1 * d, 1.0), (floor, 1.0)], rcut, "rec"); rec2 = prism(o, ax, side, up, circle(), [(s0 - 0.6 * d, 1.0 + 0.04 / (rcut / (d / 2))), (s0, 1.0 + 0.04 / (rcut / (d / 2))), (s0 + 0.1 * d, 1.0), (floor, 1.0)], rcut, "rec2")
            bst = [(floor - 0.3 * d, 1 + ch + 0.04), (floor, 1 + ch + 0.04), (floor + ch * d, cl), (tip + 0.1 * d, cl)]
            boolean(sboss, rec); cutters.append(finish(rec2, uv_p, f"rcut{k}"))
        elif thr: bst = [(s0 - 0.6 * d, 1 + ch + 0.04), (s0, 1 + ch + 0.04), (s0 + ch * d, cl), (through - ch * d, cl), (through, 1 + ch + 0.04), (through + 0.6 * d, 1 + ch + 0.04)]
        else: bst = [(s0 - 0.6 * d, 1 + ch + 0.04), (s0, 1 + ch + 0.04), (s0 + ch * d, cl), (tip + 0.1 * d, cl)]
        bore = prism(o, ax, side, up, key, bst, r, "bore"); bore2 = prism(o, ax, side, up, key, bst, r, "cutter")
        boolean(sboss, bore); female.append(finish(sboss, uv_p, f"female{k}")); cutters.append(finish(bore2, uv_p, f"cutter{k}"))
        pegs.append(dict(offset=float(off), position=o.tolist(), tip=(o + ax * tip).tolist(), seat=(o + ax * s0).tolist(), exit=(o + ax * through).tolist() if thr else None))
    return dict(male=male, female=female, cutters=cutters, pegs=pegs, probes=probes, side=side.tolist(), up=up.tolist(), key=("D" if spec.kind == "dpeg" else "tab" if spec.kind == "tab" else "round"), ax=ax, info=info, tip_t=tip, pad=pad)

def build_connection(child, parent, patch, spec, bvh_child0, bvh_parent0, key_dir=None, through=None, with_cap=False):
    """try the nominal diameter, then 0.8 and 0.65 of it (thin parts), keeping depth >= 1.2 r; the spec actually used is returned in built['spec']"""
    import dataclasses
    last = None
    for f in (1.0, 0.8, 0.65):
        s2 = dataclasses.replace(spec, diameter=round(spec.diameter * f, 4), depth=round(max(spec.depth * f, 0.6 * spec.diameter * f), 4)); p2 = dict(patch)
        b = _build(child, parent, p2, s2, bvh_child0, bvh_parent0, key_dir, through, with_cap)
        if "error" not in b: patch["cc"] = p2["cc"]; b["spec"] = s2; b["scale"] = f; return b
        last = b
    return last

def build_cap(tip_point, ax, d, name):
    """retaining cap as an independent part: chamfered head + push-in pin. Sits at tip_point (centre of the stub end) on the far side, pin points back along -ax."""
    side, up = frame_of(ax, (0, 0, 1)); r = d / 2
    head = prism(tip_point, ax, side, up, circle(), [(0.0, 1.05), (0.2 * d, 1.05), (0.3 * d, 0.84)], r, "head")
    pin = prism(tip_point, ax, side, up, circle(), [(-0.5 * d, 0.3), (-0.4 * d, 0.4), (0.01 * d, 0.4)], r, "pin")
    cap = merge_objects([head, pin]); finish(cap, PLASTIC or (0.5, 0.5), name); return cap


# ------------------------------------------------------------------ validation
def sweep_overlap(probe, parent_bvh, ax, t_start, steps=16):
    """move the peg probe from t_start (exploded) to 0 (seated) along -ax; the steps where it intersects the parent"""
    me = probe.data; me.calc_loop_triangles(); base = np.array([v.co[:] for v in me.vertices]); tris = [tuple(t.vertices) for t in me.loop_triangles]; bad = []
    for t in np.linspace(t_start, 0.0, steps):
        shifted = base - np.asarray(ax) * t
        if bvh_from(shifted, tris).overlap(parent_bvh): bad.append(round(float(t), 3))
    return bad

def validate(parent_final, patch, spec, built, bvh_child0, bvh_parent0, explode=1.2, cap=False):
    """mechanical fit report. Every check is a hard pass/fail with fixed thresholds."""
    d = spec.diameter; r = d / 2; ax = np.asarray(patch["axis"], float); bp = bvh_of(parent_final); res = {}; fails = []
    side, up = np.asarray(built["side"]), np.asarray(built["up"]); thr = built["pegs"][0]["exit"] is not None
    cl_meas = []; pd_meas = []
    for pg, probe in zip(built["pegs"], built["probes"]):
        o = np.asarray(pg["position"]); pv = np.array([v.co[:] for v in probe.data.vertices]); rel = pv - o; axl = rel @ ax; perp = np.linalg.norm(rel - np.outer(axl, ax), axis=1)
        lo = 0.2 * d + built.get('pad', 0) * d - 1e-4; hi = built["tip_t"] - spec.chamfer * d + 1e-4
        if thr and cap: hi = float(np.linalg.norm(np.asarray(pg["exit"]) - o)) + 1e-4
        ax_sel = (axl > lo) & (axl < hi); pm = float(perp[ax_sel].max()) if ax_sel.any() else float(perp.max()); sel = ax_sel & (perp > 0.92 * pm); pd_meas.append(2 * pm)
        pts = pv[sel][::max(1, int(sel.sum() // 60))]
        cl_meas.append(min(bp.find_nearest(Vector(p))[3] for p in pts) if len(pts) else float("nan"))
    nominal = spec.clearance * d; res["peg_diameter"] = round(min(pd_meas), 4); res["clearance_min"] = round(min(cl_meas), 4); res["clearance_nominal"] = round(nominal, 4)
    if not (0.5 * nominal <= min(cl_meas) <= 1.8 * nominal): fails.append("clearance")
    o0 = np.asarray(built["pegs"][0]["position"]); h = bp.ray_cast(Vector(o0 - ax * 0.6), Vector(ax), 1.5)
    ang = math.degrees(math.acos(max(-1, min(1, abs(float(np.asarray(h[1]) @ ax)))))) if h[0] is not None else 0.0; res["entry_surface_angle_deg"] = round(ang, 1)
    if ang > 40: fails.append("entry_angle")
    bad = []
    for pr in built["probes"]: bad += sweep_overlap(pr, bp, ax, spec.depth + explode)
    res["path_collisions"] = len(bad)
    if bad: fails.append("path_collision")
    if not thr:
        tip = np.asarray(built["pegs"][0]["tip"]); h2 = bp.ray_cast(Vector(tip), Vector(ax), 1.0); room = float(h2[3]) if h2[0] is not None else float("nan")
        res["seat_room_behind_tip"] = round(room, 4)
        if not (room > 0 and room <= 0.35 * d + 1e-6): fails.append("seating")
    else: res["seat_room_behind_tip"] = None
    rr = r * (1 + 2 * spec.min_wall)
    wc = np.mean([enclosed(p, bvh_child0) >= 3 for pg in built["pegs"] for p in ring_pts(pg["position"], ax, side, up, rr, -0.25 * built["info"]["boss_depth_d"] * d)]) if built.get('pad', 0) == 0 else 1.0
    wp = np.mean([enclosed(p, bvh_parent0) >= 3 for pg in built["pegs"] for p in ring_pts(pg["position"], ax, side, up, rr, max(patch["gap"], 0) + built.get('pad', 0) * d + 0.6 * spec.depth)])
    res["wall_child"], res["wall_parent"] = round(float(wc), 2), round(float(wp), 2)
    if wc < 0.85: fails.append("wall_child")
    if wp < 0.85: fails.append("wall_parent")
    if not thr:
        prot = [p for pg in built["pegs"] for p in ring_pts(pg["tip"], ax, side, up, 0.7 * r, -0.05 * d)]
        ok = np.mean([enclosed(p, bvh_parent0) >= 3 for p in prot]); res["tip_inside_parent"] = round(float(ok), 2)
        if ok < 0.85: fails.append("tip_protrudes")
    else: res["tip_inside_parent"] = "through (capped)"
    res["fails"] = fails; res["pass"] = not fails; return res

def order_valid(recs, order):
    """assembly order check: a connection may only happen after every connection it depends_on (e.g. the cap after its axle, the limb after its parts)"""
    pos = {cid: i for i, cid in enumerate(order)}
    return all(d in pos and pos[d] < pos[r["id"]] for r in recs if r["id"] in pos for d in r.get("depends_on", []))

def metadata(cid, parent, child, spec, patch, built, val, part_ids, depends_on, articulated, hole_cut, retaining_cap=None, explode=1.2, kind=None, note=""):
    ax = np.asarray(patch["axis"]); up = built["up"]; far = float(spec.depth + explode)
    return dict(id=cid, parent=parent, child=child, parent_id=part_ids.get(parent), child_id=part_ids.get(child), type=kind or spec.kind, note=note, spec=spec.as_dict(),
                position=[round(float(x), 4) for x in patch["cc"]], orientation=dict(insertion_axis=[round(float(x), 4) for x in ax], key_direction=[round(float(x), 4) for x in up], key=built["key"]),
                insertion_direction=[round(float(x), 4) for x in ax], assembled_transform=[[1, 0, 0, 0], [0, 1, 0, 0], [0, 0, 1, 0], [0, 0, 0, 1]],
                exploded_offset=[round(float(x), 4) for x in (-ax * far)], depends_on=depends_on, articulated=articulated, retaining_cap=retaining_cap,
                placement_source=patch["source"], patch=dict(points=patch["patch_n"], size=round(patch["patch_size"], 3), gap=round(patch["gap"], 4), angle_to_marker=patch.get("angle_to_marker")),
                pegs=built["pegs"], validation=val, hole_cut=hole_cut)


def despike(obj, max_len=1.2, min_angle=25.0, passes=6, protect=()):
    """Remove the shards that cutting leaves on separation boundaries. The analysis runs on a WELDED copy of the mesh (the exported mesh is split at UV seams, which hides
    the real neighbourhood). A vertex is a spike tip when every face around it is a needle (smallest angle < min_angle) and its longest edge is much longer than its shortest;
    it is welded onto its nearest neighbour. Components made only of needle faces are deleted. The result is applied to the ORIGINAL mesh by moving every vertex that shares a
    removed tip's position, so UV seams, normals and the exterior surface are untouched. Returns (tips welded, shard faces deleted)."""
    import bmesh, math
    from mathutils import Vector
    me = obj.data; bm = bmesh.new(); bm.from_mesh(me); bmesh.ops.remove_doubles(bm, verts=bm.verts[:], dist=1e-5)
    lim = math.radians(min_angle); moves = {}; killed = 0
    def needle(f):
        vs = [l.vert.co for l in f.loops]
        return len(vs) == 3 and min((vs[i - 1] - vs[i]).angle(vs[(i + 1) % 3], 3.14) for i in range(3)) < lim
    key = lambda c: (round(c.x, 5), round(c.y, 5), round(c.z, 5))
    for _ in range(passes):
        m2 = {}
        for v in bm.verts:
            if not v.link_faces or len(v.link_faces) > 10 or not all(needle(f) for f in v.link_faces): continue
            if any((v.co - q).length < 0.45 for q in protect): continue
            es = sorted(v.link_edges, key=lambda e: e.calc_length())
            if len(es) < 2 or es[-1].calc_length() > max_len or es[-1].calc_length() < 2.0 * es[0].calc_length(): continue
            m2[v] = es[0].other_vert(v)
        if not m2: break
        used = set(m2.values()); n = 0
        for v, w in m2.items():
            if v in used or w in m2 or not v.is_valid or not w.is_valid: continue
            moves[key(v.co)] = w.co.copy(); bmesh.ops.pointmerge(bm, verts=[v, w], merge_co=w.co.copy()); n += 1
        if n == 0: break
    # needle-only components
    seen = set(); dele = []
    for f in bm.faces:
        if f in seen: continue
        st = [f]; seen.add(f); c = []
        while st:
            x = st.pop(); c.append(x)
            for e in x.edges:
                for g in e.link_faces:
                    if g not in seen: seen.add(g); st.append(g)
        if len(c) <= 60 and all(needle(x) or x.calc_area() < 1e-5 for x in c): dele += c
    dkeys = {tuple(key(l.vert.co) for l in f.loops) for f in dele}
    bm.free()
    # apply to the original (split) mesh
    bm = bmesh.new(); bm.from_mesh(me); n = 0
    for v in bm.verts:
        k = key(v.co)
        if k in moves: v.co = moves[k]; n += 1
    bmesh.ops.dissolve_degenerate(bm, dist=1e-6, edges=bm.edges[:])
    bad = [f for f in bm.faces if f.is_valid and (tuple(key(l.vert.co) for l in f.loops) in dkeys or f.calc_area() < 1e-9)]
    killed = len(bad); bmesh.ops.delete(bm, geom=bad, context="FACES")
    bm.to_mesh(me); bm.free(); me.update(); return n, killed


def trim_and_cap(obj, min_angle=25.0, rounds=3, max_loop=48, protect=()):
    """Clean separation boundary: welds the mesh (per-loop UVs/normals stay), peels needle/degenerate faces that touch an open boundary (the ragged fringe cutting leaves),
    deletes small open shards, then caps every remaining open boundary loop with a flat-shaded face using the single plastic texel. Interior-only: the visible exterior
    is not remeshed. Returns dict(peeled, shards, caps, open_after)."""
    import bmesh, math
    me = obj.data; bm = bmesh.new(); bm.from_mesh(me); bmesh.ops.remove_doubles(bm, verts=bm.verts[:], dist=1e-5)
    lim = math.radians(min_angle)
    def needle(f):
        vs = [l.vert.co for l in f.loops]
        return len(vs) == 3 and (f.calc_area() < 1e-6 or min((vs[i - 1] - vs[i]).angle(vs[(i + 1) % 3], 3.14) for i in range(3)) < lim)
    peeled = 0
    for _ in range(rounds):
        bv = {v for e in bm.edges if e.is_boundary for v in e.verts}
        bad = [f for f in bm.faces if any(v in bv for v in f.verts) and needle(f) and not any((v.co - q).length < 0.45 for v in f.verts for q in protect)]
        if not bad: break
        peeled += len(bad); bmesh.ops.delete(bm, geom=bad, context="FACES")
        bmesh.ops.delete(bm, geom=[v for v in bm.verts if not v.link_faces], context="VERTS")
    seen = set(); shards = 0
    for f in list(bm.faces):
        if not f.is_valid or f in seen: continue
        st = [f]; seen.add(f); c = []
        while st:
            x = st.pop(); c.append(x)
            for e in x.edges:
                for g in e.link_faces:
                    if g not in seen: seen.add(g); st.append(g)
        if len(c) <= 14 and any(e.is_boundary for x in c for e in x.edges):
            xs = [v.co for x in c for v in x.verts]; diag = (Vector(map(max, zip(*xs))) - Vector(map(min, zip(*xs)))).length
            if diag < 0.45 and not any((v.co - q).length < 0.45 for x in c for v in x.verts for q in protect): shards += len(c); bmesh.ops.delete(bm, geom=c, context="FACES")
    bmesh.ops.delete(bm, geom=[v for v in bm.verts if not v.link_faces], context="VERTS")
    be = [e for e in bm.edges if e.is_boundary]; caps = 0
    if be:
        r = bmesh.ops.holes_fill(bm, edges=be, sides=max_loop); new = r["faces"]; caps = len(new)
        uvl = bm.loops.layers.uv.verify()
        for f in new:
            f.smooth = False
            for l in f.loops: l[uvl].uv = PLASTIC
        bmesh.ops.recalc_face_normals(bm, faces=bm.faces[:])
    open_after = sum(1 for e in bm.edges if e.is_boundary)
    bm.to_mesh(me); bm.free(); me.update(); return dict(peeled=peeled, shards=shards, caps=caps, open_after=open_after)


def planar_clip(obj, cp, ax, back=0.02, max_frac=0.18):
    """Mating surface: the child's geometry beyond its contact plane lies inside the parent (hidden). Cut it away on the plane and cap flat with the plastic texel, so the
    part ends in a clean planar face instead of a torn fringe. Refused (returns 0) when it would remove more than max_frac of the part's surface area."""
    import bmesh
    me = obj.data; bm = bmesh.new(); bm.from_mesh(me); bmesh.ops.remove_doubles(bm, verts=bm.verts[:], dist=1e-5)
    ax = Vector(ax).normalized(); co = Vector(cp) - ax * back; tot = sum(f.calc_area() for f in bm.faces)
    outer = sum(f.calc_area() for f in bm.faces if (f.calc_center_median() - co).dot(ax) > 0)
    if tot <= 0 or outer / tot > max_frac or outer / tot < 0.005: bm.free(); return 0.0
    r = bmesh.ops.bisect_plane(bm, geom=bm.verts[:] + bm.edges[:] + bm.faces[:], dist=1e-5, plane_co=co, plane_no=ax, clear_outer=True)
    bmesh.ops.delete(bm, geom=[v for v in bm.verts if not v.link_faces], context="VERTS")
    be = [e for e in bm.edges if e.is_boundary and abs((e.verts[0].co - co).dot(ax)) < 1e-4 and abs((e.verts[1].co - co).dot(ax)) < 1e-4]
    if be:
        uvl = bm.loops.layers.uv.verify(); nb = [l[uvl].uv.copy() for e in be for f in e.link_faces for l in f.loops if l.vert in e.verts]
        cuv = (sorted(u[0] for u in nb)[len(nb) // 2], sorted(u[1] for u in nb)[len(nb) // 2]) if nb else PLASTIC        # cap = colour of the surface it closes (solid same-colour plastic)
        new = bmesh.ops.holes_fill(bm, edges=be, sides=200)["faces"]
        for f in new:
            f.smooth = False
            for l in f.loops: l[uvl].uv = cuv
        bmesh.ops.recalc_face_normals(bm, faces=bm.faces[:])
    bm.to_mesh(me); bm.free(); me.update(); return outer / tot


def cut_fins(obj, thick=0.05, reach=0.55, protect=(), max_frac=0.2):
    """Remove thin fins/wedges left at the far ends of a cut part: a face is a fin when it is a one-sided sheet (the ray behind it hits nothing within `thick`, or hits only
    after a gap) AND lies in the outer `reach` fraction of the part's radius from its centroid, with a protected zone around existing connectors. Holes are capped in plastic.
    Refused if more than max_frac of the surface area would go. Returns the removed area fraction."""
    import bmesh
    from mathutils.bvhtree import BVHTree
    me = obj.data; bm = bmesh.new(); bm.from_mesh(me); bmesh.ops.remove_doubles(bm, verts=bm.verts[:], dist=1e-5)
    if not bm.faces: bm.free(); return 0.0
    tot = sum(f.calc_area() for f in bm.faces); cen = sum((f.calc_center_median() * f.calc_area() for f in bm.faces), Vector()) / tot
    R = max((v.co - cen).length for v in bm.verts); bm.faces.ensure_lookup_table()
    bv = BVHTree.FromBMesh(bm); bad = []
    for f in bm.faces:
        c = f.calc_center_median()
        if (c - cen).length < reach * R: continue
        if any((c - q).length < 0.45 for q in protect): continue
        n = f.normal; o = c - n * 1e-4
        h = bv.ray_cast(o, -n, 4 * thick + 0.5)
        back = h[3] if h[0] is not None else 99.0
        # sheet-like: nothing solid right behind it (a closed body would show the opposite wall only far away, a fin shows its back face very close or never)
        if back < thick or back > 0.9 * R: bad.append(f)
    area = sum(f.calc_area() for f in bad)
    if not bad or area / tot > max_frac: bm.free(); return 0.0
    bmesh.ops.delete(bm, geom=bad, context="FACES"); bmesh.ops.delete(bm, geom=[v for v in bm.verts if not v.link_faces], context="VERTS")
    be = [e for e in bm.edges if e.is_boundary]
    if be:
        new = bmesh.ops.holes_fill(bm, edges=be, sides=64)["faces"]; uvl = bm.loops.layers.uv.verify()
        for f in new:
            f.smooth = False
            for l in f.loops: l[uvl].uv = PLASTIC
        bmesh.ops.recalc_face_normals(bm, faces=bm.faces[:])
    bm.to_mesh(me); bm.free(); me.update(); return area / tot


def drop_floaters(obj, max_faces=24, max_diag=0.3, protect=()):
    """Delete tiny loose fragments (a few faces, small bounding box) that float next to a part: torn shards, not detail. Returns faces removed."""
    import bmesh
    me = obj.data; bm = bmesh.new(); bm.from_mesh(me); bmesh.ops.remove_doubles(bm, verts=bm.verts[:], dist=1e-5); seen = set(); kill = []
    for f in list(bm.faces):
        if f in seen: continue
        st = [f]; seen.add(f); c = []
        while st:
            x = st.pop(); c.append(x)
            for e in x.edges:
                for g in e.link_faces:
                    if g not in seen: seen.add(g); st.append(g)
        if len(c) > max_faces or len(c) == len(bm.faces): continue
        xs = [v.co for x in c for v in x.verts]; diag = (Vector(map(max, zip(*xs))) - Vector(map(min, zip(*xs)))).length
        if diag < max_diag and not any((v.co - q).length < 0.45 for x in c for v in x.verts for q in protect): kill += c
    if kill: bmesh.ops.delete(bm, geom=kill, context="FACES"); bmesh.ops.delete(bm, geom=[v for v in bm.verts if not v.link_faces], context="VERTS")
    n = len(kill); bm.to_mesh(me); bm.free(); me.update(); return n


def solidify(obj, small_frac=0.45, max_loop=400):
    """Torn part -> solid hard-plastic piece: keep the large shells, drop loose fragments (smaller than small_frac of the biggest shell), then close every open boundary loop with a flat
    cap that takes the colour of the surface next to it. Exterior faces of the kept shells are untouched. Returns (faces dropped, caps added, open edges left)."""
    import bmesh
    me = obj.data; bm = bmesh.new(); bm.from_mesh(me); bmesh.ops.remove_doubles(bm, verts=bm.verts[:], dist=1e-5); seen = set(); comps = []
    for f in list(bm.faces):
        if f in seen: continue
        st = [f]; seen.add(f); c = []
        while st:
            x = st.pop(); c.append(x)
            for e in x.edges:
                for g in e.link_faces:
                    if g not in seen: seen.add(g); st.append(g)
        comps.append(c)
    big = max(len(c) for c in comps); kill = [f for c in comps if len(c) < small_frac * big for f in c]
    if kill: bmesh.ops.delete(bm, geom=kill, context="FACES"); bmesh.ops.delete(bm, geom=[v for v in bm.verts if not v.link_faces], context="VERTS")
    be = [e for e in bm.edges if e.is_boundary]; caps = 0
    if be:
        uvl = bm.loops.layers.uv.verify(); nb = [l[uvl].uv.copy() for e in be for f in e.link_faces for l in f.loops if l.vert in e.verts]
        cuv = (sorted(u[0] for u in nb)[len(nb) // 2], sorted(u[1] for u in nb)[len(nb) // 2])
        new = bmesh.ops.holes_fill(bm, edges=be, sides=max_loop)["faces"]; caps = len(new)
        for f in new:
            f.smooth = False
            for l in f.loops: l[uvl].uv = cuv
        bmesh.ops.recalc_face_normals(bm, faces=bm.faces[:])
    left = sum(1 for e in bm.edges if e.is_boundary); n = len(kill); bm.to_mesh(me); bm.free(); me.update(); return n, caps, left


def hull_solid(obj, small_frac=0.45):
    """Shredded shell -> clean solid: keep the biggest shell(s) and replace the torn mesh by its convex hull (a solid hard-plastic piece). Each hull vertex keeps the UV of the original
    vertex it came from, so the colour follows the original texture. Only for parts that are visibly shredded (owner-approved)."""
    import bmesh
    me = obj.data; bm = bmesh.new(); bm.from_mesh(me); uvl = bm.loops.layers.uv.verify(); key = lambda c: (round(c.x, 5), round(c.y, 5), round(c.z, 5))
    bmesh.ops.remove_doubles(bm, verts=bm.verts[:], dist=1e-5); seen = set(); comps = []
    for f in list(bm.faces):
        if f in seen: continue
        st = [f]; seen.add(f); c = []
        while st:
            x = st.pop(); c.append(x)
            for e in x.edges:
                for g in e.link_faces:
                    if g not in seen: seen.add(g); st.append(g)
        comps.append(c)
    big = max(len(c) for c in comps); keep = [f for c in comps if len(c) >= small_frac * big for f in c]
    uvmap = {}
    for f in keep:
        for l in f.loops: uvmap.setdefault(key(l.vert.co), l[uvl].uv.copy())
    kverts = list({v for f in keep for v in f.verts}); drop = [f for f in bm.faces if f not in set(keep)]
    bmesh.ops.delete(bm, geom=bm.faces[:], context="FACES_ONLY"); r = bmesh.ops.convex_hull(bm, input=kverts)
    bmesh.ops.delete(bm, geom=[g for g in r["geom_interior"] + r["geom_unused"] if getattr(g, "is_valid", True)], context="VERTS" if False else "FACES_KEEP_BOUNDARY")
    hull = [g for g in r["geom"] if isinstance(g, bmesh.types.BMFace)]
    px = ALBEDO_PX; h_, w_ = px.shape[:2]; best = None
    for u in uvmap.values():       # one flat colour for the whole piece: the most saturated texel the original shell used (the claw colour), not a stripe of the atlas
        c_ = px[min(h_ - 1, max(0, int(u[1] * h_))), min(w_ - 1, max(0, int(u[0] * w_)))]; s_ = (c_.max() - c_.min()) * c_.max()
        if best is None or s_ > best[0]: best = (s_, (u[0], u[1]))
    for f in hull:
        f.smooth = False
        for l in f.loops: l[uvl].uv = best[1]
    bmesh.ops.delete(bm, geom=[v for v in bm.verts if not v.link_faces], context="VERTS"); bmesh.ops.recalc_face_normals(bm, faces=bm.faces[:])
    n = len(bm.faces); bm.to_mesh(me); bm.free(); me.update(); return n
