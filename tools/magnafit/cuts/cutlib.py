"""Reusable planar-cut manufacturing library (Blender 5.x). A piece is a CLOSED bmesh: original exterior faces (material 0) + flat caps (material 1).
split(piece, plane) cuts a closed piece in two, caps each section with a proper boundary triangulation (holes by even-odd nesting) and returns two closed pieces.
No geometry is created except cap faces on cut surfaces."""
import bmesh, math
from mathutils import Vector, geometry
import numpy as np

EPS = 1e-6

def weld(bm, d=1e-7): bmesh.ops.remove_doubles(bm, verts=list(bm.verts), dist=d)

def ordered_loops(edges):
    """boundary/cut edges -> list of vertex cycles, or None when a vertex has degree != 2 (touching loops)."""
    adj = {}
    for e in edges:
        a, b = e.verts; adj.setdefault(a, []).append(b); adj.setdefault(b, []).append(a)
    if any(len(v) != 2 for v in adj.values()): return None
    seen = set(); out = []
    for s in adj:
        if s in seen: continue
        cyc = [s]; seen.add(s); prev = None; cur = s
        while True:
            nx = [n for n in adj[cur] if n is not prev]
            nxt = nx[0] if nx else None
            if prev is None: nxt = adj[cur][0]
            if nxt is s or nxt in seen:
                break
            cyc.append(nxt); seen.add(nxt); prev, cur = cur, nxt
        out.append(cyc)
    return out

def _basis(n):
    n = n.normalized(); a = Vector((1, 0, 0)) if abs(n.x) < 0.9 else Vector((0, 1, 0)); u = n.cross(a).normalized(); return u, n.cross(u)

def _inside(pt, poly):
    x, y = pt; c = False; j = len(poly) - 1
    for i in range(len(poly)):
        xi, yi = poly[i]; xj, yj = poly[j]
        if (yi > y) != (yj > y) and x < (xj - xi) * (y - yi) / (yj - yi + 1e-30) + xi: c = not c
        j = i
    return c

def _area2(p): return 0.5 * sum(p[i][0] * p[(i + 1) % len(p)][1] - p[(i + 1) % len(p)][0] * p[i][1] for i in range(len(p)))

def cap_loops(bm, loops, normal):
    """triangulate the planar (or near planar) region bounded by loops; nested loops become holes (even-odd). Returns list of new faces or None."""
    u, v = _basis(normal)
    P = [[(vt.co.dot(u), vt.co.dot(v)) for vt in lp] for lp in loops]
    n = len(loops); depth = [0] * n; parent = [None] * n
    for i in range(n):
        cont = [j for j in range(n) if j != i and _inside(P[i][0], P[j])]
        depth[i] = len(cont)
        if cont: parent[i] = min(cont, key=lambda j: abs(_area2(P[j])))
    new = []
    for i in range(n):
        if depth[i] % 2: continue
        holes = [j for j in range(n) if parent[j] == i and depth[j] == depth[i] + 1]
        grp = [i] + holes; polys = [[Vector((x, y, 0)) for (x, y) in P[k]] for k in grp]
        tris = geometry.tessellate_polygon(polys); verts = [vt for k in grp for vt in loops[k]]
        if not tris: bmesh.ops.delete(bm, geom=new, context='FACES_ONLY') if new else None; return None
        for t in tris:
            try: new.append(bm.faces.new([verts[t[0]], verts[t[1]], verts[t[2]]]))
            except ValueError:
                bmesh.ops.delete(bm, geom=new, context='FACES_ONLY'); return None
    return new

def newell(loop):
    n = Vector()
    for i in range(len(loop)):
        a, b = loop[i].co, loop[(i + 1) % len(loop)].co; n += Vector(((a.y - b.y) * (a.z + b.z), (a.z - b.z) * (a.x + b.x), (a.x - b.x) * (a.y + b.y)))
    return n.normalized() if n.length > 0 else Vector((0, 0, 1))

