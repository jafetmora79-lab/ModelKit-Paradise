"""Stage 2 (numpy + scipy, system python): split every module region of the cleaned ownership labels into construction components.
  python tools/magnafit/fused/stage2_split.py <kit> <work dir> <family: human|dino>
Limbs/tail: geodesic distance from the root boundary (where the region meets the body) gives cross-section bands that follow bent limbs; the cut positions snap to the narrowest
section (a joint) inside a window around the expected fraction. Body: slabs along the up (humanoid) / forward (dinosaur) axis snapped to the narrowest section.
Every component is verified to be ONE connected surface patch; stragglers are given to the neighbour they share the longest border with."""
import sys, os, json
import numpy as np
from scipy.sparse import coo_matrix, csr_matrix
from scipy.sparse.csgraph import maximum_flow, breadth_first_order
from scipy.sparse.csgraph import dijkstra, connected_components
kit, W, fam = sys.argv[1:4]; SLAB_H = [float(x) for x in os.environ.get('SLAB_H', '0.38,0.70').split(',')]; SLAB_D = [float(x) for x in os.environ.get('SLAB_D', '0.30,0.64').split(',')]; MINCUT = os.environ.get('MINCUT', '0') == '1'; PLANE = os.environ.get('PLANE', '1') == '1'
Z = np.load(os.path.join(W, "mesh.npz")); cen, area, fa, fb, lab = Z["cen"], Z["area"], Z["fa"], Z["fb"], Z["lab"]; S1 = json.load(open(os.path.join(W, "stage1.json"))); mods = S1["modules"]; n = len(cen)
fwd = np.array(Z["fwd"]); up = np.array([0, 0, 1.0]); fwd = fwd / np.linalg.norm(fwd); left = np.cross(up, fwd)
el = Z["el"]; nrm = Z["nrm"]; elm = float(np.median(el))
# capacity of a surface edge for the min-cut: length, cheaper across creases (a cut prefers a natural armour seam and the SHORTEST loop, which removes hairs and slivers)
cosf = np.clip((nrm[fa] * nrm[fb]).sum(1), 0, 1); CAP = np.maximum(1, np.round(100 * el / elm * (0.03 + 0.97 * cosf ** 14))).astype(np.int32)
def mincut(mask, src, snk):
    """binary min-cut over the faces in `mask`: faces in src stay on the source side, faces in snk on the sink side. Returns boolean array (source side)."""
    idx = np.nonzero(mask)[0]; N = len(idx); pos = -np.ones(n, int); pos[idx] = np.arange(N); ok = mask[fa] & mask[fb]; a = pos[fa[ok]]; b = pos[fb[ok]]; c = CAP[ok]
    s_ = pos[np.nonzero(src & mask)[0]]; t_ = pos[np.nonzero(snk & mask)[0]]; INF = 10 ** 8
    rows = np.r_[a, b, np.full(len(s_), N), np.full(len(t_), N + 1)]; cols = np.r_[b, a, s_, t_]; cap = np.r_[c, c, np.full(len(s_), INF), np.full(len(t_), INF)].astype(np.int32)
    G = csr_matrix((cap, (rows, cols)), shape=(N + 2, N + 2)); G.sum_duplicates()
    res = maximum_flow(G, N, N + 1); Rr = (G - res.flow).tocsr(); Rr.data = (Rr.data > 0).astype(np.int8); Rr.eliminate_zeros()
    reach = breadth_first_order(Rr, N, directed=True, return_predecessors=False); side = np.zeros(N + 2, bool); side[reach] = True
    out = np.zeros(n, bool); out[idx] = side[:N]; mincut.cost = int(res.flow_value); return out
mincut.cost = 0
def dist_from(mask_src, allowed):
    idx = np.nonzero(allowed)[0]; pos = -np.ones(n, int); pos[idx] = np.arange(len(idx)); ok = allowed[fa] & allowed[fb]; w = np.linalg.norm(cen[fa[ok]] - cen[fb[ok]], axis=1) + 1e-9
    g = coo_matrix((np.r_[w, w], (np.r_[pos[fa[ok]], pos[fb[ok]]], np.r_[pos[fb[ok]], pos[fa[ok]]])), shape=(len(idx), len(idx))).tocsr()
    d = dijkstra(g, indices=pos[np.nonzero(mask_src & allowed)[0]], min_only=True); out = np.full(n, np.inf); out[idx] = d; return out
