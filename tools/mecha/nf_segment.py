"""NEURAL FRAME stage 2: humanoid mecha -> numbered armor pieces (labels only; nothing is cut here). Plain numpy.

  python -I tools/mecha/nf_segment.py <analysis_dir> <kit.json> [--modules-only]

Method (see docs/NEURAL_FRAME.md):
 1. colour classes: k-means of the per-face albedo (= plastic colours, the way a hobby kit separates parts)
 2. skeleton: crotch / armpit / arm and leg axes from surface samples; neck, waist, elbow, wrist, knee, ankle at the
    narrowest cross-section near the expected place (overridable in kit.json "joints")
 3. modules: head, chest, pelvis, upper arm, forearm, hand, thigh, shin, foot by joint planes; an armor colour panel that
    straddles a joint plane goes whole to the side holding most of it
 4. panels (on the ~20k proxy): connected same-colour regions inside a module; slivers and specks merged into the
    neighbour with the longest shared border; oversized panels split by the cheapest plane (cuts prefer creases,
    concave grooves, normal-map panel lines and colour changes); piece count forced into kit.json "target"
 5. majority smoothing of borders, one connected region per label, kit.json "corrections" (merge/split/rename by number;
    set_module moves finished pieces to another module, e.g. torso-mounted shoulder pads)
 6. transfer to the full-density mesh: each face picks among the labels around its proxy face the one whose module,
    split half-spaces and colour fit it, then majority smoothing and connectivity on the full mesh
Writes labels_full.npy (one int per source triangle, glTF order), labels_proxy.npy, parts.json, parts.md, skeleton.json.
"""
import sys, os, json, math, heapq
import numpy as np

ADIR, CFGP = sys.argv[1], sys.argv[2]
MODULES_ONLY = "--modules-only" in sys.argv
cfg = json.load(open(CFGP))
prm = dict(min_frac=0.30, max_frac=2.1, sliver=0.10, colours=4, smooth=3)
prm.update(cfg.get("params", {}))
LO, HI = cfg.get("target", [58, 70])
d = np.load(os.path.join(ADIR, "analysis.npz"))
T, P, col, relief, area, cen, nrm, PV, PF, f2p = (d[k] for k in ("T", "P", "col", "relief", "area", "cen", "nrm", "PV", "PF", "f2p"))
NF, NP = len(T), len(PF)
log = lambda *a: print(*a, flush=True)

# ------------------------------------------------------------------ helpers
def adjacency(F, X):
    """face pairs sharing an edge, edge lengths, and CSR neighbour lists"""
    n = len(F)
    E = np.sort(np.concatenate([F[:, [0, 1]], F[:, [1, 2]], F[:, [2, 0]]]), 1)
    fid = np.tile(np.arange(n), 3)
    key = E[:, 0] * (F.max() + 1) + E[:, 1]
    o = np.argsort(key, kind="stable"); k = key[o]; s = k[1:] == k[:-1]
    a, b = fid[o][:-1][s], fid[o][1:][s]
    ev = E[o][:-1][s]
    ln = np.linalg.norm(X[ev[:, 0]] - X[ev[:, 1]], axis=1)
    src = np.concatenate([a, b]); dst = np.concatenate([b, a]); wl = np.concatenate([ln, ln])
    oo = np.argsort(src, kind="stable")
    ptr = np.zeros(n + 1, np.int64); np.add.at(ptr, src + 1, 1); ptr = np.cumsum(ptr)
    return a, b, ln, ptr, dst[oo], wl[oo]

def components(n, a, b, same):
    """connected components over edges (a,b) where same is True; returns component id per face"""
    c = np.arange(n); a, b = a[same], b[same]
    while True:
        m = np.minimum(c[a], c[b])
        old = c.copy()
        np.minimum.at(c, a, m); np.minimum.at(c, b, m)
        c = c[c]; c = c[c]
        if np.array_equal(c, old): return c

def kmeans(X, w, K):
    C = [X[np.argmin(X.sum(1))]]
    for _ in range(K - 1):
        D = np.min([((X - x) ** 2).sum(1) for x in C], 0); C.append(X[np.argmax(D)])
    C = np.array(C)
    for _ in range(40):
        L = np.argmin(((X[:, None] - C[None]) ** 2).sum(2), 1)
        C = np.array([np.average(X[L == k], 0, w[L == k]) for k in range(K)])
    return L, C

# ------------------------------------------------------------------ 1. colour classes
cls_full, CC = kmeans(col, area, prm["colours"])
lum = CC @ np.array([0.3, 0.59, 0.11])
FRAME = int(np.argmax(np.bincount(cls_full, weights=area)))
log("colour classes", [(np.round(CC[k] * 255).astype(int).tolist(), round(float(area[cls_full == k].sum() / area.sum()), 3)) for k in range(len(CC))], "frame", FRAME)

a0, b0, c0 = PV[PF[:, 0]], PV[PF[:, 1]], PV[PF[:, 2]]
pfn = np.cross(b0 - a0, c0 - a0); pa = np.linalg.norm(pfn, axis=1) * 0.5
pn = pfn / np.maximum(2 * pa[:, None], 1e-20); pc = (a0 + b0 + c0) / 3
EA, EB, EL, PTR, NB, NBW = adjacency(PF, PV)
hist = np.zeros((NP, len(CC))); np.add.at(hist, (f2p, cls_full), area)
prel = np.bincount(f2p, weights=area * relief, minlength=NP) / np.maximum(np.bincount(f2p, weights=area, minlength=NP), 1e-12)
for _ in range(30):                                   # proxy faces nothing maps to take their neighbours' colours
    empty = hist.sum(1) == 0
    if not empty.any(): break
    h2 = np.zeros_like(hist); np.add.at(h2, EA, hist[EB]); np.add.at(h2, EB, hist[EA]); hist[empty] = h2[empty]
