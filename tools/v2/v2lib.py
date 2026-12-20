"""Shared helpers for the V2 leg parts (Blender 5.x python). Reads source/meshy/rhino.glb only."""
import bpy, bmesh, os, math, json
import numpy as np
from mathutils import Vector, Matrix
from mathutils.bvhtree import BVHTree
REPO = os.path.abspath(os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", ".."))
MASTER = os.path.join(REPO, "source", "meshy", "rhino.glb")

def load_master():
    bpy.ops.wm.read_factory_settings(use_empty=True)
    bpy.ops.import_scene.gltf(filepath=MASTER)
    o = [x for x in bpy.context.scene.objects if x.type == 'MESH'][0]
    return o

def islands(o):
    """face index lists of position-welded shells, biggest first"""
    me = o.data
    key = lambda v: (round(v.co.x*1e4), round(v.co.y*1e4), round(v.co.z*1e4))
    par = {}
    def f(a):
        while par.setdefault(a, a) != a:
            par[a] = par[par[a]]; a = par[a]
        return a
    for p in me.polygons:
        ks = [key(me.vertices[i]) for i in p.vertices]
        for k in ks[1:]: par[f(k)] = f(ks[0])
    g = {}
    for p in me.polygons:
        g.setdefault(f(key(me.vertices[p.vertices[0]])), []).append(p.index)
    return sorted(g.values(), key=len, reverse=True)

def face_color(o, fi, img_px):
    me = o.data; uv = me.uv_layers[0].data; H, W = img_px.shape[:2]
    p = me.polygons[fi]; u = np.mean([uv[l].uv for l in p.loop_indices], axis=0)
    return img_px[min(H-1, int(u[1]*H)), min(W-1, int(u[0]*W)), :3]

def texture_px():
    img = bpy.data.images[0]; W, H = img.size
    return np.array(img.pixels[:]).reshape(H, W, 4)

def extract(o, face_ids, name):
    """copy faces (with UVs) of master o into a new object; custom normals dropped, smooth-by-angle shading set later"""
    me = bpy.data.meshes.new(name)
    bm = bmesh.new(); bm.from_mesh(o.data); bm.faces.ensure_lookup_table()
    keep = set(face_ids)
    bmesh.ops.delete(bm, geom=[f for f in bm.faces if f.index not in keep], context="FACES")
    for v in [v for v in bm.verts if not v.link_faces]: bm.verts.remove(v)
    bmesh.ops.remove_doubles(bm, verts=bm.verts[:], dist=1e-6)   # glTF splits verts at UV seams; weld (UVs live in loops, kept)
    bm.to_mesh(me); bm.free()
    ob = bpy.data.objects.new(name, me); bpy.context.scene.collection.objects.link(ob)
    for m in o.data.materials: me.materials.append(m)
    return ob

def set_shading(bm, angle_deg=38):
    for f in bm.faces: f.smooth = True
    for e in bm.edges:
        if len(e.link_faces) == 2 and e.calc_face_angle(0) > math.radians(angle_deg): e.smooth = False
        else: e.smooth = True

def flat_uv(o, face_ids, px, cmin_dist=None):
    """UV of the flattest texel patch among given faces of master o (7x7 texels, lowest variance); used for new plastic surfaces"""
    me = o.data; uv = me.uv_layers[0].data; H, W = px.shape[:2]
    best = None
    for fi in face_ids:
        p = me.polygons[fi]
        u = np.mean([uv[l].uv for l in p.loop_indices], axis=0)
        x, y = int(u[0]*W), int(u[1]*H)
        if x < 4 or y < 4 or x > W-5 or y > H-5: continue
        blk = px[y-3:y+4, x-3:x+4, :3]
        s = blk.reshape(-1, 3).std(0).sum()
        if best is None or s < best[0]: best = (s, (float(u[0]), float(u[1])), blk.reshape(-1,3).mean(0))
    return best[1], best[2]

def set_uv(bm, faces, uvco):
    lay = bm.loops.layers.uv.active
    for f in faces:
        for l in f.loops: l[lay].uv = uvco

def solidify_open_shell(ob, thickness, rim_bevel=None):
    """Even-thickness inward solidify of an open shell with outward normals. Inner shell -> material slot index 1, rim -> 2 (returns object)"""
    ob.data.materials.append(ob.data.materials[0]); ob.data.materials.append(ob.data.materials[0])
    md = ob.modifiers.new("sol", "SOLIDIFY"); md.thickness = thickness; md.offset = -1; md.use_even_offset = True
    md.use_rim = True; md.material_offset = 1; md.material_offset_rim = 2; md.nonmanifold_thickness_mode = 'EVEN'
    md.nonmanifold_boundary_mode = 'FLAT'
    bpy.context.view_layer.objects.active = ob; ob.select_set(True)
    bpy.ops.object.modifier_apply(modifier="sol")
    return ob

def boolean(ob, other, op="UNION", delete_other=True, solver="EXACT"):
    md = ob.modifiers.new("bool", "BOOLEAN"); md.object = other; md.operation = op; md.solver = solver
    bpy.context.view_layer.objects.active = ob; ob.select_set(True)
    bpy.ops.object.modifier_apply(modifier="bool")
    if delete_other: bpy.data.objects.remove(other, do_unlink=True)

def cylinder(name, p0, p1, r, seg=24, cap=True):
    p0 = Vector(p0); p1 = Vector(p1); d = p1 - p0
    bm = bmesh.new()
    bmesh.ops.create_cone(bm, cap_ends=cap, cap_tris=False, segments=seg, radius1=r, radius2=r, depth=d.length)
    me = bpy.data.meshes.new(name); bm.to_mesh(me); bm.free()
    ob = bpy.data.objects.new(name, me); bpy.context.scene.collection.objects.link(ob)
    ob.rotation_euler = d.to_track_quat('Z', 'Y').to_euler(); ob.location = (p0 + p1) / 2
    bpy.context.view_layer.update(); me.transform(ob.matrix_world); ob.location = (0,0,0); ob.rotation_euler = (0,0,0)
    return ob

def box(name, c, size, rot=None):
    bm = bmesh.new(); bmesh.ops.create_cube(bm, size=1.0)
    me = bpy.data.meshes.new(name); bm.to_mesh(me); bm.free()
    ob = bpy.data.objects.new(name, me); bpy.context.scene.collection.objects.link(ob)
    me.transform(Matrix.Diagonal((size[0], size[1], size[2], 1)))
    if rot is not None: me.transform(rot.to_4x4())
    me.transform(Matrix.Translation(c)); return ob

# ---------------- quality checks ----------------
def qc(ob, label=""):
    bm = bmesh.new(); bm.from_mesh(ob.data); bm.edges.ensure_lookup_table(); bm.faces.ensure_lookup_table()
    r = {}
    r["verts"], r["faces"] = len(bm.verts), len(bm.faces)
    r["non_manifold_edges"] = sum(1 for e in bm.edges if not e.is_manifold and not e.is_boundary)
    r["open_boundary_edges"] = sum(1 for e in bm.edges if e.is_boundary)
    r["loose_verts_edges"] = sum(1 for v in bm.verts if not v.link_edges) + sum(1 for e in bm.edges if not e.link_faces)
    r["zero_area_faces"] = sum(1 for f in bm.faces if f.calc_area() < 1e-9)
    # components
    seen = set(); comps = 0
    for v in bm.verts:
        if v.index in seen: continue
        comps += 1; st = [v]; seen.add(v.index)
        while st:
            a = st.pop()
            for e in a.link_edges:
                b = e.other_vert(a)
                if b.index not in seen: seen.add(b.index); st.append(b)
    r["components"] = comps
    # signed volume (negative => flipped normals)
    vol = 0.0
    for f in bm.faces:
        vs = [v.co for v in f.verts]
        for i in range(1, len(vs)-1): vol += vs[0].dot(vs[i].cross(vs[i+1])) / 6.0
    r["signed_volume"] = round(vol, 6)
    r["flipped_normals"] = vol < 0
    # self intersections (triangulated, skipping neighbours)
    tm = bmesh.new(); tm.from_mesh(ob.data); bmesh.ops.triangulate(tm, faces=tm.faces[:])
    tm.faces.ensure_lookup_table()
    t = BVHTree.FromBMesh(tm, epsilon=1e-7); pairs = t.overlap(t)
    n = 0
    for a, b in pairs:
        if a >= b: continue
        va = {v.index for v in tm.faces[a].verts}; vb = {v.index for v in tm.faces[b].verts}
        if va & vb: continue
        n += 1
    r["self_intersecting_tri_pairs"] = n
    # unfinished sharp edges: >60deg dihedral edges (hard corners without bevel)
    r["hard_edges_gt60"] = sum(1 for e in bm.edges if len(e.link_faces) == 2 and e.calc_face_angle(0) > math.radians(60))
    # UV stretch
    lay = bm.loops.layers.uv.active; dens = []
    for f in (bm.faces if lay is not None else []):
        a3 = f.calc_area()
        if a3 < 1e-9: continue
        uvs = [l[lay].uv for l in f.loops]; a2 = 0
        for i in range(1, len(uvs)-1):
            a2 += abs((uvs[i]-uvs[0]).cross(uvs[i+1]-uvs[0])) / 2
        dens.append(a2 / a3)
    dens = np.array(dens); med = np.median(dens[dens > 1e-9]) if (dens > 1e-9).any() else 1
    # faces whose UV area is ~0 are flat-colour faces (intended: one texel); report real stretch only among textured faces
    flat = dens < med / 200
    tex = dens[~flat]
    r["uv_flat_colour_faces"] = int(flat.sum())
    r["uv_stretch_faces_gt4x"] = int(((tex > 4*np.median(tex)) | (tex < np.median(tex)/4)).sum()) if len(tex) else 0
    bm.free(); tm.free()
    r["label"] = label
    return r

def interference(a, b, tol=0.0):
    """number of overlapping triangle pairs between two objects + sampled inside-volume fraction"""
    def tbvh(ob):
        bm = bmesh.new(); bm.from_mesh(ob.data); bmesh.ops.triangulate(bm, faces=bm.faces[:])
        t = BVHTree.FromBMesh(bm, epsilon=1e-7); bm.free(); return t
    return len(tbvh(a).overlap(tbvh(b)))

def finish(ob, angle=38):
    bm = bmesh.new(); bm.from_mesh(ob.data); set_shading(bm, angle); bm.to_mesh(ob.data); bm.free()

# ---------------- hollowing by boolean (robust against fine surface detail) ----------------
def close_back(bm, cut_y, back_y, plane_dir=(0, 1, 0), flat_uv_co=None):
    """cut a closed shell with the plane y=cut_y (keep y>cut_y), extrude the open loop straight back to back_y and cap it flat.
    Returns the list of new faces (skirt+cap)."""
    bmesh.ops.bisect_plane(bm, geom=bm.verts[:] + bm.edges[:] + bm.faces[:], plane_co=(0, cut_y, 0), plane_no=plane_dir, clear_inner=True)
    for v in [v for v in bm.verts if not v.link_faces]: bm.verts.remove(v)
    before = set(f.index for f in bm.faces); bm.faces.ensure_lookup_table()
    old = set(bm.faces[:])
    bnd = [e for e in bm.edges if e.is_boundary]
    r = bmesh.ops.extrude_edge_only(bm, edges=bnd)
    for v in [g for g in r["geom"] if isinstance(g, bmesh.types.BMVert)]: v.co.y = back_y
    bnd2 = [e for e in bm.edges if e.is_boundary]
    bmesh.ops.holes_fill(bm, edges=bnd2, sides=0)
    new = [f for f in bm.faces if f not in old]
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces[:])
    if flat_uv_co is not None: set_uv(bm, new, flat_uv_co)
    return new

