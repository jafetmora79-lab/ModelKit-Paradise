"""Offline software renderer for manual diagrams (flat ivory shading, ink outline, orange highlight).
Geometry comes from the Godot exporter (game space, Y up). Rasteriser: numba (the supplied r.cpp ported 1:1)."""
import hashlib, os
import numpy as np
from numba import njit
from PIL import Image

INK = (27, 44, 62)
SHADE_LIGHT = (-.42, -.75, .55)


@njit(cache=True)
def _draw(p, tri, W, H, z, img, ident, color):
    for i in range(len(tri) // 3):
        a = p[tri[i * 3]]; b = p[tri[i * 3 + 1]]; c = p[tri[i * 3 + 2]]
        X = b[0] - a[0]; Y = b[1] - a[1]; U = c[0] - a[0]; V = c[1] - a[1]; D = X * V - Y * U
        if abs(D) < .00001:
            continue
        y0 = max(0, int(min(a[1], b[1], c[1]))); y1 = min(H - 1, int(max(a[1], b[1], c[1])))
        x0 = max(0, int(min(a[0], b[0], c[0]))); x1 = min(W - 1, int(max(a[0], b[0], c[0])))
        for y in range(y0, y1 + 1):
            for x in range(x0, x1 + 1):
                s = ((x - a[0]) * V - (y - a[1]) * U) / D; t = ((y - a[1]) * X - (x - a[0]) * Y) / D; h = 1 - s - t
                if min(s, t, h) < -.00001:
                    continue
                d = s * b[2] + t * c[2] + h * a[2]
                if d < z[y, x]:
                    continue
                z[y, x] = d; l = s * b[3] + t * c[3] + h * a[3]
                for j in range(3):
                    v = int(l * ((color >> (16 - j * 8)) & 255)); img[y, x, j] = 0 if v < 0 else (255 if v > 255 else v)
                img[y, x, 3] = ident


def norm(a):
    return a / np.linalg.norm(a)


class Scene:
    """Parts of one kit in game space. Validates every index range before it reaches the native-speed loop."""

    def __init__(self, man, bin_bytes):
        self.mesh = {}
        self.bad = []
        for name, p in man["parts"].items():
            n = p["verts"]; m = p["tris"] * 3; off = p["offset"]
            end = off + n * 12 * 2 + m * 4
            if n <= 0 or m <= 0 or end > len(bin_bytes):
                self.bad.append(name); continue
            v = np.frombuffer(bin_bytes, "<f4", n * 3, off).reshape(-1, 3)
            nr = np.frombuffer(bin_bytes, "<f4", n * 3, off + n * 12).reshape(-1, 3)
            t = np.frombuffer(bin_bytes, "<i4", m, off + n * 24).astype("i")
            if t.min() < 0 or t.max() >= n or not np.isfinite(v).all():
                self.bad.append(name); continue
            self.mesh[name] = (v.astype("f"), nr.astype("f"), t)
        if self.bad:
            raise ValueError("invalid geometry in parts: %s" % self.bad)
        allp = np.concatenate([m[0] for m in self.mesh.values()])
        self.lo = allp.min(0); self.hi = allp.max(0)
        self.diag = float(np.linalg.norm(self.hi - self.lo))


class View:
    """A rendered diagram: image plus the projection, so model points can be mapped to the picture."""

    def __init__(self, img, R, mn, sc, z=None, ident=None):
        self.img = img; self.R = R; self.mn = mn; self.sc = sc; self.z = z; self.ident = ident

    def pt(self, p):
        return ((np.array(p) @ self.R - self.mn) * self.sc + 6)[:2]

    def depth(self, p):
        return float((np.array(p) @ self.R)[2])


def frame(fwd, side, up=(0, 1, 0)):
    """Camera direction (towards the viewer) from the model's own frame: fwd, side = +1 own right / -1 own left, up."""
    return None


def render(scene, keys, hi=(), cam=(.45, .45, -1), shift=None, size=950, grey=(), want_z=False, colors=None, focus=None):
    shift = shift or {}
    z = norm(np.array(cam, float)); x = norm(np.cross([0, 1, 0], z)); y = np.cross(x, z)
    R = np.array([x, y, z]).T
    P = {k: (scene.mesh[k][0] + np.array(shift.get(k, (0, 0, 0)), float)) @ R for k in keys}
    allp = np.concatenate([P[k] for k in (focus or keys)]); mn = allp.min(0)
    sc = size / max(np.ptp(allp, axis=0)[:2].max(), 1e-6)
    w, h = (np.ptp(allp, axis=0)[:2] * sc + 12).astype(int)
    w = max(int(w), 8); h = max(int(h), 8)
    Z = np.full((h, w), -1e7, "f"); im = np.zeros((h, w, 4), "B")
    ldir = R @ norm(np.array(SHADE_LIGHT))
    for i, k in enumerate(keys):
        _, ns, tr = scene.mesh[k]
        pts = (P[k] - mn) * sc + 6
        lit = .73 + .27 * (ns @ ldir)
        p = np.ascontiguousarray(np.c_[pts, lit], "f")
        col = (colors or {}).get(k) or (0xff862b if k in hi else (0xc9d4dc if k in grey else 0xe2edf4))
        _draw(p, tr, int(w), int(h), Z, im, i + 1, col)
    A = im[:, :, 3]; edge = np.zeros_like(A, bool)
    for ax in (0, 1):
        e = (np.roll(A, 1, ax) != A) | (abs(Z - np.roll(Z, 1, ax)) > size * .033)
        edge |= e | np.roll(e, -1, ax)
    edge[0, :] = edge[-1, :] = False; edge[:, 0] = edge[:, -1] = False     # np.roll wraps: no false outline where a close-up crops the model
    ident = A.copy()
    im[edge, :3] = INK; im[:, :, 3] = 255 * ((A > 0) | edge)
    return View(Image.fromarray(im), R, mn, sc, Z if want_z else None, ident)


def visible_fraction(scene, keys, k, cam, shift=None, size=260):
    """Share of part k's pixels that stay visible among `keys` (occlusion check) relative to k drawn alone."""
    v = render(scene, keys, (), cam, shift, size)
    idx = list(keys).index(k) + 1
    vis = int((v.ident == idx).sum())
    # same projection, k alone
    z = norm(np.array(cam, float)); x = norm(np.cross([0, 1, 0], z)); y = np.cross(x, z); R = np.array([x, y, z]).T
    pts = (scene.mesh[k][0] + np.array((shift or {}).get(k, (0, 0, 0)), float)) @ R
    allp = np.concatenate([(scene.mesh[q][0] + np.array((shift or {}).get(q, (0, 0, 0)), float)) @ R for q in keys])
    mn = allp.min(0); sc = size / max(np.ptp(allp, axis=0)[:2].max(), 1e-6)
    w, h = (np.ptp(allp, axis=0)[:2] * sc + 12).astype(int)
    Z = np.full((h, w), -1e7, "f"); im = np.zeros((h, w, 4), "B")
    ldir = R @ norm(np.array(SHADE_LIGHT)); ns = scene.mesh[k][1]
    p = np.ascontiguousarray(np.c_[(pts - mn) * sc + 6, .73 + .27 * (ns @ ldir)], "f")
    _draw(p, scene.mesh[k][2], int(w), int(h), Z, im, 1, 0xe2edf4)
    alone = int((im[:, :, 3] > 0).sum())
    return vis / max(alone, 1), vis