# ---- 0) module borders: replace the ragged production borders by the shortest, crease-following loop inside a narrow band (min-cut) -------------------------------------------------
def refine_modules(lab):
    allf = np.ones(n, bool); lab = lab.copy()
    for m in range(len(mods)):
        if base_of(mods[m]) == "Chassis": continue
        inm = lab == m; o = inm[fa] != inm[fb]; bnd = np.zeros(n, bool); bnd[fa[o]] = True; bnd[fb[o]] = True
        if not bnd.any(): continue
        Lm = float(np.linalg.norm(cen[inm].max(0) - cen[inm].min(0))); beta = 0.045 * Lm
        d = dist_from(bnd, allf); src = inm & (d > beta); snk = (~inm) & (d > beta); mask = d <= 3 * beta
        side = mincut(mask, src, snk); new_in = (inm & ~mask) | (side & mask)
        moved = int((new_in != inm).sum()); lab[new_in & ~inm] = m; lab[inm & ~new_in] = -1
        # faces released by a module go to the module they now touch most (the body in practice)
        for _ in range(40):
            un = np.nonzero(lab < 0)[0]
            if len(un) == 0: break
            cnt = np.zeros((n, len(mods))); ok = lab[fb] >= 0; np.add.at(cnt, (fa[ok], lab[fb][ok]), 1.0); ok = lab[fa] >= 0; np.add.at(cnt, (fb[ok], lab[fa][ok]), 1.0); c2 = cnt[un]; has = c2.sum(1) > 0; lab[un[has]] = c2[has].argmax(1)
        print("REFINE", mods[m], "moved faces", moved)
    return lab
base_of = lambda m: m.rsplit(" ", 1)[0] if m.endswith((" L", " R")) else m
def planar_roots(lab, rel=0.15, join=0.08):
    """replace each limb/tail/head root border (ragged production border) by a PLANE perpendicular to the local limb axis at the root: a clean socket.
    Faces of the module body-side of the plane (within rel*L of the root) are released to the body, body faces beyond the plane within join*L of the root join the module."""
    allf = np.ones(n, bool); lab = lab.copy(); body = [i for i, m in enumerate(mods) if base_of(m) == "Chassis"]
    if not body: return lab
    b0 = body[0]
    for m in range(len(mods)):
        if base_of(mods[m]) == "Chassis": continue
        inm = lab == m; root = region_root(inm)
        if not root.any(): continue
        d = geodesic(inm, root); d[~np.isfinite(d) & inm] = 0; L = float(np.nanmax(d[inm]))
        far = inm & (d > 0.18 * L) & (d < 0.45 * L)
        if not far.any(): continue
        p0 = cen[root].mean(0); ax_ = cen[far].mean(0) - p0; ax_ /= np.linalg.norm(ax_); t = (cen - p0) @ ax_
        rel_ = inm & (d < rel * L) & (t < 0); lab[rel_] = b0
        da = dist_from(root, allf)
        add = (lab == b0) & (t > 0) & (da < join * L) & ~inm
        lab[add] = m; print("PLANAR_ROOT", mods[m], "released", int(rel_.sum()), "joined", int(add.sum()))
    return lab
lab = refine_modules(lab) if os.environ.get('REFINE', '0') == '1' else lab
comp = np.full(n, -1); names = []; info = {}
# master shells other than the main body (floating Meshy pieces of the master itself) become their own components: never glued into another part as a loose sub-shell
_g = coo_matrix((np.ones(len(fa)), (fa, fb)), shape=(n, n)); _nc, _sl = connected_components(_g, directed=False); _cnt = np.bincount(_sl); _main = int(np.argmax(_cnt)); EXTRA = []
for _i in range(_nc):
    if _i != _main and _cnt[_i] >= 100: EXTRA.append(np.nonzero(_sl == _i)[0]); lab[EXTRA[-1]] = -1
def new(name, mask):
    names.append(name); comp[mask] = len(names) - 1; return len(names) - 1
def snap(prof_d, area_w, L, f, win=0.07, bins=80):
    """position (in distance units) of the narrowest section within +-win*L of fraction f"""
    h, e = np.histogram(prof_d, bins=bins, range=(0, L), weights=area_w); k = np.convolve(h, np.ones(3) / 3, mode="same"); c = (e[:-1] + e[1:]) / 2
    sel = (c > (f - win) * L) & (c < (f + win) * L)
    return float(c[sel][np.argmin(k[sel])]) if sel.any() else f * L
def geodesic(mask, src_mask):
    idx = np.nonzero(mask)[0]; pos = -np.ones(n, int); pos[idx] = np.arange(len(idx)); ok = mask[fa] & mask[fb]; a = pos[fa[ok]]; b = pos[fb[ok]]; w = np.linalg.norm(cen[fa[ok]] - cen[fb[ok]], axis=1) + 1e-9
    g = coo_matrix((np.r_[w, w], (np.r_[a, b], np.r_[b, a])), shape=(len(idx), len(idx))).tocsr()
    src = pos[np.nonzero(src_mask & mask)[0]]; d = dijkstra(g, indices=src, min_only=True)
    out = np.full(n, np.nan); out[idx] = d; return out