pcls = np.argmax(hist, 1)
for _ in range(2):                                    # majority smoothing of the colour class
    h = np.zeros_like(hist); idx = np.arange(NP)
    np.add.at(h, (idx, pcls), 1.5 * EL.mean())
    np.add.at(h, (EA, pcls[EB]), EL); np.add.at(h, (EB, pcls[EA]), EL)
    pcls = np.argmax(h, 1)

# edge cut cost: cheap along creases, grooves, panel lines and colour changes
dih = np.arccos(np.clip((pn[EA] * pn[EB]).sum(1), -1, 1))
concave = ((pc[EB] - pc[EA]) * pn[EA]).sum(1) > 0
ECOST = EL * np.exp(-dih / 0.35) * np.where(concave, 0.5, 1.0) * np.where(pcls[EA] != pcls[EB], 0.35, 1.0) \
        * np.where(np.maximum(prel[EA], prel[EB]) > 0.04, 0.6, 1.0)

# ------------------------------------------------------------------ 2. skeleton
z0, z1 = P[:, 2].min(), P[:, 2].max(); H = z1 - z0
X, Wt = cen, area
J = {}
def zb(f): return z0 + f * H
# crotch: lowest height (above the shins) with surface on the centre line
zs = np.arange(zb(0.25), zb(0.7), 0.004 * H)
cm = np.abs(X[:, 0]) < 0.012 * H
crotch = next(z for z in zs if np.any(cm & (np.abs(X[:, 2] - z) < 0.003 * H)))
# arms: in each height slice, the outermost cluster beyond a lateral gap (A-pose)
def gaps_at(z, sgn, gap=0.012):
    """lateral gaps (midpoint x, width, mean x of everything outside it) in one height slice of one side"""
    m = (np.sign(X[:, 0]) == sgn) & (np.abs(X[:, 2] - z) < 0.005 * H)
    if m.sum() < 5: return []
    ax_ = np.sort(np.abs(X[m, 0])); g = np.diff(ax_)
    return [((ax_[k] + ax_[k + 1]) / 2, g[k], ax_[k + 1:].mean()) for k in np.where(g > gap * H)[0]]
def track_arm(sgn):
    """follow the torso/arm gap: the widest gap at 0.66 H, then the gap nearest the previous one going up and down"""
    start = zb(0.66); gs = gaps_at(start, sgn)
    assert gs, "no arm gap at 0.66 H; set joints in kit.json"
    rows = {start: max(gs, key=lambda g: g[1])}
    for dirn in (-1, 1):
        z, last = start, rows[start][0]
        while True:
            z += dirn * 0.01 * H
            gs = [g for g in gaps_at(z, sgn) if abs(g[0] - last) < 0.05 * H]
            if not gs: break
            g = min(gs, key=lambda g: abs(g[0] - last)); rows[z] = g; last = g[0]
    zz = np.array(sorted(rows)); return zz, np.array([rows[z][0] for z in zz])
def narrowest(mask, origin, dirn, t0, t1, L):
    """centre of the slab (perpendicular to dirn) with the smallest radius, searched between t0*L and t1*L"""
    best = None
    rel = X[mask] - origin; t = rel @ dirn; w = Wt[mask]
    for tt in np.linspace(t0 * L, t1 * L, 24):
        s = np.abs(t - tt) < 0.006 * H
        if s.sum() < 8: continue
        cc = np.average(rel[s], 0, w[s]); r = rel[s] - cc; r -= np.outer(r @ dirn, dirn)
        rad = np.percentile(np.linalg.norm(r, axis=1), 85)
        if best is None or rad < best[0]: best = (rad, origin + cc)
    return best
def axis_fit(m):
    c = np.average(X[m], 0, Wt[m]); u, s, vt = np.linalg.svd((X[m] - c) * np.sqrt(Wt[m])[:, None], full_matrices=False)
    dv = vt[0]; return c, (dv if dv[2] < 0 else -dv)