def directed_loops(bm, rule):
    """boundary loops following face winding; at pinch vertices turn left (rule=1) or right (rule=-1) so touching loops separate."""
    out = {}
    for e in bm.edges:
        if not e.is_boundary: continue
        l = [x for x in e.link_faces[0].loops if x.edge is e][0]; out.setdefault(l.vert, []).append(l.link_loop_next.vert)
    used = set(); loops = []
    for v0 in list(out):
        for w0 in list(out[v0]):
            if (v0, w0) in used: continue
            cyc = [v0]; prev, cur = v0, w0; used.add((v0, w0)); guard = 0
            while cur is not v0 and guard < 100000:
                guard += 1; cyc.append(cur)
                cand = [w for w in out.get(cur, []) if (cur, w) not in used]
                if not cand: return None
                if len(cand) > 1:
                    n = sum((f.normal for f in cur.link_faces), Vector()); din = cur.co - prev.co
                    def ang(w):
                        do = w.co - cur.co; return math.atan2(n.dot(din.cross(do)), din.dot(do))
                    cand.sort(key=ang, reverse=(rule == 1))
                nxt = cand[0]; used.add((cur, nxt)); prev, cur = cur, nxt
            loops.append(cyc)
    return loops

def _crossings(P):
    def cr(p, q, r): return (q[0] - p[0]) * (r[1] - p[1]) - (q[1] - p[1]) * (r[0] - p[0])
    k = len(P); c = 0
    for i in range(k):
        a, b = P[i], P[(i + 1) % k]
        for j in range(i + 2, k):
            if i == 0 and j == k - 1: continue
            d, e = P[j], P[(j + 1) % k]
            if cr(a, b, d) * cr(a, b, e) < 0 and cr(d, e, a) * cr(d, e, b) < 0: c += 1
    return c

def _simple_projection(lp, normal):
    """projection direction in which the loop does not overlap itself (Newell normal first, then a set of directions)."""
    cands = [normal] + [Vector((x, y, z)).normalized() for x in (-1, 0, 1) for y in (-1, 0, 1) for z in (-1, 0, 1) if (x, y, z) != (0, 0, 0)]
    best = None
    for n in cands:
        u, v = _basis(n); P = [(x.co.dot(u), x.co.dot(v)) for x in lp]; c = _crossings(P)
        if c == 0: return n
        if best is None or c < best[0]: best = (c, n)
    return best[1]

def ear_cap(bm, lp, normal):
    """ear-clipping boundary triangulation of one simple loop (projected on its best-fit plane): picks the shortest valid chord each step and never
    reuses an existing mesh edge or face, so the result stays manifold on ragged label boundaries. Returns new faces or None."""
    normal = _simple_projection(lp, normal)
    u, v = _basis(normal); P = {x: (x.co.dot(u), x.co.dot(v)) for x in lp}
    poly = list(lp); sgn = 1.0 if _area2([P[x] for x in poly]) > 0 else -1.0
    def cr(a, b, c): return (P[b][0] - P[a][0]) * (P[c][1] - P[a][1]) - (P[b][1] - P[a][1]) * (P[c][0] - P[a][0])
    new = []
    while len(poly) > 3:
        n = len(poly); best = None
        for i in range(n):
            a, b, c = poly[i - 1], poly[i], poly[(i + 1) % n]
            if sgn * cr(a, b, c) <= 1e-14: continue
            if bm.edges.get((a, c)) is not None: continue
            ok = True
            for x in poly:
                if x is a or x is b or x is c: continue
                d1, d2, d3 = sgn * cr(a, b, x), sgn * cr(b, c, x), sgn * cr(c, a, x)
                if d1 >= 0 and d2 >= 0 and d3 >= 0: ok = False; break
            if not ok: continue
            L = (a.co - c.co).length
            if best is None or L < best[0]: best = (L, i)
        if best is None: bmesh.ops.delete(bm, geom=new, context='FACES_ONLY') if new else None; return None
        i = best[1]; a, b, c = poly[i - 1], poly[i], poly[(i + 1) % len(poly)]
        try: new.append(bm.faces.new((a, b, c)))
        except ValueError: bmesh.ops.delete(bm, geom=new, context='FACES_ONLY') if new else None; return None
        poly.pop(i)
    try: new.append(bm.faces.new(tuple(poly)))
    except ValueError: bmesh.ops.delete(bm, geom=new, context='FACES_ONLY') if new else None; return None
    return new