def shrink_proxy(ob, wall, decimate=0.2):
    """closed solid -> simplified, inward-displaced copy (the cavity)"""
    bm = bmesh.new(); bm.from_mesh(ob.data); bmesh.ops.triangulate(bm, faces=bm.faces[:])
    me = bpy.data.meshes.new("cav"); bm.to_mesh(me); bm.free()
    cv = bpy.data.objects.new("cav", me); bpy.context.scene.collection.objects.link(cv)
    bpy.context.view_layer.objects.active = cv; cv.select_set(True)
    if decimate < 1.0:
        md = cv.modifiers.new("dec", "DECIMATE"); md.ratio = decimate; bpy.ops.object.modifier_apply(modifier="dec")
    md = cv.modifiers.new("disp", "DISPLACE"); md.direction = 'NORMAL'; md.strength = -wall; md.mid_level = 0.0
    bpy.ops.object.modifier_apply(modifier="disp")
    return cv

def mark_new_surfaces(ob, ref_ob, uvco, tol=2e-5):
    """after a boolean: faces not lying on the reference surface (ref_ob) get a flat-colour UV (interior surfaces)."""
    tm = bmesh.new(); tm.from_mesh(ref_ob.data); bmesh.ops.triangulate(tm, faces=tm.faces[:])
    t = BVHTree.FromBMesh(tm); tm.free()
    bm = bmesh.new(); bm.from_mesh(ob.data); bm.faces.ensure_lookup_table()
    new = []
    for f in bm.faces:
        # all vertices near ref surface => exterior/original face
        def d(p):
            h = t.find_nearest(p); return 1.0 if h[0] is None else h[3]
        if all(d(v.co) < tol for v in f.verts) and d(f.calc_center_median()) < tol: continue
        new.append(f)
    set_uv(bm, new, uvco)
    lay = bm.loops.layers.uv.active
    for f in bm.faces:       # faces without a UV (from added primitives) that lie on the reference plane: flat colour as well
        if all(abs(l[lay].uv.x) < 1e-9 and abs(l[lay].uv.y) < 1e-9 for l in f.loops): set_uv(bm, [f], uvco); new.append(f)
    bm.to_mesh(ob.data); bm.free()
    return len(new)

