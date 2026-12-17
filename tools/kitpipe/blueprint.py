"""Manufacturing blueprint (V2): design the construction first, then cut.

  python3 -I tools/kitpipe/blueprint.py <source.glb> <template.json> <out dir>      (numpy, scipy, shapely, trimesh; no bpy)

1. Read the ORIGINAL Meshy GLB (positions, normals, UVs and texture are kept; triangles are only ever split, never remeshed).
2. Weld shells; the largest shell is the chassis, big shells are limbs; every other shell is detail.
3. Chassis: planes across the length axis (snapped to the narrowest section) -> axial segments.  Limbs: the SAME template cuts
   (fractions of the limb length along its own axis, oriented root -> tip) -> Hip / Thigh / Foot (legs), Palm / Claw (pincers).
4. Planar cuts get a real cap (the section polygon, hidden when assembled) and one standard peg + socket tube.
5. Detail shells follow the nearest manufactured piece by SURFACE distance. Detail that floats in the source (no contact) is
   reported; small floaters get a printed support stem into their piece, larger floating clusters become their own piece with a
   mount peg. Limbs that do not touch the chassis in the source get a mount peg that crosses the real gap into a socket tube.
6. Output: <name>_blueprint.glb (assembled, one node per part), blueprint.json (parts, joints, tree, reports), albedo.png.
Nothing here is specific to the lobster: names, stations and fractions come from the template.
"""
import sys, os, json, math
import numpy as np
import trimesh
from scipy.spatial import cKDTree
from scipy.sparse import coo_matrix
from scipy.sparse.csgraph import connected_components
from shapely.geometry import Polygon, Point, MultiLineString
from shapely.ops import polygonize, unary_union, polylabel

SEG = 24


# ----------------------------------------------------------------------------------------------- source
def load(path):
    sc = trimesh.load(path, process=False)
    g = list(sc.geometry.values())[0]
    img = g.visual.material.baseColorTexture
    return dict(V=np.array(g.vertices, float), N=np.array(g.vertex_normals, float), UV=np.array(g.visual.uv, float), F=np.array(g.faces, int), img=img)


def shells_of(V, F):
    v = np.round(V / 1e-5).astype(np.int64)
    _, inv = np.unique(v, axis=0, return_inverse=True); inv = inv.ravel()
    f = inv[F]; n = int(inv.max()) + 1
    a = np.concatenate([f[:, 0], f[:, 1]]); b = np.concatenate([f[:, 1], f[:, 2]])
    _, lab = connected_components(coo_matrix((np.ones(len(a)), (a, b)), shape=(n, n)), directed=False)
    return lab[f[:, 0]]


# ----------------------------------------------------------------------------------------------- plane split (triangles only split, attributes interpolated)
def split_plane(M, sel, n, d):
    """Split the selected triangles by the plane n.x = d. Returns new arrays and, per new face, its source face and side (+1/-1), plus cut segments."""
    V, N, UV, F = M["V"], M["N"], M["UV"], M["F"]
    s = V @ n - d; s = np.where(np.abs(s) < 1e-9, 1e-9, s)
    sg = s[F] > 0
    cross = sel & sg.any(1) & ~sg.all(1)
    nV, nN, nUV = [], [], []; cache = {}; base = len(V); nf = []; src = []; side = []; segs = []
    def pt(a, b):
        k = (min(a, b), max(a, b))
        if k not in cache:
            t = s[a] / (s[a] - s[b]); nn = N[a] + t * (N[b] - N[a]); nn = nn / (np.linalg.norm(nn) + 1e-12)
            nV.append(V[a] + t * (V[b] - V[a])); nN.append(nn); nUV.append(UV[a] + t * (UV[b] - UV[a])); cache[k] = base + len(nV) - 1
        return cache[k]
    for fi in np.where(cross)[0]:
        a, b, c = F[fi]; sa, sb, sc_ = sg[fi]
        if sa != sb and sa != sc_: lone, o1, o2 = a, b, c
        elif sb != sa and sb != sc_: lone, o1, o2 = b, c, a
        else: lone, o1, o2 = c, a, b
        P = pt(lone, o1); Q = pt(lone, o2); sl = 1 if s[lone] > 0 else -1
        nf += [(lone, P, Q), (P, o1, o2), (P, o2, Q)]; src += [fi] * 3; side += [sl, -sl, -sl]
        ia, ib = P - base, Q - base; segs.append((nV[ia], nV[ib]))
    keep = ~cross
    F2 = np.vstack([F[keep], np.array(nf, int).reshape(-1, 3)])
    src2 = np.concatenate([np.where(keep)[0], np.array(src, int)])
    side2 = np.concatenate([np.where(sg[keep].all(1), 1, -1), np.array(side, int)])
    M2 = dict(M); M2["V"] = np.vstack([V, np.array(nV).reshape(-1, 3)]); M2["N"] = np.vstack([N, np.array(nN).reshape(-1, 3)]); M2["UV"] = np.vstack([UV, np.array(nUV).reshape(-1, 2)]); M2["F"] = F2
    return M2, src2, side2, segs


def basis_of(n):
    n = n / np.linalg.norm(n); a = np.array([1.0, 0, 0]) if abs(n[0]) < 0.9 else np.array([0, 1.0, 0])
    u = np.cross(n, a); u /= np.linalg.norm(u); return u, np.cross(n, u)


def section_polygon(segs, n, d):
    """Cut segments -> filled section polygon (nested loops become holes). Returns (polygon in plane coords, basis, closed ratio)."""
    u, v = basis_of(n); o = n * d
    r6 = lambda x: round(float(x), 6)                       # identical coordinates for shared cut points (seam duplicates differ by float noise)
    lines = [((r6((p - o) @ u), r6((p - o) @ v)), (r6((q - o) @ u), r6((q - o) @ v))) for p, q in segs]
    mls = unary_union(MultiLineString([[a, b] for a, b in lines if a != b]))
    polys = list(polygonize(mls))
    used = sum(p.exterior.length for p in polys)
    total = sum(__import__("shapely").geometry.LineString([a, b]).length for a, b in lines)
    poly = None
    for p in sorted(polys, key=lambda p: -p.area):
        poly = p if poly is None else poly.symmetric_difference(p)
    return poly, (u, v, o), used / max(total, 1e-12)


