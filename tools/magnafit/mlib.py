"""MagnaFit shared helpers (Blender 5.x python). Generic: takes the master path, no model-specific data."""
import bpy, bmesh, os, json, math
import numpy as np
from mathutils import Vector

REPO = os.path.abspath(os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", ".."))

def load_master(name):
    bpy.ops.wm.read_factory_settings(use_empty=True)
    bpy.ops.import_scene.gltf(filepath=os.path.join(REPO, "source", "meshy", name + ".glb"))
    objs = [x for x in bpy.context.scene.objects if x.type == 'MESH']
    o = objs[0]
    if len(objs) > 1:
        bpy.ops.object.select_all(action='DESELECT')
        for x in objs: x.select_set(True)
        bpy.context.view_layer.objects.active = o
        bpy.ops.object.join()
    o.data.transform(o.matrix_world); o.matrix_world.identity()
    return o

def texture_px(o):
    for m in o.data.materials:
        for n in m.node_tree.nodes:
            if n.type == 'TEX_IMAGE' and n.image:
                im = n.image; w, h = im.size
                return np.array(im.pixels[:], dtype=np.float32).reshape(h, w, -1), w, h
    return None, 0, 0

def welded_islands(o, tol=1e4):
    me = o.data
    key = lambda v: (round(v.co.x*tol), round(v.co.y*tol), round(v.co.z*tol))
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

def island_stats(o, faces, px=None, w=0, h=0):
    me = o.data
    uv = me.uv_layers.active.data
    vs = set(); fs = set(faces)
    ec = {}
    area = 0.0; vol = 0.0; cen = Vector(); cols = []
    key = lambda v: (round(v.co.x*1e4), round(v.co.y*1e4), round(v.co.z*1e4))
    for fi in faces:
        p = me.polygons[fi]
        ks = [key(me.vertices[i]) for i in p.vertices]
        for i in range(len(ks)):
            e = tuple(sorted((ks[i], ks[(i+1) % len(ks)]))); ec[e] = ec.get(e, 0) + 1
        area += p.area; cen += p.center * p.area
        vv = [me.vertices[i].co for i in p.vertices]
        for i in range(1, len(vv)-1):
            vol += vv[0].dot(vv[i].cross(vv[i+1])) / 6.0
        for i in p.vertices: vs.add(i)
        if px is not None:
            u = sum((uv[li].uv for li in p.loop_indices), Vector((0, 0))) / len(p.loop_indices)
            cols.append(px[min(h-1, max(0, int(u.y*h))), min(w-1, max(0, int(u.x*w))), :3])
    co = np.array([me.vertices[i].co[:] for i in vs])
    bnd = sum(1 for c in ec.values() if c == 1); nm = sum(1 for c in ec.values() if c > 2)
    d = dict(faces=len(faces), bmin=co.min(0).round(4).tolist(), bmax=co.max(0).round(4).tolist(),
             area=round(area, 5), vol=round(abs(vol), 6), open_edges=bnd, nonmanifold=nm,
             centroid=(cen/max(area, 1e-9))[:])
    d["centroid"] = [round(x, 4) for x in d["centroid"]]
    if cols:
        d["rgb"] = [int(x*255) for x in np.mean(cols, 0)]
    return d

# ---------------------------------------------------------------- rendering (workbench, flat colours)
def _scene(res):
    sc = bpy.context.scene
    sc.render.engine = 'BLENDER_WORKBENCH'
    sc.render.resolution_x = sc.render.resolution_y = res
    sh = sc.display.shading
    sh.light = 'STUDIO'; sh.color_type = 'MATERIAL'; sh.show_cavity = False
    sc.world = bpy.data.worlds.new("w"); sc.world.color = (0.17, 0.18, 0.21)
    sc.render.film_transparent = False
    return sc

def paint_by_group(o, face_groups, palette=None):
    """face_groups: list of face-index lists (or dict name->list). Gives each a flat viewport colour."""
    import colorsys
    o.data.materials.clear()
    items = list(face_groups.items()) if isinstance(face_groups, dict) else list(enumerate(face_groups))
    n = len(items)
    for k, (key, fl) in enumerate(items):
        m = bpy.data.materials.new("g%s" % key)
        c = (palette or {}).get(key) or colorsys.hsv_to_rgb((k * 0.381966) % 1.0, 0.55 + 0.35 * ((k % 3) / 2), 0.95 - 0.25 * ((k % 4) / 3))
        m.diffuse_color = (c[0], c[1], c[2], 1)
        o.data.materials.append(m)
        for fi in fl: o.data.polygons[fi].material_index = k
    return items

def cam_view(center, size, azim, elev, ortho=True):
    cam = bpy.data.objects.get("cam") or bpy.data.objects.new("cam", bpy.data.cameras.new("cam"))
    if cam.name not in bpy.context.scene.objects: bpy.context.scene.collection.objects.link(cam)
    cam.data.type = 'ORTHO'; cam.data.ortho_scale = size
    cam.data.clip_start = 0.001; cam.data.clip_end = 50
    d = Vector((math.cos(elev)*math.cos(azim), math.cos(elev)*math.sin(azim), math.sin(elev)))
    cam.location = Vector(center) + d * 3.0
    cam.rotation_euler = (Vector(center) - cam.location).to_track_quat('-Z', 'Y').to_euler()
    bpy.context.scene.camera = cam
    return cam

def render_png(path, center, size, azim, elev, res=700, scene_ready=[False]):
    sc = _scene(res)
    cam_view(center, size, azim, elev)
    sc.render.filepath = path
    bpy.ops.render.render(write_still=True)
    return bpy.data.objects["cam"]

def project(cam, pts, res):
    from bpy_extras.object_utils import world_to_camera_view
    out = []
    for p in pts:
        v = world_to_camera_view(bpy.context.scene, cam, Vector(p))
        out.append((v.x * res, (1 - v.y) * res, v.z))
    return out

# ---------------------------------------------------------------- extraction and boundary loops
def extract(o, face_ids, name):
    """Copy faces (UVs, materials, custom normals via loop data) into a new object. No welding, nothing moved."""
    me = bpy.data.meshes.new(name)
    bm = bmesh.new(); bm.from_mesh(o.data); bm.faces.ensure_lookup_table()
    keep = set(face_ids)
    bmesh.ops.delete(bm, geom=[f for f in bm.faces if f.index not in keep], context="FACES")
    for v in [v for v in bm.verts if not v.link_faces]: bm.verts.remove(v)
    bm.to_mesh(me); bm.free()
    ob = bpy.data.objects.new(name, me); bpy.context.scene.collection.objects.link(ob)
    for m in o.data.materials: me.materials.append(m)
    return ob

def boundary_loops(bm, tol=1e-6):
    """Ordered boundary loops by POSITION (UV seam duplicates are welded): list of lists of Vector."""
    key = lambda p: (round(p.x/tol), round(p.y/tol), round(p.z/tol))
    cnt = {}; pos = {}
    for f in bm.faces:
        vs = [v.co for v in f.verts]
        for i in range(len(vs)):
            a, b = key(vs[i]), key(vs[(i+1) % len(vs)])
            if a == b: continue
            pos[a] = vs[i].copy(); pos[b] = vs[(i+1) % len(vs)].copy()
            k = (min(a, b), max(a, b)); cnt.setdefault(k, []).append((a, b))
    nxt = {}
    for k, l in cnt.items():
        if len(l) == 1: nxt.setdefault(l[0][0], []).append(l[0][1])
    loops = []; used = set()
    for s in list(nxt):
        if s in used: continue
        loop = []; cur = s; ok = True
        while cur not in used:
            used.add(cur); loop.append(cur)
            n = nxt.get(cur)
            if not n: ok = False; break
            cur = n[0]
        loops.append(([pos[k] for k in loop], ok and cur == s))
    return loops

# ---------------------------------------------------------------- cap reconstruction
def _ear_clip(P2, ccw=True):
    """P2: list of (x,y) simple polygon (CCW). Returns triangle index triples. Robust fan fallback."""
    n = len(P2); idx = list(range(n)); tris = []
    def cross(a, b, c): return (b[0]-a[0])*(c[1]-a[1]) - (b[1]-a[1])*(c[0]-a[0])
    def inside(p, a, b, c):
        d1, d2, d3 = cross(p, a, b), cross(p, b, c), cross(p, c, a)
        return not ((d1 < 0 or d2 < 0 or d3 < 0) and (d1 > 0 or d2 > 0 or d3 > 0))
    guard = 0
    while len(idx) > 3 and guard < 10000:
        guard += 1; found = False
        m = len(idx)
        # prefer the ear with the best (largest minimum) angle quality
        best = None
        for k in range(m):
            i0, i1, i2 = idx[k-1], idx[k], idx[(k+1) % m]
            a, b, c = P2[i0], P2[i1], P2[i2]
            ar = cross(a, b, c)
            if ar <= 1e-18: continue
            if any(inside(P2[j], a, b, c) for j in idx if j not in (i0, i1, i2)): continue
            la = ((a[0]-b[0])**2+(a[1]-b[1])**2) ** .5; lb = ((c[0]-b[0])**2+(c[1]-b[1])**2) ** .5; lc = ((a[0]-c[0])**2+(a[1]-c[1])**2) ** .5
            q = ar / (la*lb + lb*lc + lc*la)
            if best is None or q > best[0]: best = (q, k, (i0, i1, i2))
        if best is None:
            break
        tris.append(best[2]); idx.pop(best[1])
    if len(idx) == 3: tris.append((idx[0], idx[1], idx[2]))
    else:
        for k in range(1, len(idx)-1): tris.append((idx[0], idx[k], idx[k+1]))
    return tris

def cap_loops(ob, min_size=0.003, mat_index=None, relax=12, relax_cuts=1, recess=0.22, recess_min_size=0.05):
    """Cap every closed boundary loop (>= 3 verts, larger than min_size) with an ear-clipped surface that follows the loop in 3D.
    Returns (number of loops capped, list of new face indices)."""
    bm = bmesh.new(); bm.from_mesh(ob.data)
    loops = boundary_loops(bm)
    orig_faces = set(bm.faces)
    from mathutils.bvhtree import BVHTree
    bvh0 = BVHTree.FromBMesh(bm)
    new_faces = []; capped = 0; skipped = []
    touched = set()
    big = []
    for pts, closed in loops:
        if not closed or len(pts) < 3: continue
        P = np.array([p[:] for p in pts]); size = float(np.linalg.norm(P.max(0)-P.min(0)))
        if size < min_size: skipped.append(len(pts)); continue
        poly = list(reversed(pts))                                   # cap faces run opposite to the existing boundary edges
        Q = np.array([p[:] for p in poly]); c = Q.mean(0)
        nrm = np.zeros(3)
        for i in range(len(Q)): nrm += np.cross(Q[i]-c, Q[(i+1) % len(Q)]-c)
        if np.linalg.norm(nrm) < 1e-12: continue
        nrm /= np.linalg.norm(nrm)
        ax = np.cross(nrm, [1, 0, 0] if abs(nrm[0]) < .9 else [0, 1, 0]); ax /= np.linalg.norm(ax); ay = np.cross(nrm, ax)
        P2 = [((q-c)@ax, (q-c)@ay) for q in Q]
        tris = _ear_clip(P2)
        vs = [bm.verts.new(Vector(q)) for q in Q]
        for t in tris:
            try:
                f = bm.faces.new([vs[t[0]], vs[t[1]], vs[t[2]]]); new_faces.append(f)
            except ValueError:
                pass
        touched.update(vs); capped += 1
        rms = float(np.sqrt(np.mean(((Q - c) @ nrm) ** 2)))
        if recess and size >= recess_min_size and rms / max(size, 1e-9) > 0.04:
            hit = bvh0.ray_cast(Vector(c) - Vector(nrm) * 2e-4, Vector(-nrm))      # free room behind the mouth
            room = hit[3] if hit[0] is not None else size
            big.append((c, nrm, size, min(recess * size, 0.45 * room)))
    # NOTE: no vertex welding anywhere on the exterior - merging verts rewrites the original custom normals.
    # The cap ring is coincident with the original boundary (same positions); validation welds by position on a temp copy.
    bm.faces.ensure_lookup_table()
    # soften the cap: subdivide its interior edges and relax interior verts (boundary ring stays exactly on the original rim)
    cap = set(f for f in new_faces if f.is_valid)
    if cap and relax:
        edges = set(e for f in cap for e in f.edges)
        inner = [e for e in edges if all(lf in cap for lf in e.link_faces) and len(e.link_faces) == 2]
        if inner:
            r = bmesh.ops.subdivide_edges(bm, edges=inner, cuts=relax_cuts, use_grid_fill=True)
            cap = set(f for f in bm.faces if f not in orig_faces)
            ring = set(v for f in cap for e in f.edges for v in e.verts if any(lf not in cap for lf in e.link_faces) or len(e.link_faces) == 1)
            iv = list(set(v for f in cap for v in f.verts) - ring)
            ring_pos = set()
            for _ in range(relax):
                bmesh.ops.smooth_vert(bm, verts=iv, factor=0.5, use_axis_x=True, use_axis_y=True, use_axis_z=True)
            new_faces = list(cap)
            # big non-planar mouths: sink the middle of the cap into the part so it cannot show through gaps in front of it
            for (c0, n0, sz, depth) in big:
                R = 0.5 * sz
                for v in iv:
                    d = np.array(v.co[:]) - c0
                    d_plane = np.linalg.norm(d - (d @ n0) * n0)
                    w = max(0.0, 1.0 - (d_plane / R) ** 2)
                    if w > 0: v.co -= Vector(n0) * (depth * w)
    nf = [f.index for f in new_faces if f.is_valid]
    if mat_index is not None:
        for f in new_faces:
            if f.is_valid: f.material_index = mat_index
    bmesh.ops.recalc_face_normals(bm, faces=[f for f in new_faces if f.is_valid])
    bm.to_mesh(ob.data); bm.free()
    return capped, nf, skipped


def welded_copy(ob):
    """temp object with positions welded, for validation only (never exported)"""
    me = ob.data.copy(); bm = bmesh.new(); bm.from_mesh(me)
    bmesh.ops.remove_doubles(bm, verts=bm.verts[:], dist=1e-6); bm.to_mesh(me); bm.free()
    t = bpy.data.objects.new(ob.name + "_w", me); bpy.context.scene.collection.objects.link(t); t.matrix_world = ob.matrix_world.copy()
    return t


def cap_loops_flat(ob, mat_index=1, min_size=0.003, depth_frac=0.10, smooth=6):
    """Fused-shell kits: close every boundary loop with a PLANAR recessed floor. The rim stays exactly on the original boundary; the floor is the loop smoothed
    in its best-fit plane and pushed inward by a fraction of the opening (limited by the room behind it); rim and floor are joined by a plain wall. No cones, no fans through the part."""
    bm = bmesh.new(); bm.from_mesh(ob.data); loops = boundary_loops2(bm); orig = set(bm.faces)
    from mathutils.bvhtree import BVHTree
    bvh0 = BVHTree.FromBMesh(bm); capped = 0; skipped = []; new_faces = []
    cm = np.array([f.calc_center_median()[:] for f in bm.faces]).mean(0)
    for pts, closed in loops:
        if not closed or len(pts) < 3: continue
        Q = np.array([p[:] for p in pts]); size = float(np.linalg.norm(Q.max(0) - Q.min(0)))
        if size < min_size: skipped.append(len(pts)); continue
        c = Q.mean(0); u, sv, vt = np.linalg.svd(Q - c); nrm = vt[2]
        if np.dot(nrm, c - cm) < 0: nrm = -nrm                      # outward = from the part's body toward the opening
        ax, ay = vt[0], vt[1]; P2 = np.c_[(Q - c) @ ax, (Q - c) @ ay]
        raw_len = float(np.linalg.norm(P2 - np.roll(P2, -1, 0), axis=1).sum())
        for _ in range(smooth):                                    # smooth the floor outline (removes stair steps and hairs)
            P2 = 0.5 * P2 + 0.25 * (np.roll(P2, 1, 0) + np.roll(P2, -1, 0))
        cap_loops_flat.rough.append((round(size, 4), round(raw_len / max(float(np.linalg.norm(P2 - np.roll(P2, -1, 0), axis=1).sum()), 1e-9), 3)))
        hit = bvh0.ray_cast(Vector(c) - Vector(nrm) * 2e-4, Vector(-nrm)); room = hit[3] if hit[0] is not None else size
        depth = min(depth_frac * size, 0.4 * room)
        inner = [bm.verts.new(Vector(c + ax * p[0] + ay * p[1] - nrm * depth)) for p in P2]
        rim = [v for v in bm.verts if False]
        # wall: rim vertices are the existing boundary verts in order
        rimv = [bm.verts.new(Vector(q)) for q in Q]                 # coincident copies (the exterior is never welded: keeps original normals)
        n = len(Q); wall = []
        for i in range(n):
            j = (i + 1) % n
            try: wall.append(bm.faces.new([rimv[j], rimv[i], inner[i], inner[j]]))
            except ValueError: pass
        try:
            fl = bm.faces.new(list(reversed(inner)))
            res = bmesh.ops.triangulate(bm, faces=[fl], quad_method='BEAUTY', ngon_method='BEAUTY'); new_faces += res["faces"]
        except ValueError: pass
        new_faces += wall; capped += 1
        for f in wall:                                              # walls face the axis of the cup, the floor faces the opening (visible from the mouth)
            fc = np.array(f.calc_center_median()[:]); nn = np.array(f.normal[:]); inw = (c - fc) - np.dot(c - fc, nrm) * nrm
            if np.dot(nn, inw) < 0: bmesh.ops.reverse_faces(bm, faces=[f])
        for f in [x for x in new_faces if x.is_valid and x not in wall and abs(np.dot(np.array(x.normal[:]), nrm)) > 0.5]:
            if np.dot(np.array(f.normal[:]), nrm) < 0: bmesh.ops.reverse_faces(bm, faces=[f])
    bm.faces.ensure_lookup_table()
    nf = [f.index for f in new_faces if f.is_valid]
    for f in new_faces:
        if f.is_valid: f.material_index = mat_index
    bm.to_mesh(ob.data); bm.free()
    return capped, nf, skipped

cap_loops_flat.rough = []


def boundary_loops2(bm, tol=1e-6):
    """Like boundary_loops, but a boundary that touches itself at a pinch vertex is split into separate closed loops instead of failing (fused-shell kits)."""
    key = lambda p: (round(p.x / tol), round(p.y / tol), round(p.z / tol))
    cnt = {}; pos = {}
    for f in bm.faces:
        vs = [v.co for v in f.verts]
        for i in range(len(vs)):
            a, b = key(vs[i]), key(vs[(i + 1) % len(vs)])
            if a == b: continue
            pos[a] = vs[i].copy(); pos[b] = vs[(i + 1) % len(vs)].copy(); cnt.setdefault((min(a, b), max(a, b)), []).append((a, b))
    succ = {}
    for k, l in cnt.items():
        if len(l) == 1: succ.setdefault(l[0][0], []).append(l[0][1])
    loops = []
    for s0 in list(succ):
        while succ.get(s0):
            path = [s0]; idx = {s0: 0}; cur = s0
            while True:
                lst = succ.get(cur)
                if not lst: loops.append(([pos[k] for k in path], False)); break
                nx = lst.pop()
                if nx in idx:
                    i = idx[nx]; loops.append(([pos[k] for k in path[i:]], True))
                    for v in path[i + 1:]: del idx[v]
                    path = path[:i + 1]; cur = nx
                    if len(path) == 1 and not succ.get(cur): break
                    continue
                path.append(nx); idx[nx] = len(path) - 1; cur = nx
    return [l for l in loops if len(l[0]) >= 3 or not l[1]]