def peg(name, base, direction, r, length, chamfer=0.0025, seg=24):
    """round peg: shaft from base along direction, chamfered tip. Closed mesh."""
    base = Vector(base); d = Vector(direction).normalized()
    q = d.to_track_quat('Z', 'Y'); rings = [(0.0, r), (length - chamfer, r), (length, r*0.78)]
    bm = bmesh.new(); prev = None; vr = []
    for z, rad in rings:
        ring = [bm.verts.new(base + q @ Vector((math.cos(2*math.pi*i/seg)*rad, math.sin(2*math.pi*i/seg)*rad, z))) for i in range(seg)]
        vr.append(ring)
    for a, b in zip(vr[:-1], vr[1:]):
        for i in range(seg): bm.faces.new([a[i], a[(i+1) % seg], b[(i+1) % seg], b[i]])
    bm.faces.new(vr[0][::-1]); bm.faces.new(vr[-1])
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces[:])
    me = bpy.data.meshes.new(name); bm.to_mesh(me); bm.free()
    ob = bpy.data.objects.new(name, me); bpy.context.scene.collection.objects.link(ob); return ob

def bevel_edges(ob, where, width=0.0012, min_angle=40, segments=1):
    """bevel hard edges for which where(edge_midpoint) is true"""
    bm = bmesh.new(); bm.from_mesh(ob.data); bm.edges.ensure_lookup_table()
    es = [e for e in bm.edges if len(e.link_faces) == 2 and e.calc_face_angle(0) > math.radians(min_angle) and where((e.verts[0].co + e.verts[1].co)/2)]
    bmesh.ops.bevel(bm, geom=es, offset=width, segments=segments, affect='EDGES', profile=0.5)
    bm.to_mesh(ob.data); bm.free(); return len(es)