# ----------------------------------------------------------------------------------------------- solids for connectors
def cyl_tris(c, ax, r, length, z0=0.0, cap_far=True, cap_near=False, inward=False):
    """Cylinder surface (side + far cap) along ax from c+ax*z0 to c+ax*(z0+length). Normals out (or in for sockets)."""
    u, v = basis_of(ax); ax = ax / np.linalg.norm(ax); ang = np.linspace(0, 2 * np.pi, SEG, endpoint=False)
    ring = np.outer(np.cos(ang), u) + np.outer(np.sin(ang), v)
    a = c + ax * z0 + ring * r; b = c + ax * (z0 + length) + ring * r
    V = np.vstack([a, b]); F = []
    for i in range(SEG):
        j = (i + 1) % SEG; F += [(i, j, SEG + j), (i, SEG + j, SEG + i)]
    if cap_far:
        V = np.vstack([V, c + ax * (z0 + length)]); ci = len(V) - 1
        F += [(SEG + j, SEG + i, ci) for i, j in [(i, (i + 1) % SEG) for i in range(SEG)]]
    if cap_near:
        V = np.vstack([V, c + ax * z0]); ci = len(V) - 1
        F += [(i, j, ci) for i, j in [(i, (i + 1) % SEG) for i in range(SEG)]]
    F = np.array(F)
    if inward: F = F[:, ::-1]
    return V, F


def tube_tris(c, ax, r_in, r_out, length):
    """Socket tube from c along ax: inner wall, outer wall, closed bottom, ring at the mouth."""
    V1, F1 = cyl_tris(c, ax, r_in, length, 0.0, cap_far=True, inward=True)
    V2, F2 = cyl_tris(c, ax, r_out, length, 0.0, cap_far=False)
    u, v = basis_of(ax); ang = np.linspace(0, 2 * np.pi, SEG, endpoint=False); ring = np.outer(np.cos(ang), u) + np.outer(np.sin(ang), v)
    mi = c + ring * r_in; mo = c + ring * r_out; Vm = np.vstack([mi, mo]); Fm = []
    for i in range(SEG):
        j = (i + 1) % SEG; Fm += [(i, SEG + i, SEG + j), (i, SEG + j, j)]        # mouth ring faces the opening (-ax side)
    Fm = np.array(Fm)
    n1 = len(V1); n2 = n1 + len(V2)
    return np.vstack([V1, V2, Vm]), np.vstack([F1, F2 + n1, Fm + n2])


