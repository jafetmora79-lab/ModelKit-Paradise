"""Stage 3 (Blender): place and build molded connectors, union pegs / subtract sockets with exact booleans.
  blender -b -P tools/mecha/nf_molded_stage3.py -- <outdir>"""
import sys, os, time, json, numpy as np, bpy
from mathutils import Vector
from mathutils.bvhtree import BVHTree
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import nf_molded_lib as L
OUT = os.path.abspath(sys.argv[sys.argv.index("--") + 1]); GREY = np.array([0.9138, 0.1995]); T0 = time.time()
def log(*a): print("[%5.0fs]" % (time.time() - T0), *a, flush=True)
R_PEG, LEN, CH, CL = 0.020, 0.070, 0.007, 0.003
bpy.ops.wm.read_factory_settings(use_empty=True)
z = np.load(os.path.join(OUT, "stage2.npz")); names = sorted({k.split("__")[0] for k in z.files})
P = {n: z[n + "__P"] for n in names}; U = {n: z[n + "__U"] for n in names}
obj = {n: L.mesh_from(n, P[n], U[n]) for n in names}
bvh = {}
def bv(n):
    if n not in bvh:
        bm_ = __import__("bmesh").new(); bm_.from_mesh(obj[n].data); bvh[n] = BVHTree.FromBMesh(bm_); bm_.free()
    return bvh[n]
fl = json.load(open(os.path.join(OUT, "flatten.json")))
SHELLS = [("Upper_Armour_1", "Upper_Frame_1"), ("Upper_Armour_2", "Upper_Frame_2"), ("Upper_Armour_3", "Upper_Frame_1"), ("Fore_Armour_1", "Fore_Frame_1"), ("Fore_Armour_2", "Fore_Frame_2")]
ORDER = ["Upper_Frame_1", "Upper_Frame_2", "Upper_Armour_1", "Upper_Armour_2", "Upper_Armour_3", "Fore_Frame_1", "Fore_Armour_1", "Fore_Frame_2", "Fore_Armour_2", "Hand"]
def fib(n):
    i = np.arange(n) + 0.5; ph = np.arccos(1 - 2 * i / n); th = np.pi * (1 + 5 ** 0.5) * i
    return np.stack([np.cos(th) * np.sin(ph), np.sin(th) * np.sin(ph), np.cos(ph)], 1)
