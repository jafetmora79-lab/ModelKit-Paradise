"""cKDTree built on mathutils.kdtree (Blender). Supports what kitpipe uses: cKDTree(points), .query(x) -> (dist, index), .query_pairs(r, output_type="ndarray")."""
import numpy as np
from mathutils import kdtree as _kd


class cKDTree:
    def __init__(self, data):
        self.data = np.asarray(data, dtype=float)
        self.n = len(self.data)
        self._t = _kd.KDTree(self.n)
        for i, p in enumerate(self.data):
            self._t.insert((float(p[0]), float(p[1]), float(p[2])), i)
        self._t.balance()

    def query(self, x, k=1):
        x = np.asarray(x, dtype=float)
        if x.ndim == 1:
            _, i, d = self._t.find((float(x[0]), float(x[1]), float(x[2])))
            return d, i
        d = np.empty(len(x)); idx = np.empty(len(x), dtype=int)
        for j, p in enumerate(x):
            _, i, dd = self._t.find((float(p[0]), float(p[1]), float(p[2])))
            d[j] = dd; idx[j] = i
        return d, idx

    def query_pairs(self, r, output_type="set"):
        out = []
        for i, p in enumerate(self.data):
            for _, j, _d in self._t.find_range((float(p[0]), float(p[1]), float(p[2])), r):
                if j > i:
                    out.append((i, j))
        if output_type == "ndarray":
            return np.array(out, dtype=int).reshape(-1, 2)
        return set(out)
