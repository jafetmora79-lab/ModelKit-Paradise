"""Phase 2D connectors for the lower leg: round pegs on one part, matching sockets (clearance C.CLEAR per side) in its neighbour.
Peg position and axis are measured from the finished parts (contact patch centroid and mean surface direction), so both sides stay in step."""
import bpy, bmesh
import numpy as np
from mathutils import Vector
from mathutils.bvhtree import BVHTree
import v2lib as L
import connectors as C

PEG_R, PEG_L = 0.006, 0.009

def _bvh(ob):
    bm = bmesh.new(); bm.from_mesh(ob.data); bmesh.ops.triangulate(bm, faces=bm.faces[:]); t = BVHTree.FromBMesh(bm); bm.free(); return t

def contact(A, B, radius):
    t = _bvh(B); pts = []; dirs = []
    for v in A.data.vertices:
        h = t.find_nearest(v.co)
        if h[0] is not None and h[3] < radius:
            pts.append(v.co.copy()); dirs.append((h[0] - v.co).normalized() if h[3] > 1e-9 else Vector((0, 0, 0)))
    if len(pts) < 3: return None
    cen = sum(pts, Vector()) / len(pts)
    order = sorted(range(len(pts)), key=lambda i: (pts[i] - cen).length)[:5]      # peg sits on a real surface point of A near the patch centre
    P = pts[order[0]].copy(); d = sum((dirs[i] for i in order), Vector()); d = d.normalized() if d.length > 1e-6 else Vector((0, 1, 0))
    return P, d, len(pts)

def connect(A, B, radius=0.0016, offset=(0, 0, 0), r=PEG_R, length=PEG_L, axis=None, also_cut=()):
    c = contact(A, B, radius)
    if c is None: print("NOCONTACT", A.name, B.name); return None
    P, d, n = c; P = P + Vector(offset)
    if axis is not None: d = Vector(axis).normalized()
    peg = L.peg("peg", P - d * 0.004, d, r, 0.004 + length, chamfer=0.0015, seg=24)
    sock = L.cylinder("sock", P - d * 0.006, P + d * (length + 0.001), r + C.CLEAR, seg=24)
    L.boolean(A, peg, "UNION"); L.boolean(B, sock, "DIFFERENCE")
    for X in also_cut:       # a third part that sits in the peg path gets the same clearance hole
        s2 = L.cylinder("sock2", P - d * 0.006, P + d * (length + 0.001), r + C.CLEAR, seg=24); L.boolean(X, s2, "DIFFERENCE")
    print("CONNECT", A.name, "->", B.name, "contacts", n, "at", tuple(round(x, 4) for x in P), "axis", tuple(round(x, 2) for x in d)); return P, d

def connect_all(built):
    g = built
    connect(g["06"], g["05"], 0.0016)
    connect(g["07"], g["05"], 0.0016)
    connect(g["07"], g["08"], 0.0016, also_cut=[g["09"]])
    connect(g["09"], g["08"], 0.0016)
    connect(g["10"], g["09"], 0.02)
    connect(g["11"], g["09"], 0.02)

def connect_rear(built):
    g = built
    for a, b, rad in (("R33", "R16", 0.0016), ("R16", "R14", 0.0016), ("R74", "R16", 0.0016), ("R95", "R16", 0.0016), ("R48", "R37", 0.02), ("R41", "R37", 0.02)):
        if a in g and b in g: connect(g[a], g[b], rad, also_cut=[g['R95']] if a == 'R33' else ([g['R33']] if a == 'R95' else []))