def body_samples(Q, k=140):
    nr = np.cross(Q[:, 1] - Q[:, 0], Q[:, 2] - Q[:, 0]); ar = np.linalg.norm(nr, axis=1); nr /= np.maximum(ar, 1e-20)[:, None]
    idx = np.nonzero(ar > 1e-6)[0]; idx = idx[:: max(1, len(idx) // k)]; return Q[idx].mean(1) - nr[idx] * 0.0015
def best_pull(name, ref=None, steps=14, dstep=0.03):
    """direction along which `name` can be pulled straight out of everything assembled before it (longest collision-free travel)"""
    others = [o for o in ORDER[:ORDER.index(name)] if o in names]; sm = body_samples(P[name]); best = (-1, None)
    base = {o: sum(1 for q in sm if L.inside(bv(o), q)) for o in others}
    dirs = fib(80) if ref is None else np.concatenate([ref[None], fib(80)])
    for u in dirs:
        trav = steps * dstep
        for k in range(1, steps + 1):
            Q = sm + u * dstep * k
            if any(sum(1 for q in Q[::2] if L.inside(bv(o), q)) * 2 - base[o] > 4 for o in others): trav = dstep * (k - 1); break
        if trav > best[0] + 1e-9 or (abs(trav - best[0]) < 1e-9 and ref is not None and u @ ref > best[1] @ ref): best = (trav, u)
    return best
trav_log = {}
pegs = {n: [] for n in names}; cutters = {n: [] for n in names}; info = []
def need(kind): return LEN + 0.045
def ring_ok(bvh_, c, zv, depth, rr, xh):
    zv = np.asarray(zv) / np.linalg.norm(zv); x = np.asarray(xh, float); x = x - zv * (x @ zv); x /= np.linalg.norm(x) + 1e-12; y = np.cross(zv, x)
    for a in np.linspace(0, 2 * np.pi, 8, endpoint=False):
        if not L.inside(bvh_, c + zv * depth + (x * np.cos(a) + y * np.sin(a)) * rr): return False
    return True
LEN_FF = 0.050
def score_ff(bvh_, c, zv, xh):
    ch = L.chord(bvh_, c + np.asarray(zv) * 0.003, zv, 0.012, LEN_FF + 0.12)
    if ch < LEN_FF + 0.03: return -1
    for dep in (0.015, LEN_FF * 0.5, LEN_FF):
        if not ring_ok(bvh_, c, zv, dep, R_PEG + CL + 0.015, xh): return -1
    return ch
def score(bvh_, c, zv, xh):
    ch = L.chord(bvh_, c + np.asarray(zv) * 0.003, zv, 0.012, LEN + 0.12)
    if ch < need(0): return -1
    for dep in (0.015, LEN * 0.5, LEN):
        if not ring_ok(bvh_, c, zv, dep, R_PEG + CL + 0.03, xh): return -1
    return ch
# ---- shell pegs: one round + one keyed per armour piece, on the shell's inner (offset) surface, pointing into its frame
for s, f in SHELLS:
    Ps, Us = P[s], U[s]; cut = L.cut_faces(Ps, Us, GREY); Pf, Uf = P[f], U[f]; cf = Pf[L.cut_faces(Pf, Uf, GREY)].mean(1)
    tri = Ps[cut]; cen = tri.mean(1); nrm = np.cross(tri[:, 1] - tri[:, 0], tri[:, 2] - tri[:, 0]); ar = np.linalg.norm(nrm, axis=1); nrm /= np.maximum(ar, 1e-12)[:, None]
    d = np.concatenate([np.linalg.norm(cen[i:i + 1500, None] - cf[None], axis=2).min(1) for i in range(0, len(cen), 1500)])
    trav, pull = best_pull(s, ref=-nrm[(d < 0.008)].mean(0) / max(np.linalg.norm(nrm[(d < 0.008)].mean(0)), 1e-9))
    log(s, "best straight pull-out direction", np.round(pull, 2), "free travel", round(trav, 2))
    axis_pref = -pull                                                 # peg axis points into the frame = opposite to the pull-out direction
    cand = np.nonzero((d < 0.008) & (ar > 2e-5) & (nrm @ axis_pref > 0.6))[0]; rng = np.random.RandomState(7); cand = rng.permutation(cand)[:260]
    axis_hint = Ps.reshape(-1, 3).max(0) - Ps.reshape(-1, 3).min(0)
    good = []
    for i in cand:
        zv = axis_pref; sc = score(bv(f), cen[i], zv, axis_hint)
        if sc > 0: good.append((sc, i))
    log(s, "->", f, "candidates", len(cand), "usable", len(good)); trav_log[s] = round(float(trav), 3)
    if not good: continue
    good.sort(reverse=True); a = good[0][1]
    axis_a = axis_pref                                                  # both pegs of a piece share ONE insertion axis (parallel, or they would bind)
    far = [(score(bv(f), cen[i], axis_a, axis_hint), i) for sc, i in good if np.linalg.norm(cen[i] - cen[a]) > 0.12]
    far = sorted([x for x in far if x[0] > 0], reverse=True)
    chosen = [(a, "round"), (far[0][1], "keyed")] if far else [(a, "keyed")]      # a lone peg is keyed so it still locates the piece
    for i, kind in chosen:
        zv = axis_a; xh = cen[a] - cen[i] if kind == "keyed" and i != a else axis_hint
        poly = L.circle_poly(R_PEG) if kind == "round" else L.dkey_poly(R_PEG)
        pegs[s].append(L.place(L.peg_solid(poly, LEN, CH), cen[i], zv, xh)); cutters[f].append(L.place(L.socket_cutter(poly, LEN, CH, CL), cen[i], zv, xh))
        info.append(dict(kind=kind, child=s, parent=f, origin=[round(float(x), 4) for x in cen[i]], axis=[round(float(x), 4) for x in zv], r=R_PEG, length=LEN, chord=round(float(dict((i2, sc) for sc, i2 in good)[i]), 3)))
# ---- frame-frame: tab + round peg on the flat wall; child = second frame, parent = first frame
for pair in ("Upper_Frame_1|Upper_Frame_2", "Fore_Frame_1|Fore_Frame_2"):
    par, chi = pair.split("|"); r = fl[pair]; c = np.array(r["centre"]); n_ab = np.array(r["normal"]); zv = -n_ab          # from child (B) into parent (A)
    zv = zv / np.linalg.norm(zv)
    pc0 = P[chi][L.cut_faces(P[chi], U[chi], GREY)].reshape(-1, 3); near0 = pc0[np.linalg.norm(pc0 - c, axis=1) < 0.12][::40]
    sp = sum(L.chord(bv(par), q + zv * 0.003, zv, 0.02, 0.3) for q in near0); sn = sum(L.chord(bv(par), q - zv * 0.003, -zv, 0.02, 0.3) for q in near0)
    if sn > sp: zv = -zv                                              # the arbitrary plane normal must point from the child into the parent
    log(pair, "axis into parent", np.round(zv, 3), "chord sums", round(sp, 2), round(sn, 2))
    a1 = np.cross(zv, [0.3, 0.5, 0.8]); a1 /= np.linalg.norm(a1); a2 = np.cross(zv, a1)
    pc = P[chi][L.cut_faces(P[chi], U[chi], GREY)].reshape(-1, 3)
    good = []
    for u in np.arange(-0.14, 0.141, 0.02):
        for v in np.arange(-0.14, 0.141, 0.02):
            q = c + a1 * u + a2 * v
            dd = np.linalg.norm(pc - q, axis=1); k = dd.argmin()
            if dd[k] > 0.02: continue
            q = pc[k]                                                    # snap onto the wall
            behind = L.chord(bv(chi), q - zv * 0.003, -zv, 0.012, 0.2)
            sc = score_ff(bv(par), q, zv, a1)
            if sc > 0 and behind > 0.05 and ring_ok(bv(chi), q, -zv, 0.025, R_PEG + 0.02, a1): good.append((min(sc, 0.2) + min(behind, 0.12), q))
    log(pair, "candidates usable", len(good))
    if not good: continue
    good.sort(key=lambda g: -g[0]); q1 = good[0][1]; far = [g for g in good if np.linalg.norm(g[1] - q1) > 0.10]
    plan = [(q1, "tab")] + ([(far[0][1], "round")] if far else [])
    for q, kind in plan:
        poly = L.rect_poly(0.060, 0.026) if kind == "tab" else L.circle_poly(R_PEG)
        pegs[chi].append(L.place(L.peg_solid(poly, LEN_FF, CH), q, zv, a1)); cutters[par].append(L.place(L.socket_cutter(poly, LEN_FF, CH, CL), q, zv, a1))
        info.append(dict(kind=kind, child=chi, parent=par, origin=[round(float(x), 4) for x in q], axis=[round(float(x), 4) for x in zv], r=R_PEG, length=LEN_FF))
# ---- booleans: unions first (pegs), then differences (sockets)
def join(soups): return np.concatenate(soups) if soups else None
new = {}
for n in names:
    o = obj[n]; v0 = L.volume(o)
    if pegs[n]:
        T = join(pegs[n]); pm = L.mesh_from("pegs", T, np.tile(GREY, (len(T), 3, 1)), healing=False); o2 = L.clean_obj(L.booln(o, pm, "UNION")); log(n, "pegs +%.5f" % (L.volume(o2) - v0)); o = o2
    if cutters[n]:
        T = join(cutters[n]); cm = L.mesh_from("cut", T, np.tile(GREY, (len(T), 3, 1)), healing=False); o2 = L.clean_obj(L.booln(o, cm, "DIFFERENCE")); log(n, "sockets %.5f" % (L.volume(o2) - L.volume(o))); o = o2
    new[n] = o
out = {}
for n in names:
    Pn, Un = L.soup_of(new[n]); out[n + "__P"] = Pn; out[n + "__U"] = Un
np.savez_compressed(os.path.join(OUT, "stage3.npz"), **out); json.dump(info, open(os.path.join(OUT, "connectors.json"), "w"), indent=1); json.dump(trav_log, open(os.path.join(OUT, "pullout.json"), "w")); log("stage 3 saved,", len(info), "connectors")