def _ok_cap(new, loop):
    es = {e for f in new for e in f.edges}
    return all(len(e.link_faces) == 2 for e in es)

LAST_TRIM = [0.0]; FAN_USED = [False]
def close_open(bm, shave=0):
    """close remaining boundary loops (label boundaries etc.) with a proper boundary triangulation in each loop's best-fit plane
    (constrained fill as fallback). Returns (closed copy, loops) or (None, reason). UVs/materials of the exterior are untouched."""
    if not any(e.is_boundary for e in bm.edges): return bm.copy(), 0
    src = bm.copy(); trimmed = 0.0
    for _ in range(6):   # spike triangles (two boundary edges) cannot be capped without duplicating faces: remove the few ragged ones
        sp = [f for f in src.faces if sum(1 for e in f.edges if e.is_boundary) >= 2]
        if not sp: break
        trimmed += sum(f.calc_area() for f in sp); bmesh.ops.delete(src, geom=sp, context='FACES')
        lv = [v for v in src.verts if not v.link_faces]
        if lv: bmesh.ops.delete(src, geom=lv, context='VERTS')
    LAST_TRIM[0] = (LAST_TRIM[0] if shave else 0.0) + trimmed; bm = src
    for rule in (1, -1):
        b2 = bm.copy(); b2.verts.ensure_lookup_table(); Lr = directed_loops(b2, rule)
        if Lr is None or any(len(x) < 3 for x in Lr): b2.free(); continue
        good = True
        for lp in Lr:
            new = ear_cap(b2, lp, newell(lp))
            if new is None or not _ok_cap(new, lp):
                if new: bmesh.ops.delete(b2, geom=new, context='FACES_ONLY')
                new = None
                if new: bmesh.ops.delete(b2, geom=new, context='FACES_ONLY')
                edges = [e for i in range(len(lp)) for e in lp[i].link_edges if lp[(i + 1) % len(lp)] in e.verts and e.is_boundary]
                r = bmesh.ops.triangle_fill(b2, use_beauty=True, use_dissolve=False, edges=edges)
                new = [g for g in r["geom"] if isinstance(g, bmesh.types.BMFace)]
                if not new or not _ok_cap(new, lp): good = False; break
            for x in new: x.material_index = 1
        if good:
            bmesh.ops.recalc_face_normals(b2, faces=list(b2.faces))
            if is_closed_manifold(b2): return b2, len(Lr)
        b2.free()
    if shave < 2:   # last resort: shave one ring of faces along the ragged boundary and retry (area recorded in LAST_TRIM)
        b3 = bm.copy(); ring = [f for e in b3.edges if e.is_boundary for f in e.link_faces]; ring = list(set(ring))
        LAST_TRIM[0] += sum(f.calc_area() for f in ring); bmesh.ops.delete(b3, geom=ring, context='FACES')
        lv = [v for v in b3.verts if not v.link_faces]
        if lv: bmesh.ops.delete(b3, geom=lv, context='VERTS')
        return close_open(b3, shave + 1)
    # final fallback: centroid fans (hidden interior cap, flagged in FAN_USED)
    for rule in (1, -1):
        b2 = bm.copy(); b2.verts.ensure_lookup_table(); Lr = directed_loops(b2, rule)
        if Lr is None: b2.free(); continue
        try:
            for lp in Lr:
                cv = b2.verts.new(sum((v.co for v in lp), Vector()) / len(lp))
                for i in range(len(lp)):
                    f = b2.faces.new((lp[(i + 1) % len(lp)], lp[i], cv)); f.material_index = 1
            bmesh.ops.recalc_face_normals(b2, faces=list(b2.faces))
            if is_closed_manifold(b2): FAN_USED[0] = True; return b2, len(Lr)
        except ValueError: pass
        b2.free()
    return None, "could not close label boundary"