SK = {"height": float(H), "zmin": float(z0), "crotch": float(crotch)}
for sgn, sd in ((-1, "R"), (1, "L")):
    zz, xg = track_arm(sgn)
    armm = np.zeros(len(X), bool)
    for z, g in zip(zz, xg):
        armm |= (np.sign(X[:, 0]) == sgn) & (np.abs(X[:, 2] - z) <= 0.005 * H) & (np.abs(X[:, 0]) > g)
    c, dv = axis_fit(armm)
    zap = zz.max()
    S = c + dv * ((zap + 0.035 * H - c[2]) / dv[2])          # shoulder: on the arm axis just above the armpit
    tip = c + dv * ((X[armm] - c) @ dv).max()
    L = np.linalg.norm(tip - S)
    E = narrowest(armm, S, dv, 0.36, 0.58, L)[1]
    W_ = narrowest(armm, S, dv, 0.60, 0.76, L)[1]
    rad_ua = narrowest(armm, S, dv, 0.15, 0.30, L)[0]
    legm = (np.sign(X[:, 0]) == sgn) & (X[:, 2] < crotch) & ~armm
    c2, dl = axis_fit(legm & (X[:, 2] > zb(0.08)))
    Hp = c2 + dl * ((crotch + 0.035 * H - c2[2]) / dl[2])
    Fl = c2 + dl * ((z0 - c2[2]) / dl[2]); Ll = np.linalg.norm(Fl - Hp)
    K = narrowest(legm, Hp, dl, 0.40, 0.60, Ll)[1]
    A = narrowest(legm, Hp, dl, 0.80, 0.93, Ll)[1]
    jz = cfg.get("joints", {})
    on_axis = lambda c_, d_, z: c_ + d_ * ((z - c_[2]) / d_[2])
    if "shoulder_z" in jz: S = on_axis(c, dv, jz["shoulder_z"])
    if "elbow_z" in jz: E = on_axis(c, dv, jz["elbow_z"])
    if "wrist_z" in jz: W_ = on_axis(c, dv, jz["wrist_z"])
    if "hip_z" in jz: Hp = on_axis(c2, dl, jz["hip_z"])
    if "knee_z" in jz: K = on_axis(c2, dl, jz["knee_z"])
    if "ankle_z" in jz: A = on_axis(c2, dl, jz["ankle_z"])
    SK[sd] = dict(shoulder=S, elbow=E, wrist=W_, hand_tip=tip, hip=Hp, knee=K, ankle=A,
                  arm_gap_z=zz, arm_gap_x=xg, armpit=float(zap), r_upperarm=float(rad_ua))
centre = np.abs(X[:, 0]) < 0.5 * min(abs(SK["R"]["shoulder"][0]), abs(SK["L"]["shoulder"][0]))
up = np.array([0, 0, 1.0])
SK["neck"] = narrowest(centre, np.array([0, 0, z0]), up, 0.80, 0.90, H)[1]
SK["waist"] = narrowest(centre, np.array([0, 0, z0]), up, (crotch - z0) / H + 0.07, (min(SK["R"]["armpit"], SK["L"]["armpit"]) - z0) / H - 0.04, H)[1]
for k, v in cfg.get("joints", {}).items():           # overrides: "neck_z": z, "knee_z": z (both sides, on the limb axis), "R.elbow": [x,y,z]
    if k in ("neck_z", "waist_z"): SK[k[:-2]] = np.array([0, 0, v], float)
    elif k.endswith("_z") or k.startswith("head_halfwidth"): continue
    elif "." in k: s_, j_ = k.split("."); SK[s_][j_] = np.array(v, float)
    else: SK[k] = np.array(v, float)
for k in ("neck", "waist"): log("%-8s" % k, np.round(SK[k], 3))
for sd in ("R", "L"):
    log(sd, " ".join("%s=%s" % (j, np.round(SK[sd][j], 3).tolist()) for j in ("shoulder", "elbow", "wrist", "hip", "knee", "ankle")))

sk_out = {k: (v.tolist() if isinstance(v, np.ndarray) else v) for k, v in SK.items() if not isinstance(v, dict)}
for sd in ("R", "L"): sk_out[sd] = {k: (v.tolist() if isinstance(v, np.ndarray) else v) for k, v in SK[sd].items()}
json.dump(sk_out, open(os.path.join(ADIR, "skeleton.json"), "w"), indent=1)

# ------------------------------------------------------------------ 3. modules
MODS = ["head", "chest", "pelvis"] + [m + s for s in ("_R", "_L") for m in ("upperarm", "forearm", "hand", "thigh", "shin", "foot")]
MI = {m: i for i, m in enumerate(MODS)}
def unit(v): return v / np.linalg.norm(v)
def module_of(Q):
    m = np.full(len(Q), MI["chest"])
    zq, ax_ = Q[:, 2], np.abs(Q[:, 0])
    pel = zq < SK["waist"][2]; m[pel] = MI["pelvis"]
    for sgn, sd in ((-1, "R"), (1, "L")):
        sk = SK[sd]; me_ = np.sign(Q[:, 0]) == sgn
        xg = np.interp(zq, sk["arm_gap_z"], sk["arm_gap_x"])
        xsh = abs(sk["shoulder"][0]) - 1.0 * sk["r_upperarm"]
        arm = me_ & np.where(zq < sk["armpit"], ax_ > xg, ax_ > xsh) & (zq > sk["hand_tip"][2] - 0.02 * H)
        ne = unit(unit(sk["elbow"] - sk["shoulder"]) + unit(sk["wrist"] - sk["elbow"]))
        nw = unit(sk["wrist"] - sk["elbow"])
        fa = ((Q - sk["elbow"]) @ ne) > 0; hd = ((Q - sk["wrist"]) @ nw) > 0
        m[arm] = MI["upperarm_" + sd]; m[arm & fa] = MI["forearm_" + sd]; m[arm & fa & hd] = MI["hand_" + sd]
        leg = me_ & ~arm & (zq < SK["crotch"] + 0.01 * H)
        nk = -unit(unit(sk["knee"] - sk["hip"]) + unit(sk["ankle"] - sk["knee"]))     # points up
        th = ((Q - sk["knee"]) @ nk) > 0
        m[leg] = MI["shin_" + sd]; m[leg & th] = MI["thigh_" + sd]; m[leg & (zq < sk["ankle"][2])] = MI["foot_" + sd]
    xhead = min(abs(SK["R"]["shoulder"][0]) - SK["R"]["r_upperarm"], abs(SK["L"]["shoulder"][0]) - SK["L"]["r_upperarm"])
    m[(zq > SK["neck"][2]) & (ax_ < xhead)] = MI["head"]
    jc = cfg.get("joints", {})                        # kits whose shoulder armour rises beside the head: below head_halfwidth_top
    if "head_halfwidth" in jc:                        # only the middle (|x| < head_halfwidth) is head, the rest is chest
        m[(zq > SK["neck"][2]) & (zq < jc.get("head_halfwidth_top", 9.0)) & (ax_ >= jc["head_halfwidth"]) & (m == MI["head"])] = MI["chest"]
    return m