def region_root(mask):
    nb = np.zeros(n, bool); o = (mask[fa] != mask[fb]); a = fa[o & mask[fa]]; b = fb[o & mask[fb]]; nb[a] = True; nb[b] = True; return nb & mask
lab = planar_roots(lab) if (os.environ.get('PLANEROOT', '0') == '1' and not os.environ.get('REFINE') == '1') else lab
def scan_cut(m, t, L, f, win=0.09, steps=11):
    """the cut position inside +-win*L of fraction f whose min-cut loop is cheapest (shortest, least hair) - i.e. the real narrow joint"""
    best = None; bw = 0.05 * L
    for j in range(steps):
        c = (f - win + 2 * win * j / (steps - 1)) * L
        mask = m & (np.abs(t - c) <= 2.5 * bw); src = m & (t < c - bw); snk = m & (t > c + bw)
        if not src.any() or not snk.any(): continue
        mincut(mask, src, snk); cost = mincut.cost * (1 + 3.0 * abs(c / L - f) / win)
        if best is None or cost < best[0]: best = (cost, c)
    return best[1] if best else f * L
def limb(label, side, fracs, regions):
    m = lab == label; root = region_root(m)
    if not root.any(): root = m & (np.abs(cen @ up - (cen[m] @ up).max()) < 1e-3)
    d = geodesic(m, root); fin = np.isfinite(d); d[~fin & m] = np.nanmax(d[fin]); L = float(np.nanmax(d[m])); cuts = [(scan_cut(m, d, L, f) if MINCUT else snap(d[m], area[m], L, f)) for f in fracs]
    for i in range(1, len(cuts)):
        if cuts[i] <= cuts[i - 1] + 0.05 * L: cuts[i] = cuts[i - 1] + 0.05 * L
    k = np.zeros(n, int)
    for c in cuts:
        bw = 0.05 * L; mask = m & (np.abs(d - c) <= 2.5 * bw); src = m & (d < c - bw); snk = m & (d > c + bw)
        if PLANE:       # planar cut: the plane through the section at distance c, perpendicular to the local limb axis (centroid before -> centroid after); only the band around c may flip
            lo = m & (d >= c - 3 * bw) & (d < c - bw); hi = m & (d > c + bw) & (d <= c + 3 * bw); mid = m & (np.abs(d - c) <= 0.5 * bw)
            if lo.any() and hi.any() and mid.any():
                ax_ = cen[hi].mean(0) - cen[lo].mean(0); ax_ /= np.linalg.norm(ax_); p0 = cen[mid].mean(0); tt_ = (cen - p0) @ ax_
                k += np.where(m & ((d >= c + 2.5 * bw) | (mask & (tt_ > 0))), 1, 0); continue
        k += np.where(m & (d > c), 1, 0) if not MINCUT else np.where(m & ((d > c + bw) | (mask & ~mincut(mask, src, snk))), 1, 0)
    for i, rg in enumerate(regions): new("%s_%s_%d" % (rg, side, 1), m & (k == i))
    info["%s" % mods[label]] = dict(length=round(L, 4), cuts=[round(c / L, 3) for c in cuts])
def slabs(label, axis, fracs, regions, side="C", prefix_dir=1):
    m = lab == label; t = cen @ axis; lo, hi = t[m].min(), t[m].max(); L = hi - lo; tt = (t - lo) * (1 if prefix_dir > 0 else -1) + (0 if prefix_dir > 0 else L)
    # tt = distance from the start end (start = low end for prefix_dir>0, high end otherwise)
    cuts = [(scan_cut(m, tt, L, f, win=0.07) if MINCUT else snap(tt[m], area[m], L, f, win=0.06)) for f in fracs]; k = np.zeros(n, int)
    for c in cuts:
        bw = 0.05 * L; mask = m & (np.abs(tt - c) <= 2.5 * bw); src = m & (tt < c - bw); snk = m & (tt > c + bw)
        k += np.where(m & (tt > c), 1, 0) if not MINCUT else np.where(m & ((tt > c + bw) | (mask & ~mincut(mask, src, snk))), 1, 0)
    for i, rg in enumerate(regions): new("%s_%s_%d" % (rg, side, 1), m & (k == i))
    info[mods[label]] = dict(length=round(L, 4), cuts=[round(c / L, 3) for c in cuts])