def cleanup(ob, dist=1e-7):
    bm = bmesh.new(); bm.from_mesh(ob.data)
    bmesh.ops.dissolve_degenerate(bm, edges=bm.edges[:], dist=dist)
    for _ in range(4):
        zs = [f for f in bm.faces if f.calc_area() < 1e-9]
        if not zs: break
        es = [min(f.edges, key=lambda e: e.calc_length()) for f in zs]
        bmesh.ops.collapse(bm, edges=list({e for e in es if e.is_valid}))
        bm.faces.ensure_lookup_table()
    for v in [v for v in bm.verts if not v.link_faces]: bm.verts.remove(v)
    bm.to_mesh(ob.data); bm.free()

# ---------------- procedural sweep + UV transfer (used by the thigh band) ----------------
def sweep_bar(name, spine, thick, ycenter, ywidth, chamfer, extra_start=0.0, end_trim=0.0):
    """Closed bar swept along a polyline in the XZ plane (mitred joints). Section = chamfered rectangle (thickness x ywidth).
    extra_start extends the first segment backwards (used to build the cavity cutter that opens that end)."""
    P = [Vector((p[0], p[1])) for p in spine]
    th = list(thick)
    if end_trim:
        d1 = (P[-1]-P[-2]).normalized(); P[-1] = P[-1]-d1*end_trim
    if extra_start:
        d0 = (P[1]-P[0]).normalized(); P.insert(0, P[0]-d0*extra_start); th.insert(0, th[0])
    n = len(P); dirs = [(P[i+1]-P[i]).normalized() for i in range(n-1)]
    outn = [Vector((d.y, -d.x)) for d in dirs]
    bm = bmesh.new(); rings = []
    for i in range(n):
        if i == 0: ni = outn[0]
        elif i == n-1: ni = outn[-1]
        else: ni = (outn[i-1]+outn[i]).normalized()
        k = outn[min(i, n-2)] if i in (0,) else (outn[i-1] if i == n-1 else outn[i])
        s = 1.0/max(0.3, ni.dot(outn[i-1] if i > 0 else outn[0]))
        a = th[i]/2*s; b = ywidth/2; c = chamfer
        sec = [(a-c*s, -b), (a, -b+c), (a, b-c), (a-c*s, b), (-a+c*s, b), (-a, b-c), (-a, -b+c), (-a+c*s, -b)]
        ring = [bm.verts.new((P[i].x + ni.x*u, ycenter+v, P[i].y + ni.y*u)) for (u, v) in sec]
        rings.append(ring)
    m = len(rings[0])
    for r0, r1 in zip(rings[:-1], rings[1:]):
        for j in range(m): bm.faces.new([r0[j], r0[(j+1) % m], r1[(j+1) % m], r1[j]])
    bm.faces.new(rings[0][::-1]); bm.faces.new(rings[-1])
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces[:])
    me = bpy.data.meshes.new(name); bm.to_mesh(me); bm.free()
    ob = bpy.data.objects.new(name, me); bpy.context.scene.collection.objects.link(ob); return ob