# ----------------------------------------------------------------------------------------------- build
class Kit:
    def __init__(self, src, tpl, log=print):
        self.tpl = tpl; self.log = log; self.M = load(src); self.rep = dict(notes=[], floating=[], mounts=[], cuts=[])
        M = self.M; V, F = M["V"], M["F"]
        self.shell = shells_of(V, F); self.lab = np.array([""] * len(F), dtype=object)
        self.diag = float(np.linalg.norm(V.max(0) - V.min(0))); self.touch = tpl.get("touch_frac", 0.0045) * self.diag
        self.joints = []; self.extra = {}                      # extra geometry per part: list of (V, F)
        self.holes = {}                                        # part -> list of (point, axis, radius) removed from the skin

    # -- sizes
    def fcen(self, F=None):
        F = self.M["F"] if F is None else F; return self.M["V"][F].mean(1)

    def do_split(self, sel, n, d):
        M2, src, side, segs = split_plane(self.M, sel, n, d)
        self.M = M2; self.lab = self.lab[src]; self.shell = self.shell[src]
        return side, segs

    def run(self):
        tpl = self.tpl; V = self.M["V"]; F = self.M["F"]
        if tpl.get("mode") == "shells": return self.run_shells()
        cnt = np.bincount(self.shell); body_sh = int(cnt.argmax())
        ax = {"x": 0, "y": 1, "z": 2}[tpl["length_axis"]]; lat = {"x": 0, "y": 1, "z": 2}[tpl["lateral_axis"]]
        self.ax, self.lat = ax, lat
        bv = V[F[self.shell == body_sh]].reshape(-1, 3); lo, hi = bv.min(0)[ax], bv.max(0)[ax]; self.lo, self.L = lo, hi - lo
        # structural shells
        struct = [i for i in range(len(cnt)) if i != body_sh and cnt[i] >= tpl["limb_min_faces"]]
        # -- 1. chassis segments
        self.chassis(body_sh)
        # -- 2. limbs by the template recipe
        self.limbs(struct)
        # -- 3. detail shells
        self.detail(body_sh, struct)
        # -- 4. mounts of limbs / detail clusters
        self.mounts()
        return self.finish()


    # ---------------------------------------------------------------- shell-chain anatomy (scorpion): legs / tail are made of several source shells
    def run_shells(self):
        tpl = self.tpl; V, F = self.M["V"], self.M["F"]; ax = {"x": 0, "y": 1, "z": 2}[tpl["length_axis"]]; lat = {"x": 0, "y": 1, "z": 2}[tpl["lateral_axis"]]
        self.ax, self.lat = ax, lat; self.lo = float(V[:, ax].min()); self.L = float(V[:, ax].max() - self.lo)
        cnt = np.bincount(self.shell); n = len(cnt); cen = np.array([V[F[self.shell == i]].reshape(-1, 3).mean(0) if cnt[i] else np.zeros(3) for i in range(n)])
        cs = tpl["chassis_shell"]; cand = [i for i in range(n) if cnt[i] >= cs["min_faces"] and abs(cen[i][lat]) < cs["central_lat"] * self.L]
        body = max(cand, key=lambda i: cnt[i]); self.body_label = body; self.names = ["Chassis_Body"]; self.stations = []
        self.lab[self.shell == body] = "Chassis_Body"; used = {body}; self.limb_info = {}; self.mount_todo = []; self.pending = []
        u = lambda i: (cen[i][ax] - self.lo) / self.L
        # pincers: the big fused shells away from the axis -> same cut recipe as any limb
        pn = tpl["pincer"]
        for i in sorted([i for i in range(n) if cnt[i] >= pn["min_faces"] and i not in used], key=lambda i: cen[i][lat]):
            sc = "L" if cen[i][lat] < 0 else "R"; self.cut_limb(i, pn, f"Pincer_{sc}"); used.add(i)
        V, F = self.M["V"], self.M["F"]
        # tail: shells near the axis behind the chassis, chained by contact from the chassis
        tl = tpl["tail"]; zone = [i for i in range(n) if i not in used and cnt[i] and abs(cen[i][lat]) < tl["lat_max"] * self.L and u(i) >= tl["min_u"]]
        tail = [i for i in zone if cnt[i] >= tl["min_faces"]]
        samp = {i: np.vstack([trimesh.Trimesh(V, F[self.shell == i], process=False).sample(300), V[F[self.shell == i]].reshape(-1, 3)]) if cnt[i] > 4 else V[F[self.shell == i]].reshape(-1, 3) for i in zone + [body]}
        trees = {i: cKDTree(samp[i]) for i in samp}; depth = {body: 0}; par = {}; front = [body]
        while front:                                   # contact chain from the chassis; small shells bridge between the big segments
            nxt = []
            for a in front:
                for b in zone:
                    if b not in depth and trees[a].query(samp[b])[0].min() <= self.touch: depth[b] = depth[a] + 1; par[b] = a; nxt.append(b)
            front = nxt
        def big_parent(i):
            q = par.get(i)
            while q is not None and q != body and q not in tail: q = par.get(q)
            return q if q is not None else body
        order = sorted([i for i in tail if i in depth], key=lambda i: (depth[i], cen[i][ax]))
        nm = {body: "Chassis_Body"}
        for k, i in enumerate(order, 1): nm[i] = f"Tail_{k}"; self.lab[self.shell == i] = nm[i]; used.add(i)
        for i in order: self.mount_todo.append((nm[i], nm[i], [nm[big_parent(i)]]))
        lost = [i for i in tail if i not in depth]
        if lost: self.rep["notes"].append(f"tail shells not reachable by contact: {lost}")
        # legs: side shells grouped by position along the length axis (k-means), pieces by fraction along the leg axis
        lg = tpl["leg"]; legshells = [i for i in range(n) if i not in used and cnt[i] >= lg["min_faces"] and abs(cen[i][lat]) >= lg["lat_min"] * self.L and u(i) >= lg["min_u"]]
        for side in (-1, 1):
            sc = "L" if side < 0 else "R"; S = [i for i in legshells if np.sign(cen[i][lat]) == side]
            xs = np.array([cen[i][ax] for i in S]); k = lg["per_side"]; cen_k = np.quantile(xs, np.linspace(0.1, 0.9, k))
            for _ in range(30):
                g = np.argmin(np.abs(xs[:, None] - cen_k[None]), axis=1); cen_k = np.array([xs[g == j].mean() if (g == j).any() else cen_k[j] for j in range(k)])
            for rank, j in enumerate(np.argsort(cen_k), 1):
                G = [S[t] for t in range(len(S)) if g[t] == j]; mask = np.isin(self.shell, G)
                a, c = self.limb_axis(mask); P = self.M["V"][self.M["F"][mask]].reshape(-1, 3); pr = (P - c) @ a; t0, t1 = pr.min(), pr.max()
                names = [f"Leg_{rank}_{sc}_{x}" for x in lg["names"]]; prev = None
                self.rep["notes"].append(f"{names[0][:-4]}: shells {[int(x) for x in G]} faces {int(sum(cnt[x] for x in G))}")
                bins = [np.searchsorted(lg["cuts"], ((cen[i] - c) @ a - t0) / (t1 - t0)) for i in G]
                for b_, i in zip(bins, G): self.lab[self.shell == i] = names[b_]; used.add(i)
                capped = set()
                for q in range(len(names)):                      # a piece with no source shell: cut the nearest populated piece's biggest shell at the template station
                    if (self.lab == names[q]).any(): continue
                    donors = [d_ for d_ in range(len(names)) if (self.lab == names[d_]).any()]
                    dq = min(donors, key=lambda d_: (abs(d_ - q), -d_)); ci = min(q, dq) if q > dq else q          # boundary between q and its donor
                    ci = min(max(q if q < dq else q - 1, 0), len(lg["cuts"]) - 1)
                    dsh = max([i for i in np.unique(self.shell[self.lab == names[dq]])], key=lambda i: int((self.shell == i).sum()))
                    # station: inside the donor shell's own extent, at the template fraction of that shell
                    Pd = self.M["V"][self.M["F"][self.shell == dsh]].reshape(-1, 3); pd_ = Pd @ a; dd = float(pd_.min() + (0.5 if q > dq else 0.5) * (pd_.max() - pd_.min()))
                    side_, segs_ = self.do_split(self.shell == dsh, a, dd); sel_ = self.shell == dsh; pj = self.fcen() @ a
                    lo_l, hi_l = (names[dq], names[q]) if q > dq else (names[q], names[dq])
                    self.lab[sel_ & (pj < dd)] = lo_l; self.lab[sel_ & (pj >= dd)] = hi_l
                    self.cap_joint(lo_l, hi_l, a, dd, segs_, kind="peg", limb=True); capped.add(hi_l)
                    self.rep["notes"].append(f"{names[0][:-4]}: no source shell for {names[q]}; shell {int(dsh)} cut at its middle")
                have = [nme for nme in names if (self.lab == nme).any()]
                for q, nme in enumerate(have):
                    if nme not in capped: self.mount_todo.append((nme, nme, [have[q - 1]] if q else ["Chassis_Body"]))
                self.limb_info[f"Leg_{rank}_{sc}"] = dict(axis=a, names=have, no_mount=True)
        self.detail(body, sorted(used))
        self.heal()
        self.mounts()
        return self.finish()

    # ---------------------------------------------------------------- one part = one connected piece of plastic
    def heal(self):
        """Every part must be ONE physically connected piece.  A part whose faces fall into several islands that do not touch
        (source shells grouped by region, or detail attached by 'most close points') is re-assigned island by island: an island
        goes to the neighbouring part it really touches; one that touches no other part and is big enough becomes its own part;
        anything else stays and is reported.  Geometry is never moved, hidden or remeshed."""
        V, F = self.M["V"], self.M["F"]; tol = self.touch
        for _ in range(4):
            changed = False
            parts = [p for p in sorted(set(self.lab)) if p not in ("", "#drop")]
            samp = {}; comp = {}
            for p in parts:
                m = np.where(self.lab == p)[0]
                key = np.round(V[F[m]].reshape(-1, 3) / 1e-5).astype(np.int64)
                _, vid = np.unique(key, axis=0, return_inverse=True); vid = vid.reshape(-1, 3)
                n = int(vid.max()) + 1
                g = coo_matrix((np.ones(len(m) * 2), (np.r_[vid[:, 0], vid[:, 1]], np.r_[vid[:, 1], vid[:, 2]])), shape=(n, n))
                _, cv = connected_components(g, directed=False); fc = cv[vid[:, 0]]      # face -> vertex-connected island
                ids = np.unique(fc); pts = {}
                for c in ids:
                    sel = m[fc == c]
                    t = trimesh.Trimesh(V, F[sel], process=False)
                    pts[c] = np.vstack([t.sample(min(600, max(60, len(sel) * 3))) if len(sel) else V[F[sel]].reshape(-1, 3), V[F[sel]].reshape(-1, 3)])
                trees = {c: cKDTree(pts[c]) for c in ids}; par = {c: c for c in ids}
                def f(x):
                    while par[x] != x: par[x] = par[par[x]]; x = par[x]
                    return x
                idl = list(ids)
                for i, a in enumerate(idl):
                    for b in idl[i + 1:]:
                        if f(a) != f(b) and trees[b].query(pts[a])[0].min() <= tol: par[f(a)] = f(b)
                grp = {}
                for c in ids: grp.setdefault(f(c), []).append(c)
                area = {r: float(sum(len(m[fc == c]) for c in cs)) for r, cs in grp.items()}
                comp[p] = (m, fc, grp, area, pts); samp[p] = np.vstack([pts[c] for c in ids])
            ptree = {p: cKDTree(samp[p]) for p in parts}
            for p in parts:
                m, fc, grp, area, pts = comp[p]
                if len(grp) < 2: continue
                main = max(area, key=area.get)
                for r, cs in grp.items():
                    if r == main or r not in grp: continue
                    P = np.vstack([pts[c] for c in cs]); sel = np.concatenate([m[fc == c] for c in cs])
                    best = min(((float(ptree[q].query(P)[0].min()), q) for q in parts if q != p), default=(9e9, None))
                    if best[1] is not None and best[0] <= tol:
                        self.lab[sel] = best[1]; changed = True
                        self.rep["notes"].append(f"heal: {len(sel)} faces of {p} touched only {best[1]} -> reassigned")
                    elif len(sel) >= self.tpl["own_part_min_faces"]:
                        nm = f"{self.tpl['mount_name']}_{p}"; k = 1; base = nm
                        while (self.lab == nm).any(): k += 1; nm = f"{base}_{k}"
                        self.lab[sel] = nm; changed = True
                        self.rep["notes"].append(f"heal: {len(sel)} faces of {p} touch nothing of it -> own part {nm} (gap {best[0]:.4f})")
                        self.clusters.append(dict(shells=[], faces=len(sel), piece=best[1] or p, gap=best[0], close=0, part=nm, pts=P))
                    else:
                        self.rep["floating"].append(dict(part=p, faces=len(sel), gap=round(best[0], 4), how="UNRESOLVED island"))
                break
            if not changed: break

    # ---------------------------------------------------------------- chassis
    def chassis(self, body_sh):
        tpl = self.tpl["chassis"]; ax = self.ax; M = self.M
        body = self.shell == body_sh; n = np.zeros(3); n[ax] = 1
        # section size profile (bounding area of the section) -> snap every nominal station to the narrowest section nearby
        b = trimesh.Trimesh(M["V"], M["F"][body], process=False)
        zs = np.linspace(self.lo, self.lo + self.L, 121)[1:-1]; prof = []
        for z in zs:
            seg = trimesh.intersections.mesh_plane(b, n, n * z)
            if len(seg) == 0: prof.append(1e9); continue
            P = seg.reshape(-1, 3); o = [i for i in range(3) if i != ax]; prof.append(np.ptp(P[:, o[0]]) * np.ptp(P[:, o[1]]))
        prof = np.array(prof); stations = []
        for t in tpl["stations"]:
            z0 = self.lo + t * self.L; w = tpl["snap"] * self.L
            ix = np.where(np.abs(zs - z0) <= w)[0]; z = zs[ix[np.argmin(prof[ix])]]; stations.append(float(z))
        self.rep["notes"].append(f"chassis stations (snapped to narrowest section): {[round(s, 3) for s in stations]}")
        names = tpl["names"]; assert len(names) == len(stations) + 1
        zc = self.fcen()[:, ax]
        for k, z in enumerate(stations):
            side, segs = self.do_split(self.shell == body_sh, n, z)
            self.pending = getattr(self, "pending", []); self.pending.append(("axial", k, n.copy(), z, segs))
        zc = self.fcen()[:, ax]; zone = np.searchsorted(np.array(stations), zc)
        bm = self.shell == body_sh
        for k, nm in enumerate(names): self.lab[bm & (zone == k)] = nm
        self.stations = stations; self.names = names
        # joints between neighbouring segments; root = tpl["root"]
        ri = names.index(tpl["root"])
        for k in range(len(stations)):
            lowk, upk = names[k], names[k + 1]
            parent, child = (upk, lowk) if k + 1 <= ri else (lowk, upk)          # the piece nearer the root is the parent
            self.cap_joint(parent, child, self.pending[k][2], self.pending[k][3], self.pending[k][4], kind="peg")

    def limb_axis(self, mask):
        V = self.M["V"]; P = V[self.M["F"][mask]].reshape(-1, 3); c = P.mean(0); w, v = np.linalg.eigh(np.cov((P - c).T)); a = v[:, -1]
        cc = V[self.M["F"][self.shell == self.body_label]].reshape(-1, 3).mean(0)
        proj = (P - c) @ a
        # root = the end nearer the chassis axis (lateral axis for legs, length for claws)
        if self.tpl.get("root_by") == "distance":              # root = the end whose points lie closest to the chassis shell
            bs = V[self.M["F"][self.shell == self.body_label]].reshape(-1, 3); tb = cKDTree(bs[::max(1, len(bs) // 4000)])
            lo_end = P[proj <= np.quantile(proj, 0.12)]; hi_end = P[proj >= np.quantile(proj, 0.88)]
            if tb.query(hi_end[::max(1, len(hi_end) // 300)])[0].mean() < tb.query(lo_end[::max(1, len(lo_end) // 300)])[0].mean(): a = -a
            return a / np.linalg.norm(a), c
        d_lo = abs((c + a * proj.min() - cc)[self.lat]); d_hi = abs((c + a * proj.max() - cc)[self.lat])
        if d_hi < d_lo: a = -a
        return a / np.linalg.norm(a), c

    def limbs(self, struct):
        tpl = self.tpl["limbs"]; self.body_label = int(np.bincount(self.shell).argmax())
        cen = {s: self.M["V"][self.M["F"][self.shell == s]].reshape(-1, 3).mean(0) for s in struct}
        ax, lat = self.ax, self.lat; fwd = self.lo + self.tpl["claw_from"] * self.L
        claws = [s for s in struct if cen[s][ax] > fwd]; legs = [s for s in struct if s not in claws]
        self.limb_info = {}
        for side in (-1, 1):
            sc = "L" if side < 0 else "R"
            for rank, s in enumerate(sorted([x for x in legs if np.sign(cen[x][lat]) == side], key=lambda x: -cen[x][ax]), 1):
                self.cut_limb(s, tpl["leg"], f"Leg_{rank}_{sc}")
            for s in [x for x in claws if np.sign(cen[x][lat]) == side]:
                self.cut_limb(s, tpl["claw"], f"Pincer_{sc}")

    def cut_limb(self, s, rec, base):
        a, c = self.limb_axis(self.shell == s)
        P = self.M["V"][self.M["F"][self.shell == s]].reshape(-1, 3); pr = (P - c) @ a; t0, t1 = pr.min(), pr.max()
        names = [f"{base}_{x}" for x in rec["names"]]
        sh = trimesh.Trimesh(self.M["V"], self.M["F"][self.shell == s], process=False); tol_ = self.tpl["peg"]
        cdist = []
        for f in rec["cuts"]:                                  # nominal station, moved to the best section nearby: closed outline, widest room for a peg
            best = None
            for df in np.arange(-rec.get("snap", 0.12), rec.get("snap", 0.12) + 1e-9, 0.02):
                d_ = float(c @ a + t0 + (f + df) * (t1 - t0)); seg = trimesh.intersections.mesh_plane(sh, a, a * d_)
                if len(seg) < 3: continue
                poly, _, closed = section_polygon(seg, a, d_)
                if poly is None or poly.is_empty or closed < 0.97: continue
                g_ = poly if poly.geom_type == "Polygon" else max(poly.geoms, key=lambda g: g.area)
                sc_ = g_.exterior.distance(polylabel(g_, tolerance=2e-4)) - 0.02 * abs(df)
                if best is None or sc_ > best[0]: best = (sc_, d_)
            cdist.append(best[1] if best else float(c @ a + t0 + f * (t1 - t0)))
        cuts = [a * x for x in cdist]
        segsets = []
        for x in cuts:
            side, segs = self.do_split(self.shell == s, a, float(x @ a)); segsets.append(segs)
        fc = self.fcen(); proj = fc @ a; m = self.shell == s
        zone = np.searchsorted(np.array(cdist), proj)
        for k, nm in enumerate(names): self.lab[m & (zone == k)] = nm
        self.limb_info[base] = dict(axis=a, names=names, shell=s)
        for k in range(len(cuts)): self.cap_joint(names[k], names[k + 1], a, cdist[k], segsets[k], kind="peg", limb=True)

    # ---------------------------------------------------------------- caps and standard peg/socket
    def cap_joint(self, parent, child, n, d, segs, kind="peg", limb=False):
        """parent side and child side of the plane n.x = d get flat caps; the child gets a peg, the parent the socket tube."""
        tp = self.tpl["peg"]
        poly, (u, v, o), closed = section_polygon(segs, n, d)
        rec = dict(parent=parent, child=child, kind=kind, plane_d=d, closed_ratio=round(float(closed), 3))
        if poly is None or poly.is_empty:
            rec.update(ok=False, why="empty section"); self.rep["cuts"].append(rec); return
        # which side is the child? the one the child's faces are on
        cm = (self.lab == child); pm = (self.lab == parent)
        cs = float(np.mean(self.fcen()[cm] @ n - d)); child_up = cs > 0
        pole = polylabel(poly if poly.geom_type == "Polygon" else max(poly.geoms, key=lambda g: g.area), tolerance=1e-4)
        big = poly if poly.geom_type == "Polygon" else max(poly.geoms, key=lambda g: g.area)
        rmax = big.exterior.distance(pole); r = float(np.clip(tp["frac"] * rmax, tp["min"], tp["max"]))
        ok = rmax >= tp["min"] / 0.8
        centre = o + u * pole.x + v * pole.y
        rec.update(ok=bool(ok), radius=round(r, 4), centre=[round(float(x), 5) for x in centre], axis=[round(float(x), 4) for x in (n if child_up else -n)], inscribed=round(float(rmax), 4), area=round(float(poly.area), 5))
        self.rep["cuts"].append(rec)
        for who, upside in ((child, child_up), (parent, not child_up)):
            hole = Point(pole.x, pole.y).buffer(r + (tp["clear"] if who == parent else 0), resolution=SEG // 4) if ok else None
            poly2 = poly.difference(hole) if hole is not None else poly
            tvs, tfs, off_ = [], [], 0
            for g_ in (poly2.geoms if poly2.geom_type == "MultiPolygon" else [poly2]):
                if g_.geom_type != "Polygon" or g_.area < 1e-9: continue
                a_, b_ = trimesh.creation.triangulate_polygon(g_, engine="earcut"); tvs.append(a_); tfs.append(b_ + off_); off_ += len(a_)
            tv = np.vstack(tvs); tf = np.vstack(tfs)
            V3 = o + np.outer(tv[:, 0], u) + np.outer(tv[:, 1], v)
            out_n = -n if upside else n                       # cap faces away from its own piece, toward the mate
            if np.mean(np.cross(V3[tf[:, 1]] - V3[tf[:, 0]], V3[tf[:, 2]] - V3[tf[:, 0]]), axis=0) @ out_n < 0: tf = tf[:, ::-1]
            self.extra.setdefault(who, []).append((V3, tf))
        if ok:
            into_parent = -n if child_up else n                # from the plane into the parent
            L = tp["length"]
            # peg on the child, running from the plane into the parent; socket tube in the parent
            V1, F1 = cyl_tris(centre, into_parent, r, L, 0.0, cap_far=True)
            if V1 is not None: self.extra.setdefault(child, []).append((V1, F1))
            V2, F2 = tube_tris(centre, into_parent, r + tp["clear"], r + tp["clear"] + tp["wall"], L + tp["clear"] * 2)
            self.extra.setdefault(parent, []).append((V2, F2))
            self.joints.append(dict(parent=parent, child=child, type="peg", point=[float(x) for x in centre], axis=[float(x) for x in into_parent], radius=r, length=L, planar=True))

    # ---------------------------------------------------------------- detail shells
    def piece_samples(self, k=2500):
        V, F = self.M["V"], self.M["F"]; out = {}
        for p in sorted(set(self.lab) - {""}):
            m = self.lab == p
            if not m.any() or p == "#drop": continue
            t = trimesh.Trimesh(V, F[m], process=False)
            out[p] = np.vstack([t.sample(min(k, max(300, int(m.sum() * 3)))), V[F[m]].reshape(-1, 3)])
        return out

    def detail(self, body_sh, struct):
        tol = self.touch; V, F = self.M["V"], self.M["F"]
        small = [s for s in np.unique(self.shell) if s != body_sh and s not in struct]
        cnt_ = np.bincount(self.shell, minlength=int(self.shell.max()) + 1)
        for s in list(small):                                  # geometry noise (a stray triangle) is not a part: dropped and reported
            if cnt_[s] < self.tpl.get("min_speck_faces", 8):
                self.rep["notes"].append(f"dropped source noise shell {int(s)} ({int(cnt_[s])} face(s))"); self.lab[self.shell == s] = "#drop"; small.remove(s)
        # structural shell faces were labelled; everything else is still ""
        samp = {s: np.vstack([trimesh.Trimesh(V, F[self.shell == s], process=False).sample(400), V[F[self.shell == s]].reshape(-1, 3)]) for s in small}
        trees = {s: cKDTree(samp[s]) for s in small}
        # touch clusters among detail shells
        idx = {s: i for i, s in enumerate(small)}; r_, c_ = [], []
        for i, a in enumerate(small):
            for b in small[i + 1:]:
                if trees[b].query(samp[a])[0].min() <= tol: r_.append(idx[a]); c_.append(idx[b])
        nc, cl = connected_components(coo_matrix((np.ones(len(r_)), (r_, c_)), shape=(len(small), len(small))), directed=False)
        psamp = self.piece_samples(); ptree = {p: cKDTree(v) for p, v in psamp.items()}
        self.clusters = []
        for c in range(nc):
            mem = [small[i] for i in range(len(small)) if cl[i] == c]
            pts = np.vstack([samp[s] for s in mem]); nf = int(sum((self.shell == s).sum() for s in mem))
            best = None
            for p, t in ptree.items():
                d = t.query(pts)[0]; key = (d.min() > tol, -(d <= tol).sum() if d.min() <= tol else d.min())
                if best is None or key < best[0]: best = (key, p, float(d.min()), int((d <= tol).sum()))
            _, p, gap, ncl = best
            self.clusters.append(dict(shells=mem, faces=nf, piece=p, gap=gap, close=ncl, pts=pts))
        for cl_ in self.clusters:
            if cl_["gap"] <= tol:
                for s in cl_["shells"]: self.lab[self.shell == s] = cl_["piece"]
            elif cl_["faces"] >= self.tpl["own_part_min_faces"]:
                cen = V[F[np.isin(self.shell, cl_["shells"])]].reshape(-1, 3).mean(0)
                sd = "L" if cen[self.lat] < 0 else "R"; nm = f"{self.tpl['mount_name']}_{sd}"
                k = 1; base = nm
                while (self.lab == nm).any(): k += 1; nm = f"{base}_{k}"
                for s in cl_["shells"]: self.lab[self.shell == s] = nm
                cl_["part"] = nm
            else:
                for s in cl_["shells"]: self.lab[self.shell == s] = cl_["piece"]
                cl_["stem"] = True
                self.rep["floating"].append(dict(shells=[int(s) for s in cl_["shells"]], faces=cl_["faces"], gap=round(cl_["gap"], 4), joined_to=cl_["piece"], how="support stem"))

    # ---------------------------------------------------------------- mounts
    def nearest_pair(self, A, B):
        ta = cKDTree(A); tb = cKDTree(B); d, i = tb.query(A); j = int(np.argmin(d)); return float(d[j]), A[j], B[i[j]]

    def mounts(self):
        tp = self.tpl["peg"]; tol = self.touch; psamp = self.piece_samples()
        body_pieces = list(self.names)
        todo = []
        for base, info in self.limb_info.items():
            if "names" in info and not info.get("no_mount"): todo.append((info["names"][0], base, body_pieces))
        for cl_ in self.clusters:
            if "part" in cl_: todo.append((cl_["part"], cl_["part"], body_pieces))
        todo += getattr(self, "mount_todo", [])
        for child, base, cands in todo:
            A = psamp[child]; best = None
            for p in cands:
                d, pa, pb = self.nearest_pair(A, psamp[p])
                if best is None or d < best[0]: best = (d, pa, pb, p)
            gap, pa, pb, parent = best
            close = A[cKDTree(psamp[parent]).query(A)[0] <= tol]
            if gap <= tol and len(close) >= 6:
                point = close.mean(0)
                a_in = (pb - pa)
                # inward direction: limb axis reversed for limbs, otherwise toward the chassis surface
                info = self.limb_info.get(base)
                d_in = -info["axis"] if info is not None else (psamp[parent].mean(0) - point)
            else:
                point = pa; d_in = pb - pa
            d_in = d_in / (np.linalg.norm(d_in) + 1e-12)
            # pull the axis to point from the contact toward the inside of the parent piece
            ptri = trimesh.Trimesh(self.M["V"], self.M["F"][self.lab == parent], process=False)
            hit = None
            try:
                loc, _, _ = ptri.ray.intersects_location([point - d_in * 0.002], [d_in], multiple_hits=False)
                if len(loc): hit = loc[0]
            except Exception: hit = None
            skin = hit if hit is not None else pb
            if np.linalg.norm(skin - point) > 2 * np.linalg.norm(pb - point) + tp["length"]: skin = point      # ray crossed the body to the far wall
            L = float(np.linalg.norm(skin - point)) + tp["length"]
            m = self.lab == child
            mr = float(np.clip(tp["frac"] * 0.5 * min(np.ptp(self.M["V"][self.M["F"][m]].reshape(-1, 3), axis=0)), tp["min"], tp["max"]))
            r = mr
            # peg on the child (from the contact point inward), socket tube in the parent starting at the skin
            V1, F1 = cyl_tris(point, d_in, r, L, 0.0, cap_far=True); self.extra.setdefault(child, []).append((V1, F1))
            tube_len = tp["length"] + tp["clear"] * 2
            V2, F2 = tube_tris(skin, d_in, r + tp["clear"], r + tp["clear"] + tp["wall"], tube_len); self.extra.setdefault(parent, []).append((V2, F2))
            self.holes.setdefault(parent, []).append((skin, d_in, r + tp["clear"]))
            self.joints.append(dict(parent=parent, child=child, type="peg", point=[float(x) for x in point], socket=[float(x) for x in skin], axis=[float(x) for x in d_in], radius=r, length=L, planar=False, source_gap=round(gap, 4)))
            self.rep["mounts"].append(dict(child=child, parent=parent, source_gap=round(gap, 4), peg_length=round(L, 4), radius=round(r, 4), contact_pts=int(len(close))))
        # support stems for small floating detail
        for cl_ in self.clusters:
            if not cl_.get("stem"): continue
            p = cl_["piece"]; d, pa, pb = self.nearest_pair(cl_["pts"], psamp[p])
            v = pb - pa
            if np.linalg.norm(v) < 1e-9: continue
            Lh = float(np.linalg.norm(v)) + 0.004
            rr = float(np.clip(0.18 * min(np.ptp(cl_["pts"], axis=0)), 0.003, 0.007))
            V1, F1 = cyl_tris(pa - v / np.linalg.norm(v) * 0.002, v / np.linalg.norm(v), rr, Lh, 0.0, cap_far=True, cap_near=True)
            self.extra.setdefault(p, []).append((V1, F1))

    # ---------------------------------------------------------------- output
    def finish(self):
        M = self.M; V, N, UV, F = M["V"], M["N"], M["UV"], M["F"]
        img = np.array(M["img"].convert("RGB")); H, W, _ = img.shape
        parts = {}
        for p in sorted(set(self.lab) - {"", "#drop"}):
            m = self.lab == p
            # remove skin faces inside socket mouths
            keep = m.copy()
            if p in self.holes:
                fc = V[F].mean(1)
                for skin, d, rr in self.holes[p]:
                    rel = fc - skin; ax_ = rel @ d; rad = np.linalg.norm(rel - np.outer(ax_, d), axis=1)
                    keep &= ~(m & (rad < rr + 0.003) & (np.abs(ax_) < 0.012))
            f = F[keep]; used, inv = np.unique(f, return_inverse=True)
            vs = V[used]; ns = N[used]; uvs = UV[used]; fs = inv.reshape(-1, 3)
            # neutral plastic texel: the vertex colour nearest this piece's median colour
            px = img[np.clip(((1 - uvs[:, 1]) * (H - 1)).astype(int), 0, H - 1), np.clip((uvs[:, 0] * (W - 1)).astype(int), 0, W - 1)].astype(float)
            med = np.median(px, axis=0); neutral = uvs[int(np.argmin(np.linalg.norm(px - med, axis=1)))]
            VV, NN, UU, FF = [vs], [ns], [uvs], [fs]; off = len(vs)
            for ev, ef in self.extra.get(p, []):
                nrm = np.zeros_like(ev); tri = ev[ef]; fn = np.cross(tri[:, 1] - tri[:, 0], tri[:, 2] - tri[:, 0]); fn /= (np.linalg.norm(fn, axis=1, keepdims=True) + 1e-12)
                for k in range(3): np.add.at(nrm, ef[:, k], fn)
                nrm /= (np.linalg.norm(nrm, axis=1, keepdims=True) + 1e-12)
                VV.append(ev); NN.append(nrm); UU.append(np.tile(neutral, (len(ev), 1))); FF.append(ef + off); off += len(ev)
            parts[p] = dict(V=np.vstack(VV), N=np.vstack(NN), UV=np.vstack(UU), F=np.vstack(FF), orig_faces=int(keep.sum()), neutral=neutral.tolist())
        self.bridge(parts)
        self.parts = parts
        return parts

    def bridge(self, parts):
        """Final physical check on the finished parts (after cuts, caps, sockets): every part must be ONE connected piece.
        An island that still touches nothing of its part gets a printed support stem (a real cylinder, same as the detail stems)
        from its nearest point to the part's main body.  Nothing is moved, hidden or remeshed; stems are reported."""
        tol = self.touch; self.rep.setdefault("bridges", [])
        for p, d in parts.items():
            for _ in range(16):
                t = trimesh.Trimesh(d["V"], d["F"], process=False); t.merge_vertices(digits_vertex=5)
                cs = t.split(only_watertight=False)
                if len(cs) < 2: break
                pts = [np.vstack([c.vertices, c.sample(max(50, min(800, len(c.faces) * 3)))]) for c in cs]; tr = [cKDTree(q) for q in pts]
                n = len(cs); r, c_ = [], []
                for i in range(n):
                    for j in range(i + 1, n):
                        if tr[j].query(pts[i])[0].min() <= tol: r.append(i); c_.append(j)
                k, lab = connected_components(coo_matrix((np.ones(len(r)), (r, c_)), shape=(n, n)), directed=False) if r else (n, np.arange(n))
                if k < 2: break
                fcount = [sum(len(cs[i].faces) for i in range(n) if lab[i] == q) for q in range(k)]; mainq = int(np.argmax(fcount))
                A = np.vstack([pts[i] for i in range(n) if lab[i] == mainq]); ta = cKDTree(A)
                q = next(q for q in range(k) if q != mainq)                   # one island per pass, re-measured each time
                B = np.vstack([pts[i] for i in range(n) if lab[i] == q]); dd, ii = ta.query(B); j = int(np.argmin(dd)); pa, pb = A[ii[j]], B[j]
                v = pa - pb; L = float(np.linalg.norm(v))
                if L < 1e-9: break
                u = v / L; rr = float(np.clip(0.1 * min(np.ptp(B, axis=0).max(), 0.2), 0.003, 0.007))
                ev, ef = cyl_tris(pb - u * 0.002, u, rr, L + 0.004, 0.0, cap_far=True, cap_near=True)
                tri = ev[ef]; fn = np.cross(tri[:, 1] - tri[:, 0], tri[:, 2] - tri[:, 0]); fn /= (np.linalg.norm(fn, axis=1, keepdims=True) + 1e-12)
                nrm = np.zeros_like(ev)
                for kk in range(3): np.add.at(nrm, ef[:, kk], fn)
                nrm /= (np.linalg.norm(nrm, axis=1, keepdims=True) + 1e-12)
                off = len(d["V"]); d["V"] = np.vstack([d["V"], ev]); d["N"] = np.vstack([d["N"], nrm])
                d["UV"] = np.vstack([d["UV"], np.tile(np.array(d["neutral"]), (len(ev), 1))]); d["F"] = np.vstack([d["F"], ef + off])
                self.rep["bridges"].append(dict(part=p, gap=round(L, 4), island_faces=int(sum(len(cs[i].faces) for i in range(n) if lab[i] == q))))


def write_glb(parts, img, path, offsets=None):
    sc = trimesh.Scene()
    mat = trimesh.visual.material.PBRMaterial(baseColorTexture=img, metallicFactor=0.0, roughnessFactor=0.55)
    for name, p in sorted(parts.items()):
        V = p["V"] + (offsets or {}).get(name, 0)
        m = trimesh.Trimesh(V, p["F"], vertex_normals=p["N"], visual=trimesh.visual.TextureVisuals(uv=p["UV"], material=mat), process=False)
        sc.add_geometry(m, node_name=name, geom_name=name)
    sc.export(path)


def main(src, tplp, out):
    tpl = json.load(open(tplp)); os.makedirs(out, exist_ok=True)
    k = Kit(src, tpl); parts = k.run()
    name = tpl["name"]
    write_glb(parts, k.M["img"], os.path.join(out, f"{name}_blueprint.glb"))
    k.M["img"].save(os.path.join(out, "albedo.png"))
    rep = dict(parts={p: dict(faces=int(len(v["F"])), original_faces=v["orig_faces"]) for p, v in parts.items()}, joints=k.joints, report=k.rep, stations=k.stations,
               clusters=[{kk: vv for kk, vv in c.items() if kk != "pts"} for c in k.clusters])
    json.dump(rep, open(os.path.join(out, "blueprint.json"), "w"), indent=1, default=lambda o: o.tolist() if hasattr(o, "tolist") else str(o))
    print(f"{len(parts)} parts, {len(k.joints)} joints; cuts ok {sum(1 for c in k.rep['cuts'] if c.get('ok'))}/{len(k.rep['cuts'])}")
    for n_ in k.rep["notes"]: print(" ", n_)
    print("  mounts:", [(m["child"], m["parent"], m["source_gap"]) for m in k.rep["mounts"]])
    print("  floating detail:", k.rep["floating"])
    print("  bad cuts:", [(c["parent"], c["child"], c.get("why"), c.get("closed_ratio")) for c in k.rep["cuts"] if not c.get("ok") or c["closed_ratio"] < 0.97])


if __name__ == "__main__":
    main(*sys.argv[1:4])