mod_full = module_of(cen)
mod_p = module_of(pc)

# armor panels that straddle a joint plane go whole to the side holding most of their area
comp = components(NP, EA, EB, pcls[EA] == pcls[EB])
moved = np.zeros(NP, bool); allowed = {}
hands = {MI["hand_R"], MI["hand_L"]}
for cid in np.unique(comp[pcls != FRAME]):
    f = np.where(comp == cid)[0]
    ms = np.bincount(mod_p[f], weights=pa[f], minlength=len(MODS))
    if (ms > 0).sum() < 2: continue
    big = int(np.argmax(ms))
    if ms[big] / ms.sum() >= 0.6 and big not in hands and not (set(np.nonzero(ms)[0]) & hands) and ms.sum() < prm["max_frac"] * pa.sum() / ((LO + HI) / 2):
        span = tuple(int(x) for x in np.nonzero(ms)[0])
        mod_p[f] = big; moved[f] = True; allowed[int(cid)] = span

if MODULES_ONLY:
    np.save(os.path.join(ADIR, "labels_full.npy"), mod_full)
    json.dump({"parts": []}, open(os.path.join(ADIR, "parts.json"), "w"))
    log("modules only: wrote module ids as labels"); sys.exit(0)

# ------------------------------------------------------------------ 4. panels
MODMIN = dict(head=0.25, hand=1.0)                     # small modules keep smaller pieces (relative to min_frac)
MODMIN.update(prm.get("module_min", {}))
TOT = pa.sum(); AVG = TOT / ((LO + HI) / 2); AMIN = prm["min_frac"] * AVG; AMAX = prm["max_frac"] * AVG
same = (mod_p[EA] == mod_p[EB]) & ((pcls[EA] == pcls[EB]) | np.isin(mod_p[EA], list(hands)))
lab = components(NP, EA, EB, same)
_, lab = np.unique(lab, return_inverse=True)

def region_stats(lab):
    n = lab.max() + 1
    ar = np.bincount(lab, weights=pa, minlength=n)
    diff = lab[EA] != lab[EB]
    per = np.bincount(lab[EA][diff], weights=EL[diff], minlength=n) + np.bincount(lab[EB][diff], weights=EL[diff], minlength=n)
    return ar, per

def border_table(lab, any_module=False):
    diff = (lab[EA] != lab[EB]) & ((mod_p[EA] == mod_p[EB]) | any_module)
    bt = {}
    for x, y, w in zip(lab[EA][diff], lab[EB][diff], EL[diff]):
        bt[(x, y)] = bt.get((x, y), 0) + w; bt[(y, x)] = bt.get((y, x), 0) + w
    nb = {}
    for (x, y), w in bt.items(): nb.setdefault(x, {})[y] = w
    return nb

def merge_small(lab, amin, sliver):
    while True:
        ar, per = region_stats(lab)
        comp_ = 4 * math.pi * ar / np.maximum(per ** 2, 1e-12)
        nb = border_table(lab); nba = border_table(lab, True)
        rm = np.zeros(len(ar), np.int64); rm[lab] = mod_p
        am = np.array([amin * MODMIN.get(MODS[rm[r]].split("_")[0], 1.0) for r in range(len(ar))])
        for r in nba:
            if r not in nb and ar[r] < 0.5 * am[r]: nb[r] = nba[r]      # a speck with no neighbour in its own module
        bad = [(ar[r], r) for r in range(len(ar)) if ar[r] > 0 and r in nb and (ar[r] < am[r] or (comp_[r] < sliver and ar[r] < 2.5 * am[r]))]
        if not bad: break
        bad.sort(); done = set()
        for _, r in bad:
            if r in done: continue
            cand = {k: w for k, w in nb[r].items() if k not in done}
            if not cand: continue
            tgt = max(cand, key=cand.get)
            lab[lab == r] = tgt; done |= {r, tgt}
        _, lab = np.unique(lab, return_inverse=True)
    return lab

def axes_for(module):
    nm = MODS[module]
    base = [np.array([0, 1.0, 0]), np.array([0, 0, 1.0])]          # central modules: no x cut (the mirror would undo it)
    if "_" in nm:
        sd = nm[-1]; sk = SK[sd]
        seg = {"upperarm": ("shoulder", "elbow"), "forearm": ("elbow", "wrist"), "hand": ("wrist", "hand_tip"),
               "thigh": ("hip", "knee"), "shin": ("knee", "ankle"), "foot": ("ankle", "ankle")}[nm[:-2]]
        if seg[0] != seg[1]:
            dv = unit(sk[seg[1]] - sk[seg[0]]); u = unit(np.cross(dv, [0, 1.0, 0])); v = np.cross(dv, u)
            base = [dv, u, v, np.array([0, 1.0, 0])]
    return base