def transfer_uv(target, src_ob, only_faces_on=None, max_dist=0.005, min_dot=0.5, flat_uv_co=(0.0, 0.0), max_uv_spread=0.03, skip_axis_y=None):
    """interpolate UVs of src_ob (triangulated BVH) onto target loops. Faces whose centre is farther than max_dist from src,
    or whose normal disagrees (dot<min_dot), get flat_uv_co. only_faces_on: if given (ref object) only faces lying on it are transferred."""
    sm = bmesh.new(); sm.from_mesh(src_ob.data); tris = bmesh.ops.triangulate(sm, faces=sm.faces[:]); sm.faces.ensure_lookup_table()
    suv = sm.loops.layers.uv.active; t = BVHTree.FromBMesh(sm)
    ref = None
    if only_faces_on is not None:
        rm = bmesh.new(); rm.from_mesh(only_faces_on.data); bmesh.ops.triangulate(rm, faces=rm.faces[:]); ref = BVHTree.FromBMesh(rm); rm.free()
    bm = bmesh.new(); bm.from_mesh(target.data)
    lay = bm.loops.layers.uv.verify()
    from mathutils.geometry import intersect_point_tri
    nt = 0; nf = 0
    for f in bm.faces:
        use = skip_axis_y is None or abs(f.normal.y) < skip_axis_y
        if use and ref is not None:
            def d(p):
                h = ref.find_nearest(p); return 1.0 if h[0] is None else h[3]
            use = all(d(v.co) < 2e-5 for v in f.verts) and d(f.calc_center_median()) < 2e-5
        hit = t.find_nearest(f.calc_center_median())
        if use and hit[0] is not None and hit[3] < max_dist and hit[1].dot(f.normal) > min_dot:
            nt += 1
            for l in f.loops:
                h = t.find_nearest(l.vert.co)
                tri = sm.faces[h[2]]; ls = list(tri.loops); vs = [x.vert.co for x in ls]
                p = h[0]
                # barycentric
                v0, v1, v2 = vs; e1 = v1-v0; e2 = v2-v0; q = p-v0
                d11 = e1.dot(e1); d12 = e1.dot(e2); d22 = e2.dot(e2); dq1 = q.dot(e1); dq2 = q.dot(e2)
                den = d11*d22-d12*d12
                if abs(den) < 1e-18: l[lay].uv = ls[0][suv].uv; continue
                b1 = (d22*dq1-d12*dq2)/den; b2 = (d11*dq2-d12*dq1)/den; b0 = 1-b1-b2
                l[lay].uv = ls[0][suv].uv*b0 + ls[1][suv].uv*b1 + ls[2][suv].uv*b2
            us = [l[lay].uv.copy() for l in f.loops]
            if max(max(u[0] for u in us)-min(u[0] for u in us), max(u[1] for u in us)-min(u[1] for u in us)) > max_uv_spread:
                nt -= 1; nf += 1               # corners landed in different UV islands -> would smear: use flat colour instead
                for l in f.loops: l[lay].uv = flat_uv_co
        else:
            nf += 1
            for l in f.loops: l[lay].uv = flat_uv_co
    bm.to_mesh(target.data); bm.free(); sm.free()
    return nt, nf

