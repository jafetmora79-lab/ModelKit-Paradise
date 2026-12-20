"""Reusable hard-surface skeleton parts for humanoid limbs (Blender bmesh).  Everything is built in a limb frame so other models only need new measurements.
Frame: origin point, unit axis `ax` (shoulder -> hand), unit `u`, `v`; sections are given as octagon radii measured from the original skin.
Materials: 2 graphite, 3 gunmetal."""
import math, os
import numpy as np
import bmesh
from mathutils import Vector, Matrix

class Frame:
    def __init__(self, ax, off, u_hint=(1, 0, 0)):
        self.ax = Vector(ax).normalized(); self.off = off
        u = Vector(u_hint); u = (u - self.ax * u.dot(self.ax)).normalized(); self.u = u; self.v = self.ax.cross(u).normalized()
    def W(self, x, y, s): return self.ax * (s + self.off) + self.u * x + self.v * y

def measure(frame, verts, s0, s1, n=12, nang=16):
    """section centres and radial envelope (85th percentile) per slice from skin vertices -> (s[], centre[n,2], rad[n,nang])"""
    P = np.array([[(p.dot(frame.ax)) - frame.off, p.dot(frame.u), p.dot(frame.v)] for p in verts])
    sl = np.linspace(s0, s1, n + 1); h = (s1 - s0) / n * 1.3; CS = []; RAD = np.zeros((n + 1, nang)); ang = np.linspace(0, 2 * math.pi, nang, endpoint=False)
    for i, s in enumerate(sl):
        m = np.abs(P[:, 0] - s) < h
        if m.sum() < 10: m = np.abs(P[:, 0] - s) < h * 3
        q = P[m][:, 1:]; c = (np.percentile(q, 5, axis=0) + np.percentile(q, 95, axis=0)) / 2; CS.append(c)
        rel = q - c; r = np.hypot(rel[:, 0], rel[:, 1]); th = np.arctan2(rel[:, 1], rel[:, 0])
        for j, a in enumerate(ang):
            d = np.abs((th - a + math.pi) % (2 * math.pi) - math.pi); w = d < math.radians(14)
            RAD[i, j] = np.percentile(r[w], 85) if w.sum() > 2 else r.mean()
    CS = np.array(CS)
    for _ in range(2):
        RAD[1:-1] = 0.25 * RAD[:-2] + 0.5 * RAD[1:-1] + 0.25 * RAD[2:]; CS[1:-1] = 0.25 * CS[:-2] + 0.5 * CS[1:-1] + 0.25 * CS[2:]
    return sl, CS, RAD, ang

def octagon(RAD_row, ang, k):
    """8 vertex radii at the facet corners (angles 22.5+45i deg) from a measured envelope row, scaled by k"""
    out = []
    for i in range(8):
        a = math.radians(22.5 + 45 * i); out.append(k * float(np.interp(a % (2 * math.pi), np.r_[ang, 2 * math.pi], np.r_[RAD_row, RAD_row[0]])))
    return out

def prism(bm, fr, c0, r0, s0, c1, r1, s1, mat=2, rot=math.radians(22.5)):
    """octagonal frustum (flat facets) between two sections; returns faces"""
    rings = []
    for (c, r, s) in ((c0, r0, s0), (c1, r1, s1)):
        rings.append([bm.verts.new(fr.W(c[0] + r[i] * math.cos(rot + i * math.pi / 4), c[1] + r[i] * math.sin(rot + i * math.pi / 4), s)) for i in range(8)])
    fs = []
    for i in range(8): fs.append(bm.faces.new((rings[0][i], rings[0][(i + 1) % 8], rings[1][(i + 1) % 8], rings[1][i])))
    fs.append(bm.faces.new(rings[0][::-1])); fs.append(bm.faces.new(rings[1]))
    for f in fs: f.material_index = mat
    return fs

def bevel_all(bm, geom_edges, width=0.0025, seg=2):
    bmesh.ops.bevel(bm, geom=geom_edges, offset=width, segments=seg, affect='EDGES', profile=0.6)

def recess_panels(bm, side_faces, inset=0.007, depth=0.0022, mat=3):
    """recessed panel lines: inset each side facet and push it in"""
    r = bmesh.ops.inset_individual(bm, faces=side_faces, thickness=inset, depth=0.0)
    for f in side_faces:
        for v in f.verts: v.co -= f.normal * depth
        f.material_index = mat

def box(bm, fr, centre_w, dir_r, dir_t, dir_s, size, mat=2, bevel=0.0):
    """oriented box; centre in world; axes (radial, tangent, s) unit vectors; size = full lengths"""
    M = Matrix(((dir_r.x, dir_t.x, dir_s.x, centre_w.x), (dir_r.y, dir_t.y, dir_s.y, centre_w.y), (dir_r.z, dir_t.z, dir_s.z, centre_w.z), (0, 0, 0, 1)))
    r = bmesh.ops.create_cube(bm, size=1.0, matrix=M @ Matrix.Diagonal(Vector((size[0], size[1], size[2], 1))))
    for f in {f for v in r["verts"] for f in v.link_faces}: f.material_index = mat
    if bevel:
        es = list({e for v in r["verts"] for e in v.link_edges}); bevel_all(bm, es, bevel, 1)
    return r["verts"]