def best_split(f):
    """cheapest plane cut of region faces f (cost = sum of crossed-edge costs, balance and fragment penalties)"""
    fs = set(f.tolist()); inreg = np.zeros(NP, bool); inreg[f] = True
    em = inreg[EA] & inreg[EB]; ea, eb, ec = EA[em], EB[em], ECOST[em]
    best = None
    for n in axes_for(mod_p[f[0]]):
        t = pc @ n
        qs = np.quantile(t[f], np.linspace(0.3, 0.7, 9))
        for q in qs:
            side = t > q
            cross = side[ea] != side[eb]
            cost = ec[cross].sum()
            fr = pa[f][side[f]].sum() / pa[f].sum()
            cost *= 1 + 2.5 * abs(fr - 0.5)
            if best is None or cost < best[0]: best = (cost, n, q)
    return best

def split_large(lab, amax):
    changed = True
    while changed:
        changed = False
        ar, _ = region_stats(lab)
        for r in np.argsort(-ar):
            if ar[r] <= amax: break
            f = np.where(lab == r)[0]
            if mod_p[f[0]] in hands: continue
            bs = best_split(f)
            if bs is None: continue
            _, n, q = bs
            new = lab.max() + 1
            hi_ = f[(pc[f] @ n) > q]
            lab[hi_] = new
            changed = True; break
    return lab

lab = merge_small(lab, AMIN, prm["sliver"])
lab = split_large(lab, AMAX)

def fix_connectivity(lab):
    """keep the largest connected component of each label; strays take a neighbouring label"""
    for _ in range(6):
        c = components(NP, EA, EB, lab[EA] == lab[EB])
        car = np.bincount(c, weights=pa)
        o = np.lexsort((-car[c], lab))
        main = np.full(lab.max() + 1, -1); first = np.r_[True, lab[o][1:] != lab[o][:-1]]
        main[lab[o][first]] = c[o][first]
        stray = c != main[lab]
        if not stray.any(): return lab
        for _ in range(200):
            if not stray.any(): break
            sa, sb = stray[EA], stray[EB]
            m1 = sa & ~sb; m2 = sb & ~sa
            lab[EA[m1]] = lab[EB[m1]]; stray[EA[m1]] = False
            lab[EB[m2]] = lab[EA[m2]]; stray[EB[m2]] = False
    return lab

def smooth(lab, it):
    for _ in range(it):
        nl = lab.copy()
        for k in range(NP):
            nbrs = NB[PTR[k]:PTR[k + 1]]
            ls = lab[nbrs]
            ls = ls[mod_p[nbrs] == mod_p[k]]
            if len(ls) < 2: continue
            v, cnt = np.unique(ls, return_counts=True)
            j = np.argmax(cnt)
            if v[j] != lab[k] and cnt[j] >= 2 and not (lab[k] in v and cnt[j] == cnt[v == lab[k]][0]): nl[k] = v[j]
        lab = nl
    return lab

lab = smooth(lab, prm["smooth"])
lab = fix_connectivity(lab)
lab = merge_small(lab, AMIN, prm["sliver"])
_, lab = np.unique(lab, return_inverse=True)

MINPIECES = dict(head=3); MINPIECES.update(prm.get("module_min_pieces", {}))
for mname, k in MINPIECES.items():                     # small modules still get a believable piece count
    mid = MI[mname] if mname in MI else None
    if mid is None: continue
    for _ in range(k):
        rs = np.unique(lab[mod_p == mid])
        if len(rs) >= k: break
        ar, _ = region_stats(lab); r = max(rs, key=lambda r: ar[r]); f = np.where(lab == r)[0]
        bs = best_split(f)
        if bs is None: break
        lab[f[(pc[f] @ bs[1]) > bs[2]]] = lab.max() + 1

if os.environ.get("NF_DEBUG"):
    for r in np.unique(lab[mod_p == MI["head"]]):
        f = lab == r; log("  head-touching label", r, "area cm2 %.0f" % (pa[f].sum() * 1e4), "head share %.2f" % (pa[f & (mod_p == MI["head"])].sum() / pa[f].sum()))
# symmetry: the model's right half (x < 0) is the master; the left half copies it through the mirror plane x = 0
master = pc[:, 0] <= 0
mi = np.nonzero(master)[0]; sl = np.nonzero(~master)[0]
mir = np.arange(NP)
q = pc[sl] * np.array([-1.0, 1, 1])
for s0 in range(0, len(sl), 400):
    dd = ((q[s0:s0 + 400, None, :] - pc[mi][None]) ** 2).sum(2)
    mir[sl[s0:s0 + 400]] = mi[np.argmin(dd, 1)]
LEFT = np.isin(mod_p, [MI[m] for m in MODS if m.endswith("_L")])

def mirrored(lab):
    out = lab.copy(); off = lab.max() + 1
    out[sl] = lab[mir[sl]] + np.where(LEFT[sl], off, 0)
    c = components(NP, EA, EB, out[EA] == out[EB])          # a one-sided piece and its mirror image become two pieces
    _, out = np.unique(c, return_inverse=True)
    out = merge_small(out, AMIN, prm["sliver"])
    _, out = np.unique(out, return_inverse=True)
    return out

