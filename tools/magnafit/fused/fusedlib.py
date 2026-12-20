"""Helpers for the fused-shell kits (dinosaurs, Neural Frame humanoids): registration of the existing production parts onto the master, welded face adjacency,
label cleanup (all pure numpy / mathutils; run inside Blender). Never modifies the master."""
import os, sys, json, itertools
import numpy as np
HERE = os.path.dirname(os.path.abspath(__file__)); sys.path.insert(0, os.path.join(HERE, ".."))
import bpy
from mathutils import Vector, kdtree
REPO = os.path.abspath(os.path.join(HERE, "..", "..", ".."))

def poly_arrays(me):
    n = len(me.polygons); cen = np.empty(n * 3); me.polygons.foreach_get("center", cen); cen = cen.reshape(n, 3)
    area = np.empty(n); me.polygons.foreach_get("area", area)
    return cen, area

def welded_adjacency(me, tol=1e-5):
    """face-face edge adjacency after welding vertices by position (the glTF importer splits them along UV seams). Returns (fa, fb) int arrays."""
    nv = len(me.vertices); co = np.empty(nv * 3); me.vertices.foreach_get("co", co); co = co.reshape(nv, 3)
    q = np.round(co / tol).astype(np.int64); _, inv = np.unique(q, axis=0, return_inverse=True); inv = inv.reshape(-1)
    nl = len(me.loops); lv = np.empty(nl, np.int64); me.loops.foreach_get("vertex_index", lv); wv = inv[lv]
    npoly = len(me.polygons); ls = np.empty(npoly, np.int64); lt = np.empty(npoly, np.int64); me.polygons.foreach_get("loop_start", ls); me.polygons.foreach_get("loop_total", lt)
    face_of = np.repeat(np.arange(npoly), lt); nxt = np.arange(nl) + 1; last = ls + lt - 1; nxt[last] = ls
    a = wv; b = wv[nxt]; lo = np.minimum(a, b); hi = np.maximum(a, b); key = lo.astype(np.int64) * (inv.max() + 1) + hi
    order = np.argsort(key, kind="stable"); ks = key[order]; fs = face_of[order]
    same = ks[1:] == ks[:-1]; i = np.nonzero(same)[0]
    fa, fb = fs[i], fs[i + 1]; ok = fa != fb
    wco = np.zeros((inv.max() + 1, 3)); wco[inv] = co; ek = ks[i]; ehi = ek % (inv.max() + 1); elo = ek // (inv.max() + 1); el = np.linalg.norm(wco[ehi] - wco[elo], axis=1)
    return fa[ok], fb[ok], inv, el[ok]

def register(master_obj, parts_objs):
    """uniform scale + one of 24 axis rotations + translation mapping the master onto the (assembled) production parts. Returns R, s, shift, score."""
    me = master_obj.data; mc, _ = poly_arrays(me)
    pc = np.vstack([np.array([p.center[:] for p in o.data.polygons]) for o in parts_objs])
    ext = lambda a: a.max(0) - a.min(0); ep = ext(pc); diag = float(np.linalg.norm(ep))
    rots = []
    for perm in itertools.permutations(range(3)):
        for sg in itertools.product((1, -1), repeat=3):
            R = np.zeros((3, 3))
            for i in range(3): R[i, perm[i]] = sg[i]
            if round(np.linalg.det(R)) == 1: rots.append(R)
    kd = kdtree.KDTree(len(pc))
    for i, c in enumerate(pc): kd.insert(Vector(c), i)
    kd.balance(); rng = np.random.default_rng(1); samp = rng.choice(len(mc), size=min(1500, len(mc)), replace=False); best = None
    for R in rots:
        t = mc @ R.T; et = ext(t)
        if np.max(np.abs(et / ep - (et / ep).mean())) > 0.12: continue
        s = float((ep / et).mean()); t2 = t * s; sh = (pc.min(0) + pc.max(0)) / 2 - (t2.min(0) + t2.max(0)) / 2; t2 = t2 + sh
        d = np.array([kd.find(Vector(t2[i]))[2] for i in samp]); score = float((d < 0.002 * diag).mean())
        if best is None or score > best[0]: best = (score, R, s, sh)
    return best[1], best[2], best[3], best[0], diag

def clean_labels(lab, fa, fb, nlab, area, iters=6, min_frac=0.002):
    """1) every label keeps only its largest connected component, 2) stragglers go to the majority label of their neighbours, 3) light majority smoothing of the boundary."""
    n = len(lab)
    def comps_of(mask_labels):
        # label propagation connected components over same-label edges
        same = lab[fa] == lab[fb]; a = fa[same]; b = fb[same]; par = np.arange(n)
        while True:
            m = np.minimum(par[a], par[b]); ch = (par[a] != m) | (par[b] != m)
            if not ch.any(): break
            np.minimum.at(par, a, m); np.minimum.at(par, b, m); par = par[par]
        return par
    def neigh_counts():
        cnt = np.zeros((n, nlab)); np.add.at(cnt, (fa, lab[fb]), 1.0); np.add.at(cnt, (fb, lab[fa]), 1.0); return cnt
    for _ in range(4):
        par = comps_of(None); moved = 0
        for L in range(nlab):
            idx = np.nonzero(lab == L)[0]
            if len(idx) == 0: continue
            ids, cnt = np.unique(par[idx], return_counts=True); keep = ids[np.argmax(cnt)]
            stray = idx[par[idx] != keep]
            if len(stray): lab[stray] = -1; moved += len(stray)
        for _k in range(60):
            un = np.nonzero(lab < 0)[0]
            if len(un) == 0: break
            cnt = np.zeros((n, nlab)); ok = lab[fb] >= 0; np.add.at(cnt, (fa[ok], lab[fb][ok]), 1.0); ok = lab[fa] >= 0; np.add.at(cnt, (fb[ok], lab[fa][ok]), 1.0)
            c = cnt[un]; has = c.sum(1) > 0; lab[un[has]] = c[has].argmax(1)
        if moved == 0: break
    for _ in range(iters):                       # majority smoothing: shortens and smooths the region boundaries
        cnt = neigh_counts(); tot = cnt.sum(1); own = cnt[np.arange(n), lab]; best = cnt.argmax(1)
        flip = (best != lab) & (cnt[np.arange(n), best] > own + 0.5) & (tot > 0)
        if not flip.any(): break
        lab = np.where(flip, best, lab)
    return lab
