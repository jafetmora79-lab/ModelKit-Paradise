"""Shared geometric contact test used by contact_audit.py and export_production.py (needs bpy for mathutils' BVH, plus numpy).
World-space triangle meshes, area-sampled surface points, BVH nearest-surface queries. All thresholds are fractions of the bounding diagonal D."""
import numpy as np
from mathutils import Vector
from mathutils.bvhtree import BVHTree

class Contact:
    def __init__(self, W, seed=7):
        """W: name -> (verts (N,3) world, tris (M,3) int)"""
        self.names = list(W); self.W = W
        allv = np.vstack([w[0] for w in W.values()]); self.D = D = float(np.linalg.norm(allv.max(0) - allv.min(0)))
        self.EPS_N, self.SP = 0.010 * D, 0.006 * D
        self.MIN_AREA = 6 * self.SP * self.SP
        rng = np.random.default_rng(seed); self.bvh = {}; self.samp = {}; self.area = {}; self.bb = {}; self._c = {}
        for n, (v, tri) in W.items():
            self.bvh[n] = BVHTree.FromPolygons([tuple(x) for x in v], [tuple(t) for t in tri], epsilon=0.0)
            a, b, c = v[tri[:, 0]], v[tri[:, 1]], v[tri[:, 2]]
            ar = 0.5 * np.linalg.norm(np.cross(b - a, c - a), axis=1); A = float(ar.sum()); self.area[n] = A
            k = int(min(6000, max(60, A / (self.SP ** 2)))); idx = rng.choice(len(tri), size=k, p=ar / A)
            r1 = np.sqrt(rng.random(k)); r2 = rng.random(k)
            self.samp[n] = (1 - r1)[:, None] * a[idx] + (r1 * (1 - r2))[:, None] * b[idx] + (r1 * r2)[:, None] * c[idx]
            self.bb[n] = (v.min(0) - self.EPS_N, v.max(0) + self.EPS_N)

    def contact(self, a, b):
        """(min surface distance, touch area (eps_touch), near area (eps_near), unused) - symmetric, cached"""
        key = (a, b) if a < b else (b, a)
        if key in self._c: return self._c[key]
        res = (float("inf"), 0.0, 0.0, 0)
        if np.all(self.bb[a][0] <= self.bb[b][1]) and np.all(self.bb[b][0] <= self.bb[a][1]):
            da = np.array([self.bvh[b].find_nearest(Vector(p))[3] for p in self.samp[a]]); db = np.array([self.bvh[a].find_nearest(Vector(p))[3] for p in self.samp[b]])
            sa, sb = self.area[a] / len(da), self.area[b] / len(db)
            et = 0.0035 * self.D
            res = (float(min(da.min(), db.min())), 0.5 * ((da <= et).sum() * sa + (db <= et).sum() * sb), 0.5 * ((da <= self.EPS_N).sum() * sa + (db <= self.EPS_N).sum() * sb), 0)
        self._c[key] = res; return res

    def gap(self, a, b): return self.contact(a, b)[0]
    def near_area(self, a, b): return self.contact(a, b)[2]
    def linked(self, a, b): return self.near_area(a, b) >= self.MIN_AREA

    def groups(self, parts):
        """connected groups of `parts` under linked(), biggest total area first"""
        parts = list(parts); seen = []; 
        for p in parts:
            if any(p in s for s in seen): continue
            s = {p}; st = [p]
            while st:
                x = st.pop()
                for y in parts:
                    if y not in s and self.linked(x, y): s.add(y); st.append(y)
            seen.append(s)
        seen.sort(key=lambda s: -sum(self.area[p] for p in s)); return seen