def master_ops(lab, grow):
    """split the largest (grow) or merge the smallest (not grow) region that has master faces"""
    ar, _ = region_stats(lab)
    hasm = np.bincount(lab[master], minlength=len(ar)) > 0
    if grow:
        cand = [r for r in np.argsort(-ar) if hasm[r] and mod_p[np.argmax(lab == r)] not in hands]
        return split_large(lab, ar[cand[0]] * 0.999)
    nb = border_table(lab)
    rm = np.zeros(len(ar), np.int64); rm[lab] = mod_p
    def protected(r):
        mn = MODS[rm[r]].split("_")[0]
        return mn in MINPIECES and len(np.unique(lab[(mod_p == rm[r]) & (np.bincount(lab, minlength=len(ar))[lab] > 0)])) <= MINPIECES[mn]
    rel = lambda r: ar[r] / MODMIN.get(MODS[rm[r]].split("_")[0], 1.0)
    r = min((r for r in range(len(ar)) if r in nb and hasm[r] and not protected(r)), key=rel)
    tgt = max(nb[r], key=nb[r].get); lab[lab == r] = tgt
    _, lab = np.unique(lab, return_inverse=True)
    return lab

for _ in range(60):                                    # piece count into the target range, keeping the symmetry
    out = mirrored(lab); n = out.max() + 1
    if LO <= n <= HI: break
    lab = master_ops(lab, n < LO)
lab = out
log("pieces after mirroring:", lab.max() + 1, "| head pieces", len(np.unique(lab[mod_p == MI["head"]])))

# ------------------------------------------------------------------ 5. numbering (module order, then top to bottom) and corrections
def numbering(lab):
    n = lab.max() + 1
    m = np.array([np.bincount(mod_p[lab == r]).argmax() for r in range(n)])
    zc = np.array([np.average(pc[lab == r, 2], weights=pa[lab == r]) for r in range(n)])
    yc = np.array([np.average(pc[lab == r, 1], weights=pa[lab == r]) for r in range(n)])
    order = sorted(range(n), key=lambda r: (m[r], -round(zc[r] / (0.03 * H)), yc[r]))
    rank = np.empty(n, np.int64); rank[order] = np.arange(n)
    return rank[lab], m[order]
lab, _ = numbering(lab)
names = {}
for c in cfg.get("corrections", []):                  # piece numbers are 1-based, as on the review sheet
    if "merge" in c:
        a_ = c["merge"][0] - 1
        for b_ in c["merge"][1:]: lab[lab == b_ - 1] = a_
    elif "split" in c:
        r = c["split"] - 1; f = np.where(lab == r)[0]
        n = {"x": np.array([1.0, 0, 0]), "y": np.array([0, 1.0, 0]), "z": np.array([0, 0, 1.0])}.get(c.get("axis"))
        if n is None: _, n, q = best_split(f)
        else: q = np.quantile(pc[f] @ n, c.get("at", 0.5))
        lab[f[(pc[f] @ n) > q]] = lab.max() + 1
    elif "move" in c:                                 # {"move": n, "to": m}: same as merge [m, n]
        lab[lab == c["move"] - 1] = c["to"] - 1
    elif "rename" in c:
        names[c["rename"]] = c["name"]
_, lab = np.unique(lab, return_inverse=True)
lab, pmod = numbering(lab)
NL = lab.max() + 1
log("pieces on proxy:", NL)
if os.environ.get("NF_DEBUG"):
    for r in np.unique(lab[mod_p == MI["head"]]):
        f = lab == r; log("  after numbering: head-touching", r + 1, MODS[pmod[r]], "area cm2 %.0f" % (pa[f].sum() * 1e4))

# ------------------------------------------------------------------ 6. transfer to the full mesh
FA, FB, FL, FPTR, FNB, _ = adjacency(T, P)
def maj3(v):
    """value shared by at least two of a face's three edge neighbours (else -1)"""
    nb3 = np.full((NF, 3), -1, np.int64)
    for k in range(3):
        has = FPTR[1:] - FPTR[:-1] > k
        nb3[has, k] = v[FNB[FPTR[:-1][has] + k]]
    a_, b_, c_ = nb3[:, 0], nb3[:, 1], nb3[:, 2]
    return np.where((a_ == b_) | (a_ == c_), a_, np.where(b_ == c_, b_, -1))
for _ in range(4):
    m3 = maj3(cls_full); cls_full = np.where(m3 >= 0, m3, cls_full)
pdom = np.array([np.bincount(pcls[lab == r], weights=pa[lab == r], minlength=len(CC)).argmax() for r in range(NL)])
lmods = [set() for _ in range(NL)]
for r in range(NL):
    f = lab == r
    lmods[r] |= set(np.unique(mod_p[f]).tolist())
    for cid in np.unique(comp[f & moved]): lmods[r] |= set(allowed.get(int(cid), ()))
pnb = np.full((NP, 4), -1, np.int64); pnb[:, 0] = np.arange(NP)
for k in range(1, 4):
    has = PTR[1:] - PTR[:-1] >= k
    pnb[has, k] = NB[PTR[:-1][has] + k - 1]
cand = lab[np.where(pnb[f2p] >= 0, pnb[f2p], pnb[f2p][:, :1])]          # (NF, 4) candidate labels
score = np.zeros(cand.shape)
modok = np.zeros(cand.shape, bool)
for r in range(NL):
    hit = cand == r
    if not hit.any(): continue
    rows = np.nonzero(hit.any(1))[0]
    ok = np.isin(mod_full[rows], list(lmods[r]))
    sub = hit[rows]
    score[rows] += sub * (3.0 * ok[:, None] + 2.0 * (cls_full[rows] == pdom[r])[:, None])