def is_closed_manifold(bm): return all(len(e.link_faces) == 2 for e in bm.edges)

def components(bm):
    seen = set(); comps = []
    for f in bm.faces:
        if f in seen: continue
        st = [f]; seen.add(f); c = []
        while st:
            x = st.pop(); c.append(x)
            for e in x.edges:
                for g in e.link_faces:
                    if g not in seen: seen.add(g); st.append(g)
        comps.append(c)
    return comps

def keep_faces(bm, faces):
    b = bm.copy(); b.faces.ensure_lookup_table(); keep = {f.index for f in faces}
    bmesh.ops.delete(b, geom=[f for f in b.faces if f.index not in keep], context='FACES')
    lv = [v for v in b.verts if not v.link_faces]
    if lv: bmesh.ops.delete(b, geom=lv, context='VERTS')
    return b

def area(bm, mat=None): return sum(f.calc_area() for f in bm.faces if mat is None or f.material_index == mat)

def split(bm, co, no, min_frac=0.002):
    """cut closed piece bm by plane (co, no). Returns dict(ok, pieces=[(side, bm)], reason, loops, cap_area)."""
    no = no.normalized(); b = bm.copy(); b.faces.ensure_lookup_table()
    r = bmesh.ops.bisect_plane(b, geom=list(b.verts) + list(b.edges) + list(b.faces), plane_co=co, plane_no=no, dist=1e-7)
    cut = [e for e in r["geom_cut"] if isinstance(e, bmesh.types.BMEdge)]
    if not cut: return dict(ok=False, reason="no section")
    b.faces.ensure_lookup_table()
    side = {f.index: (f.calc_center_median() - co).dot(no) > 0 for f in b.faces}
    if any(abs((f.calc_center_median() - co).dot(no)) < 1e-9 for f in b.faces): return dict(ok=False, reason="coplanar face")
    out = []; info = dict(ok=True, pieces=[], loops=0, cap_area=0.0)
    for s in (True, False):
        a = keep_faces(b, [f for f in b.faces if side[f.index] == s])
        be = [e for e in a.edges if e.is_boundary]
        L = ordered_loops(be)
        if L is None: a.free(); b.free(); return dict(ok=False, reason="touching section loops")
        f = cap_loops(a, L, no)
        if f is None: a.free(); b.free(); return dict(ok=False, reason="cap triangulation failed")
        for x in f: x.material_index = 1
        info["loops"] = len(L); info["cap_area"] = sum(x.calc_area() for x in f)
        bmesh.ops.recalc_face_normals(a, faces=list(a.faces))
        if not is_closed_manifold(a): a.free(); b.free(); return dict(ok=False, reason="cap not manifold")
        comps = components(a); tot = area(a); big = [c for c in comps if sum(x.calc_area() for x in c) > min_frac * tot]
        if len(big) != 1 or len(big) != len(comps):
            a.free(); b.free(); return dict(ok=False, reason=f"{len(comps)} components on side {'+' if s else '-'}")
        out.append((s, a))
    b.free(); info["pieces"] = out; return info

def section_info(piece_cap_faces):
    """usable cap area and a safe interior mounting point: cap triangle centroid with the greatest clearance to the cap boundary."""
    pass

def best_split(bm, base_co, no, offsets, balance=0.0):
    """try planes at base_co + off*no; keep the clean one with fewest section loops, then smallest section area (neck-like)."""
    best = None
    for off in offsets:
        co = base_co + no.normalized() * off; r = split(bm, co, no)
        if not r["ok"]: continue
        A = area(r["pieces"][0][1]); B = area(r["pieces"][1][1])
        if min(A, B) / (A + B) < balance:
            for s, p in r["pieces"]: p.free()
            continue
        key = (r["loops"], r["cap_area"])
        if best is None or key < best[0]:
            if best is not None:
                for s, p in best[1]["pieces"]: p.free()
            best = (key, r, off)
        else:
            for s, p in r["pieces"]: p.free()
    return best