def _rings(bm, P, th, ycenter, ywidth, chamfer):
    n = len(P); dirs = [(P[i+1]-P[i]).normalized() for i in range(n-1)]
    outn = [Vector((d.y, -d.x)) for d in dirs]; rings = []
    for i in range(n):
        if i == 0: ni = outn[0]
        elif i == n-1: ni = outn[-1]
        else: ni = (outn[i-1]+outn[i]).normalized()
        s = 1.0/max(0.3, ni.dot(outn[i-1] if i > 0 else outn[0]))
        a = th[i]/2*s; b = ywidth/2; c = chamfer
        sec = [(a-c*s, -b), (a, -b+c), (a, b-c), (a-c*s, b), (-a+c*s, b), (-a, b-c), (-a, -b+c), (-a+c*s, -b)]
        rings.append([bm.verts.new((P[i].x + ni.x*u, ycenter+v, P[i].y + ni.y*u)) for (u, v) in sec])
    return rings

def sweep_shell(name, spine, thick, ycenter, ywidth, chamfer, wall):
    """Hollow bar swept along an XZ polyline: outer skin + inner skin (uniform wall), open at the FIRST spine point (rim joins the skins),
    closed at the last. Built directly (no boolean) so the wall is exactly uniform. Returns (obj, outer_only_obj)."""
    P = [Vector((p[0], p[1])) for p in spine]
    P_in = list(P); d1 = (P[-1]-P[-2]).normalized(); P_in[-1] = P[-1] - d1*wall
    bm = bmesh.new()
    ro = _rings(bm, P, list(thick), ycenter, ywidth, chamfer)
    ri = _rings(bm, P_in, [t-2*wall for t in thick], ycenter, ywidth-2*wall, max(chamfer-wall*0.4, 0.002))
    m = 8
    for r0, r1 in zip(ro[:-1], ro[1:]):
        for j in range(m): bm.faces.new([r0[j], r0[(j+1) % m], r1[(j+1) % m], r1[j]])
    for r0, r1 in zip(ri[:-1], ri[1:]):
        for j in range(m): bm.faces.new([r1[j], r1[(j+1) % m], r0[(j+1) % m], r0[j]])       # flipped (cavity faces inward)
    bm.faces.new(ro[-1]); bm.faces.new(ri[-1][::-1])                                       # closed top end (outer cap + inner cap)
    for j in range(m): bm.faces.new([ro[0][(j+1) % m], ro[0][j], ri[0][j], ri[0][(j+1) % m]])  # rim at the open start
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces[:])
    me = bpy.data.meshes.new(name); bm.to_mesh(me); bm.free()
    ob = bpy.data.objects.new(name, me); bpy.context.scene.collection.objects.link(ob)
    # outer reference solid (for UV transfer / interference)
    bm2 = bmesh.new(); r2 = _rings(bm2, P, list(thick), ycenter, ywidth, chamfer)
    for r0, r1 in zip(r2[:-1], r2[1:]):
        for j in range(m): bm2.faces.new([r0[j], r0[(j+1) % m], r1[(j+1) % m], r1[j]])
    bm2.faces.new(r2[0][::-1]); bm2.faces.new(r2[-1]); bmesh.ops.recalc_face_normals(bm2, faces=bm2.faces[:])
    me2 = bpy.data.meshes.new(name+"_outer"); bm2.to_mesh(me2); bm2.free()
    ob2 = bpy.data.objects.new(name+"_outer", me2); bpy.context.scene.collection.objects.link(ob2)
    return ob, ob2