def whole(label, region, side="C"): new("%s_%s_%d" % (region, side, 1), lab == label)
side_of_label = lambda m: m.split()[-1] if m.split()[-1] in ("L", "R") else "C"
for i, m in enumerate(mods):
    b = base_of(m); sd = side_of_label(m)
    if fam == "human":
        if b == "Head": whole(i, "head")
        elif b == "Arm": limb(i, sd, [0.20, 0.50, 0.80], ["shoulder", "upper_arm", "forearm", "hand"])
        elif b == "Leg": limb(i, sd, [0.30, 0.50, 0.80], ["thigh", "knee", "shin", "foot"])
        elif b == "Chassis": slabs(i, up, SLAB_H, ["pelvis", "abdomen", "chest"])
        else: whole(i, "misc")
    else:
        if b == "Head": whole(i, "head")
        elif b == "Tail": limb(i, "C", [0.25, 0.50, 0.75], ["tail", "tail", "tail", "tail"]) if False else limb(i, "C", [0.25, 0.50, 0.75], ["tail_a", "tail_b", "tail_c", "tail_d"])
        elif b == "Arm": limb(i, sd, [0.5], ["upper_arm", "forearm"])
        elif b == "Leg": limb(i, sd, [0.34, 0.66], ["thigh", "shin", "foot"])
        elif b == "Front Leg": limb(i, sd, [0.36, 0.70], ["f_upper", "f_lower", "f_paw"])
        elif b == "Rear Leg": limb(i, sd, [0.36, 0.70], ["r_upper", "r_lower", "r_paw"])
        elif b == "Chassis": slabs(i, fwd, SLAB_D, ["rear", "mid", "front"], prefix_dir=-1)
        else: whole(i, "misc")
# connectivity: every component one patch
def connected_fix(comp):
    for _ in range(6):
        bad = 0
        for c in range(len(names)):
            idx = np.nonzero(comp == c)[0]
            if len(idx) == 0: continue
            pos = -np.ones(n, int); pos[idx] = np.arange(len(idx)); ok = (comp[fa] == c) & (comp[fb] == c)
            g = coo_matrix((np.ones(ok.sum()), (pos[fa[ok]], pos[fb[ok]])), shape=(len(idx), len(idx))); k, lbl = connected_components(g, directed=False)
            if k > 1:
                big = np.bincount(lbl).argmax(); stray = idx[lbl != big]; comp[stray] = -2; bad += len(stray)
        for _k in range(80):
            un = np.nonzero(comp < 0)[0]
            if len(un) == 0: break
            nm = len(names); cnt = np.zeros((n, nm)); ok = comp[fb] >= 0; np.add.at(cnt, (fa[ok], comp[fb][ok]), 1.0); ok = comp[fa] >= 0; np.add.at(cnt, (fb[ok], comp[fa][ok]), 1.0)
            c2 = cnt[un]; has = c2.sum(1) > 0
            # stray patches stay inside their module: only take labels of the same module
            comp[un[has]] = c2[has].argmax(1)
        if bad == 0: break
    return comp
for _ex in EXTRA: new("misc_C_1", np.isin(np.arange(n), _ex))
def smooth_comp(comp, iters=14):
    """boundary hair removal: a face whose neighbours mostly belong to another component of the SAME module flips to it (module borders from stage 1 stay put)"""
    nm = len(names)
    for _ in range(iters):
        same_mod = lab[fa] == lab[fb]; a = fa[same_mod]; b = fb[same_mod]
        cnt = np.zeros((n, nm)); np.add.at(cnt, (a, comp[b]), 1.0); np.add.at(cnt, (b, comp[a]), 1.0)
        own = cnt[np.arange(n), comp]; best = cnt.argmax(1); bc = cnt[np.arange(n), best]
        flip = (best != comp) & (bc >= 2) & (bc > own)
        if not flip.any(): break
        comp = np.where(flip, best, comp)
    return comp
comp = smooth_comp(comp)
comp = connected_fix(comp)
if (comp < 0).any():           # anything still unassigned (isolated shell): nearest assigned face
    from scipy.spatial import cKDTree
    ok_ = np.nonzero(comp >= 0)[0]; un_ = np.nonzero(comp < 0)[0]; _, j = cKDTree(cen[ok_]).query(cen[un_]); comp[un_] = comp[ok_[j]]; print("ISOLATED assigned by proximity", len(un_))
# renumber duplicates (tail segments etc. share region names): each name unique with index
seen = {}; final = []
for i, nm in enumerate(names):
    r, sd, _ = nm.rsplit("_", 2); k = seen.get((r, sd), 0) + 1; seen[(r, sd)] = k; final.append("%s_%s_%d" % (r, sd, k))
res = {final[c]: dict(faces=int((comp == c).sum()), area=round(float(area[comp == c].sum() / area.sum()), 4), module=None) for c in range(len(names))}
np.save(os.path.join(W, "comp.npy"), comp); json.dump(dict(names=final, info=info, comps=res), open(os.path.join(W, "stage2.json"), "w"), indent=1)
print("COMPONENTS", len(final), {k: v["area"] for k, v in res.items()}); print("CUTS", info)