def cylinder(bm, centre_w, axis_w, radius, length, mat=3, seg=32, bevel=0.0, radius2=None):
    Z = Vector(axis_w).normalized(); q = Z.to_track_quat('Z', 'Y')
    M = Matrix.Translation(centre_w) @ q.to_matrix().to_4x4()
    r = bmesh.ops.create_cone(bm, cap_ends=True, cap_tris=False, segments=seg, radius1=radius, radius2=radius if radius2 is None else radius2, depth=length, matrix=M)
    fs = {f for v in r["verts"] for f in v.link_faces}
    for f in fs: f.material_index = mat
    if bevel:
        es = [e for e in {e for v in r["verts"] for e in v.link_edges} if len(e.link_faces) == 2 and abs(e.link_faces[0].normal.dot(e.link_faces[1].normal)) < 0.5]; bevel_all(bm, es, bevel, 2)
    return r["verts"]

def housing(bm, fr, sl, CS, RAD, ang, s0, s1, k=0.8, collars=(), ribs=(), panels=True, step=3):
    """structural arm core: flat-faceted tapered octagon shaft between s0..s1 with recessed panels, reinforcement ribs and end collars.
    returns the section function r(s)->(centre, octagon radii) for later mounting pads"""
    def sec(s):
        t = (s - sl[0]) / (sl[-1] - sl[0]) * (len(sl) - 1); i = int(min(max(math.floor(t), 0), len(sl) - 2)); f = t - i
        c = CS[i] * (1 - f) + CS[i + 1] * f; r = np.array(octagon(RAD[i], ang, k)) * (1 - f) + np.array(octagon(RAD[i + 1], ang, k)) * f; return c, r
    c0, r0 = sec(s0); c1, r1 = sec(s1)
    # shaft: a few straight tapered segments (no smooth blob)
    ss = np.linspace(s0, s1, step + 1)
    for a, b in zip(ss[:-1], ss[1:]):
        ca, ra = sec(a); cb, rb = sec(b); fs = prism(bm, fr, ca, ra, a, cb, rb, b, 2)
        if panels: recess_panels(bm, fs[:8:2], 0.006, 0.002, 3)
    for (s, th) in collars:           # flanges
        c, r = sec(s); prism(bm, fr, c, r * 1.05, s - th / 2, c, r * 1.05, s + th / 2, 3)
    for s in ribs:
        c, r = sec(s); prism(bm, fr, c, r * 1.03, s - 0.004, c, r * 1.03, s + 0.004, 3)
    return sec

def mount_pad(bm, fr, sec, s, point_w, size=(0.024, 0.010), depth_over=0.006, mat=3):
    """hidden pad: box from inside the housing to `point_w` (a point on the plate's inner surface)"""
    c, r = sec(s); axis_pt = fr.W(c[0], c[1], s); d = (axis_pt - point_w); dp = d - fr.ax * d.dot(fr.ax); L = dp.length
    if L < 1e-5: return None
    rad = (-dp).normalized(); rin = float(np.mean(r)) * float(os.environ.get("PAD_RIN", "0.9"))      # approx housing radius along this ray
    start = L - rin + depth_over                                  # length from the plate point toward the axis, deep enough to overlap the housing
    centre = point_w - rad * (start / 2)                          # rad points toward the plate: from point toward axis is -rad
    tang = rad.cross(fr.ax).normalized(); 
    w, h = size if isinstance(size, tuple) else (size, size)
    box(bm, fr, centre, rad, tang, fr.ax, (start, w, h), mat, 0.0016)
    return start

def hinge(bm, fr, s0, s1, CS, RAD, ang, sl, pivot_dir, k=0.82):
    """elbow clevis: two cheek plates, through-barrel along `pivot_dir` (world, perpendicular to the arm axis), gunmetal pin caps and end interface blocks"""
    sm = (s0 + s1) / 2; i = int(np.clip(round((sm - sl[0]) / (sl[-1] - sl[0]) * (len(sl) - 1)), 0, len(sl) - 1)); c = CS[i]; r = RAD[i]
    pd = Vector(pivot_dir); pd = (pd - fr.ax * pd.dot(fr.ax)).normalized(); tg = fr.ax.cross(pd).normalized()
    ang_p = math.atan2(pd.dot(fr.v), pd.dot(fr.u)); half_w = float(np.interp(ang_p % (2 * math.pi), np.r_[ang, 2 * math.pi], np.r_[r, r[0]])) * k
    ang_t = ang_p + math.pi / 2; half_t = float(np.interp(ang_t % (2 * math.pi), np.r_[ang, 2 * math.pi], np.r_[r, r[0]])) * k
    cen = fr.W(c[0], c[1], sm); L = s1 - s0; cheek_t = half_w * 0.22; pr = min(half_t * 0.9, L * 0.40)
    # interface blocks (flat planes top and bottom)
    for s in (s0 + 0.008, s1 - 0.008):
        prism(bm, fr, c, np.full(8, 1.0) * np.minimum(half_w, half_t) * 1.18 * 0 + np.array([half_w * 1.04 if i % 2 else half_t * 1.04 for i in range(8)]) * 0.82, s - 0.008, c, np.array([half_w * 1.04 if i % 2 else half_t * 1.04 for i in range(8)]) * 0.82, s + 0.008, 2)
    # cheeks
    for sg in (-1, 1):
        box(bm, fr, cen + pd * sg * (half_w - cheek_t / 2), tg, fr.ax, pd, (half_t * 1.7, max(L * 0.78, L - 0.028), cheek_t), 2, 0.0025)
    # barrel through both cheeks + outer collars + pin caps
    cylinder(bm, cen, pd, pr, half_w * 2 - cheek_t * 0.2, 2, 40)
    for sg in (-1, 1):
        cylinder(bm, cen + pd * sg * (half_w + 0.0035), pd, pr * 1.22, 0.012, 3, 40, 0.0015)
        cylinder(bm, cen + pd * sg * (half_w + 0.0095), pd, pr * 0.7, 0.004, 2, 32, 0.0008)
    return cen, pd