score[:, 0] += 0.5
labf = cand[np.arange(NF), np.argmax(score, 1)]
alive = lambda: "%d labels" % len(np.unique(labf))
log("full transfer: scored", alive())
if os.environ.get("NF_DEBUG"):
    pa_l = np.bincount(lab, weights=pa, minlength=NL); fa_l = np.bincount(labf, weights=area, minlength=NL)
    for r in np.nonzero(fa_l < 0.6 * pa_l)[0]:
        log("  label %d proxy %.4f full %.4f  mods %s dom %d" % (r + 1, pa_l[r], fa_l[r], [MODS[m] for m in lmods[r]], pdom[r]))
# borders between two same-colour labels of one module come from plane splits: fit that plane and use it at full density
bd = lab[EA] != lab[EB]
pairs = {}
for x, y, m_ in zip(np.minimum(lab[EA], lab[EB])[bd], np.maximum(lab[EA], lab[EB])[bd], ((pc[EA] + pc[EB]) / 2)[bd]):
    pairs.setdefault((x, y), []).append(m_)
nplanes = 0
for (x, y), pts in pairs.items():
    if pdom[x] != pdom[y] or pmod[x] != pmod[y] or len(pts) < 4: continue
    pts = np.array(pts); c_ = pts.mean(0); _, sv, vt = np.linalg.svd(pts - c_)
    n_ = vt[2]
    if sv[2] / math.sqrt(len(pts)) > 0.004 * H: continue
    if (np.average(pc[lab == x], 0, pa[lab == x]) - c_) @ n_ < 0: n_ = -n_
    rows = np.nonzero((cand == x).any(1) & (cand == y).any(1))[0]
    labf[rows] = np.where((cen[rows] - c_) @ n_ > 0, x, y); nplanes += 1
log("plane-fitted borders:", nplanes, alive())

def full_smooth(labf, it=int(prm.get("diffuse", 24))):
    """blur each label's indicator over the mesh (area-weighted neighbour averaging) and take the argmax:
    removes zigzag borders and keeps straight ones straight"""
    out = labf.copy(); best = np.full(NF, -1.0)
    src = np.repeat(np.arange(NF), FPTR[1:] - FPTR[:-1])
    ang = np.arccos(np.clip((nrm[src] * nrm[FNB]).sum(1), -1, 1))
    wgt = np.exp(-ang / prm.get("crease_rad", 0.25)).astype(np.float32)   # edge-aware: little flow across creases
    deg = np.add.reduceat(wgt, FPTR[:-1])
    for c0 in range(0, NL, 12):
        cols = np.arange(c0, min(NL, c0 + 12))
        Xl = (labf[:, None] == cols[None]).astype(np.float32)
        for _ in range(it):
            Xl = (Xl + np.add.reduceat(Xl[FNB] * wgt[:, None], FPTR[:-1], axis=0)) / (1 + deg)[:, None]
        k = Xl.argmax(1); v = Xl[np.arange(NF), k]
        up = v > best; out[up] = cols[k[up]]; best[up] = v[up]
    return out
labf = full_smooth(labf)
log("after full smoothing", alive())
for _ in range(6):                                    # one connected region per label on the full mesh
    c = components(NF, FA, FB, labf[FA] == labf[FB])
    car = np.bincount(c, weights=area)
    o = np.lexsort((-car[c], labf))                   # per label, faces of the largest component first
    main = np.full(NL, -1); first = np.r_[True, labf[o][1:] != labf[o][:-1]]
    main[labf[o][first]] = c[o][first]
    stray = c != main[labf]
    if not stray.any(): break
    for _ in range(400):
        if not stray.any(): break
        sa, sb = stray[FA], stray[FB]
        m1 = sa & ~sb; m2 = sb & ~sa
        labf[FA[m1]] = labf[FB[m1]]; stray[FA[m1]] = False
        labf[FB[m2]] = labf[FA[m2]]; stray[FB[m2]] = False
log("full-mesh stray faces left:", int(stray.sum()), alive())
for _ in range(20):                                    # pieces that shrank to specks on the full mesh join a neighbour
    far = np.bincount(labf, weights=area, minlength=NL)
    small = [r for r in np.argsort(far) if 0 < far[r] < 0.35 * AMIN * MODMIN.get(MODS[pmod[r]].split("_")[0], 1.0)]
    if not small: break
    r = small[0]; m_ = (labf[FA] == r) ^ (labf[FB] == r)
    other = np.where(labf[FA][m_] == r, labf[FB][m_], labf[FA][m_])
    labf[labf == r] = np.bincount(other).argmax()
keep = np.unique(labf)                                # a label can vanish when its strays are absorbed: compact, refresh proxy labels
if len(keep) < NL:
    log("labels lost on the full mesh:", [int(k) + 1 for k in sorted(set(range(NL)) - set(keep.tolist()))])
    remap = np.full(NL, -1); remap[keep] = np.arange(len(keep)); labf = remap[labf]; pmod = pmod[keep]; pdom = pdom[keep]; NL = len(keep)
ph = np.zeros((NP, NL)); np.add.at(ph, (f2p, labf), area)
lab = np.where(ph.sum(1) > 0, ph.argmax(1), lab if lab.max() < NL else 0)