def prism(name, center, a, b, length, chamfer=0.003):
    """chamfered rectangular prism, local Z = long axis; a along X, b along Y"""
    cx, cy, cz = center; hl = length/2; c = chamfer
    sec = [(a/2-c, -b/2), (a/2, -b/2+c), (a/2, b/2-c), (a/2-c, b/2), (-a/2+c, b/2), (-a/2, b/2-c), (-a/2, -b/2+c), (-a/2+c, -b/2)]
    bm = bmesh.new()
    r0 = [bm.verts.new((cx+u, cy+v, cz-hl)) for u, v in sec]; r1 = [bm.verts.new((cx+u, cy+v, cz+hl)) for u, v in sec]
    for j in range(8): bm.faces.new([r0[j], r0[(j+1) % 8], r1[(j+1) % 8], r1[j]])
    bm.faces.new(r0[::-1]); bm.faces.new(r1); bmesh.ops.recalc_face_normals(bm, faces=bm.faces[:])
    me = bpy.data.meshes.new(name); bm.to_mesh(me); bm.free()
    ob = bpy.data.objects.new(name, me); bpy.context.scene.collection.objects.link(ob); return ob


def bake_texture(target, src, ref, fill_rgb, size=1024, path=None, tol=3e-5, extrusion=0.012, max_ray=0.03):
    """Give a manufactured part its own small albedo by baking the original surface (src, with the master material) onto it.
    Exterior faces (lying on ref) get a box-mapped UV atlas (6 tiles); all other faces map to one flat-colour patch in the corner.
    Cycles 'selected to active' diffuse-colour bake; misses keep the fill colour."""
    me = target.data
    bm = bmesh.new(); bm.from_mesh(me)
    rb = bmesh.new(); rb.from_mesh(ref.data); bmesh.ops.triangulate(rb, faces=rb.faces[:]); rt = BVHTree.FromBMesh(rb)
    uvl = bm.loops.layers.uv.verify()
    def on_ref(f):
        return all((rt.find_nearest(v.co)[3] or 0.0) < tol for v in f.verts)
    ext = [f for f in bm.faces if on_ref(f)]
    xs = [v.co for f in ext for v in f.verts]
    mn = Vector((min(c.x for c in xs), min(c.y for c in xs), min(c.z for c in xs))); mx = Vector((max(c.x for c in xs), max(c.y for c in xs), max(c.z for c in xs)))
    ext_set = set(ext)
    def tile(f):
        n = f.normal; a = max(range(3), key=lambda i: abs(n[i])); return a*2 + (0 if n[a] >= 0 else 1)
    def proj(co, a):
        i, j = [(1, 2), (0, 2), (0, 1)][a]            # x-normal -> (y,z); y-normal -> (x,z); z-normal -> (x,y)
        return (co[i]-mn[i])/max(mx[i]-mn[i], 1e-9), (co[j]-mn[j])/max(mx[j]-mn[j], 1e-9)
    for f in bm.faces:
        if f in ext_set:
            t = tile(f); a = t//2; col, row = t % 3, t//3
            for l in f.loops:
                u, v = proj(l.vert.co, a)
                l[uvl].uv = ((col + 0.03 + 0.94*u)/3*0.94, (row + 0.03 + 0.94*v)/2*0.94)
        else:
            for l in f.loops: l[uvl].uv = (0.97, 0.97)
    bm.to_mesh(me); bm.free()
    img = bpy.data.images.new(target.name + "_albedo", size, size)
    px_ = np.empty((size, size, 4), np.float32); px_[..., :3] = np.array(fill_rgb)[:3]; px_[..., 3] = 1; img.pixels = px_.ravel()
    mat = bpy.data.materials.new(target.name + "_mat"); mat.use_nodes = True
    nt = mat.node_tree; tex = nt.nodes.new("ShaderNodeTexImage"); tex.image = img
    nt.links.new(tex.outputs["Color"], nt.nodes["Principled BSDF"].inputs["Base Color"])
    nt.nodes["Principled BSDF"].inputs["Roughness"].default_value = 0.6
    me.materials.clear(); me.materials.append(mat)
    nt.nodes.active = tex
    sc = bpy.context.scene; sc.render.engine = "CYCLES"; sc.cycles.device = "CPU"; sc.cycles.samples = 1
    sc.render.bake.use_selected_to_active = True; sc.render.bake.cage_extrusion = extrusion; sc.render.bake.max_ray_distance = max_ray
    sc.render.bake.margin = 6; sc.render.bake.use_clear = False
    sc.render.bake.use_pass_direct = False; sc.render.bake.use_pass_indirect = False; sc.render.bake.use_pass_color = True
    for ob in bpy.context.scene.objects: ob.select_set(False)
    src.select_set(True); target.select_set(True); bpy.context.view_layer.objects.active = target
    bpy.ops.object.bake(type='DIFFUSE')
    # flat-colour corner patch for interior / cut faces
    q = np.array(img.pixels[:]).reshape(size, size, 4)
    k = int(size*0.94) + 2
    q[k:, k:, :3] = np.array(fill_rgb)[:3]; img.pixels = q.ravel()
    if path: img.filepath_raw = path; img.file_format = "PNG"; img.save()
    img.pack()
    return len(ext)


def flat_plane_faces(ob, y, uvco, tol=1e-5):
    """flat-colour every face whose vertices all lie on the plane Y=y (open-back rims coincide with the reference cap, so mark_new_surfaces keeps their garbage UVs)"""
    bm = bmesh.new(); bm.from_mesh(ob.data); fs = [f for f in bm.faces if all(abs(v.co.y - y) < tol for v in f.verts)]
    set_uv(bm, fs, uvco); bm.to_mesh(ob.data); bm.free(); return len(fs)