# ------------------------------------------------------------------ 7. report: volume (voxels of the proxy), neighbours
PITCH = 0.006 * H
lo = PV.min(0); gx = np.arange(lo[0], PV[:, 0].max(), PITCH); gy = np.arange(lo[1], PV[:, 1].max(), PITCH)
hits = {}
for t in range(NP):                                   # z-ray parity per (x,y) column
    tri = PV[PF[t]]
    x0, x1 = np.searchsorted(gx, [tri[:, 0].min(), tri[:, 0].max()]); y0, y1 = np.searchsorted(gy, [tri[:, 1].min(), tri[:, 1].max()])
    if x0 >= x1 or y0 >= y1: continue
    XX, YY = np.meshgrid(gx[x0:x1], gy[y0:y1], indexing="ij")
    (ax_, ay, az), (bx, by, bz), (cx, cy, cz) = tri
    den = (by - cy) * (ax_ - cx) + (cx - bx) * (ay - cy)
    if abs(den) < 1e-14: continue
    l1 = ((by - cy) * (XX - cx) + (cx - bx) * (YY - cy)) / den; l2 = ((cy - ay) * (XX - cx) + (ax_ - cx) * (YY - cy)) / den; l3 = 1 - l1 - l2
    ins = (l1 >= 0) & (l2 >= 0) & (l3 >= 0)
    for i, j, z in zip((np.nonzero(ins)[0] + x0), (np.nonzero(ins)[1] + y0), (l1 * az + l2 * bz + l3 * cz)[ins]):
        hits.setdefault((i, j), []).append(z)
vox = []
for (i, j), zl in hits.items():
    zl = sorted(zl)
    for k in range(0, len(zl) - 1, 2):
        for z in np.arange(zl[k] + PITCH / 2, zl[k + 1], PITCH): vox.append((gx[i], gy[j], z))
vox = np.array(vox)
vl = np.empty(len(vox), np.int64)
for s in range(0, len(vox), 4000):
    dd = ((vox[s:s + 4000, None, :] - pc[None, ::1, :]) ** 2).sum(2)
    vl[s:s + 4000] = lab[np.argmin(dd, 1)]
vol = np.bincount(vl, minlength=NL) * PITCH ** 3
fdiff = labf[FA] != labf[FB]
nbs = [set() for _ in range(NL)]
for x, y in set(zip(labf[FA][fdiff].tolist(), labf[FB][fdiff].tolist())): nbs[x].add(y); nbs[y].add(x)
cls_names = ["c%d" % k for k in range(len(CC))]
for k in range(len(CC)):
    r, g, b = CC[k]
    cls_names[k] = "black" if lum[k] < 0.18 else "dark grey" if lum[k] < 0.42 else "cream" if b > 0.6 else "tan" if r - b > 0.15 else "grey"
    sat = (max(r, g, b) - min(r, g, b)) / max(max(r, g, b), 1e-6)
    if sat > 0.25 and cls_names[k] in ("black", "dark grey", "grey"):     # saturated paint (blue, purple...) is not grey
        hue = (np.degrees(np.arctan2(np.sqrt(3) * (g - b), 2 * r - g - b)) + 360) % 360
        cls_names[k] = ["red", "orange", "yellow", "green", "cyan", "blue", "purple", "magenta", "red"][int((hue + 20) // 45) % 9]
# frame = dark AND unsaturated classes; every other colour is armour paint (any palette, not only Phantom's cream/tan)
cls_armour = [not (lum[k] < 0.42 and (max(CC[k]) - min(CC[k])) / max(max(CC[k]), 1e-6) <= 0.25) for k in range(len(CC))]
for c in cfg.get("corrections", []):                  # {"set_module": [n, ...], "to": "chest"}: final sheet numbers keep their place
    if "set_module" in c:
        for n_ in c["set_module"]: pmod[n_ - 1] = MI[c["to"]]
parts = []
for r in range(NL):
    f = labf == r
    m = MODS[pmod[r]]
    parts.append(dict(n=r + 1, name=names.get(r + 1, "%s_%02d" % (m, r + 1)), module=m, faces=int(f.sum()),
                      area_cm2=round(float(area[f].sum()) * 1e4, 1), volume_cm3=round(float(vol[r]) * 1e6, 1),
                      colour=cls_names[pdom[r]], armour=bool(cls_armour[pdom[r]]), centroid=np.round(np.average(cen[f], 0, area[f]), 4).tolist(),
                      neighbours=sorted(x + 1 for x in nbs[r])))
os.makedirs(ADIR, exist_ok=True)
np.save(os.path.join(ADIR, "labels_full.npy"), labf.astype(np.int32))
np.save(os.path.join(ADIR, "labels_proxy.npy"), lab.astype(np.int32))
json.dump(dict(kit=cfg.get("name"), pieces=int(NL), height=float(H), zmid=float((z0 + z1) / 2), parts=parts), open(os.path.join(ADIR, "parts.json"), "w"), indent=1)
with open(os.path.join(ADIR, "parts.md"), "w") as fo:
    fo.write("| n | module | colour | faces | area cm2 | volume cm3 | neighbours |\n|---|---|---|---|---|---|---|\n")
    for p in parts:
        fo.write("| %d | %s | %s | %d | %.1f | %.1f | %s |\n" % (p["n"], p["module"], p["colour"], p["faces"], p["area_cm2"], p["volume_cm3"], " ".join(map(str, p["neighbours"]))))
log("pieces %d  min faces %d  min volume %.1f cm3  smallest area %.1f cm2" % (NL, min(p["faces"] for p in parts), min(p["volume_cm3"] for p in parts), min(p["area_cm2"] for p in parts)))
