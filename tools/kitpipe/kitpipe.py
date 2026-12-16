#!/usr/bin/env python3
"""kitpipe - semi-automatic model-kit planning from ONE Meshy GLB.   (stages 1-4 implemented; see README.md)

  python kitpipe.py analyze  model.glb  work/NAME            # islands + contacts  (needs bpy; run once per GLB)
  python kitpipe.py classify work/NAME  quadruped [--forward -x]   # template -> kit.config.json  (no bpy, instant)
  python kitpipe.py report   work/NAME                       # text summary + validation flags
  python kitpipe.py preview  model.glb work/NAME out_prefix  # exploded preview PNGs (needs bpy)

kit.config.json is the SAVED state: template, forward axis, per-island overrides, painter regions. Re-running classify
re-applies it, so manual corrections are never lost. The source GLB is only ever read.
"""
import time, sys, os, json, hashlib, math, argparse
from collections import Counter

HERE = os.path.dirname(os.path.abspath(__file__))


def sha(path):
    return hashlib.sha256(open(path, "rb").read()).hexdigest()


# ------------------------------------------------------------------ stage 1: analyze (bpy)
def weld_islands(glb):
    """Import the GLB (read-only), weld duplicate verts, return (bm, islands sorted by face count). Deterministic: same order every run."""
    import bpy, bmesh
    bpy.ops.wm.read_factory_settings(use_empty=True)
    bpy.ops.import_scene.gltf(filepath=glb)
    o = [x for x in bpy.data.objects if x.type == "MESH"][0]
    bm = bmesh.new(); bm.from_mesh(o.data)
    bmesh.ops.remove_doubles(bm, verts=bm.verts, dist=1e-5)
    bm.verts.ensure_lookup_table(); bm.faces.ensure_lookup_table()
    seen, comps = set(), []
    for f in bm.faces:
        if f.index in seen: continue
        st, fs = [f], []; seen.add(f.index)
        while st:
            c = st.pop(); fs.append(c)
            for e in c.edges:
                for n in e.link_faces:
                    if n.index not in seen: seen.add(n.index); st.append(n)
        comps.append(fs)
    comps.sort(key=lambda c: -len(c))
    return o, bm, comps


def fit_ring(P):
    """Geometric circle validation (size-independent). Tries each principal axis as the ring/cylinder axis, fits a circle to the cross-section
    (Kasa fit) and scores how round the rim really is. Returns None if no axis gives a round rim."""
    import numpy as np
    if len(P) < 40: return None
    c0 = P.mean(0); Q = P - c0; ev, evec = np.linalg.eigh(Q.T @ Q / len(Q)); best = None; alts = []
    for k in range(3):
        ax = evec[:, k]; u, v = [evec[:, j] for j in range(3) if j != k]
        x, y, h = Q @ u, Q @ v, Q @ ax
        A = np.c_[2 * x, 2 * y, np.ones(len(x))]; sol = np.linalg.lstsq(A, x * x + y * y, rcond=None)[0]
        cx, cy = sol[0], sol[1]; r = np.hypot(x - cx, y - cy); R = float(r.max())
        rim = r > 0.8 * R
        if rim.sum() < 12: continue
        circ = float(1 - r[rim].std() / r[rim].mean() * 3)               # 1 = perfect circle; 3x std penalises lumpy rims
        # roundness in angle: the rim must surround the centre, not sit on one side
        ang = np.arctan2(y[rim] - cy, x[rim] - cx); cover = float(len(np.unique(np.floor((ang + np.pi) / (2 * np.pi) * 12))) / 12)
        depth = float(h.max() - h.min())
        sc = circ * cover
        cand = dict(score=round(sc, 3), circ=round(circ, 3), cover=round(cover, 2), R=R, depth=depth, axis=ax.tolist(), center=(c0 + cx * u + cy * v + h.mean() * ax * 0).tolist())
        alts.append(cand)
        if best is None or sc > best["score"]: best = cand
    if best is not None: best = dict(best, alts=alts)
    return best


def analyze(glb, work):
    import numpy as np
    from scipy.spatial import cKDTree
    os.makedirs(work, exist_ok=True)
    o, bm, comps = weld_islands(glb)
    isl = []
    for i, fs in enumerate(comps):
        vs = list({v.index for f in fs for v in f.verts})
        P = np.array([bm.verts[j].co[:] for j in vs])
        Q = P - P.mean(0); ev, evec = np.linalg.eigh(Q.T @ Q / max(len(Q), 1))   # principal axes (thin axis = evec[:,0])
        ring = fit_ring(P) if len(fs) < 900 else None
        isl.append(dict(id=i, ring=ring, faces=len(fs), area=float(sum(f.calc_area() for f in fs)), thin=evec[:, 0].tolist(),
                        closed=all(len(e.link_faces) == 2 for f in fs for e in f.edges),
                        lo=P.min(0).tolist(), hi=P.max(0).tolist(), c=P.mean(0).tolist(), P=P))
    NB = 200
    for d, fs in zip(isl, comps):
        if d["faces"] < 900: continue
        T = np.array([[v.co[:] for v in f.verts] for f in fs])            # (F,3,3) triangles (glTF is triangulated)
        ax = np.array(d["thin"]); Q = d["P"] - d["P"].mean(0); ev, evec = np.linalg.eigh(Q.T @ Q); ax = evec[:, 2]   # long axis
        t = (T - d["c"]) @ ax; t0, t1 = float(t.min()), float(t.max()); ed = np.linspace(t0, t1, NB + 1)
        perim, cen = [], []
        for e in ed:
            sd = t - e; mixed = (sd.min(1) < 0) & (sd.max(1) > 0); L = 0.0; pts = []
            for tri, sdd in zip(T[mixed], sd[mixed]):
                cr = []
                for a_, b_ in ((0, 1), (1, 2), (2, 0)):
                    if sdd[a_] * sdd[b_] < 0:
                        k = sdd[a_] / (sdd[a_] - sdd[b_]); cr.append(tri[a_] + k * (tri[b_] - tri[a_]))
                if len(cr) == 2: L += float(np.linalg.norm(cr[0] - cr[1])); pts.append((cr[0] + cr[1]) / 2)
            perim.append(L); cen.append((np.mean(pts, axis=0) if pts else np.array(d["c"])).tolist())
        tc = ((T.mean(1) - d["c"]) @ ax); bins = np.clip(((tc - t0) / (t1 - t0 + 1e-12) * NB).astype(int), 0, NB - 1)
        B = []
        for k in range(NB):
            m = bins == k; tv = T[m].reshape(-1, 3)
            B.append(dict(faces=int(m.sum()), c=(T[m].mean((0, 1)).tolist() if m.any() else None), lo=(tv.min(0).tolist() if m.any() else None), hi=(tv.max(0).tolist() if m.any() else None)))
        d["profile"] = dict(axis=ax.tolist(), origin=list(d["c"]), t0=t0, t1=t1, perim=perim, cen=cen, bins=B)
    allP = np.vstack([d["P"] for d in isl]); owner = np.concatenate([[d["id"]] * len(d["P"]) for d in isl])
    diag = float(np.linalg.norm(allP.max(0) - allP.min(0)))
    pairs = cKDTree(allP).query_pairs(0.015 * diag, output_type="ndarray")   # contact = within 1.5% of model size - Meshy parts often sit a hair apart
    contact = {}
    for p, q in pairs:
        i, j = int(owner[p]), int(owner[q])
        if i != j: contact.setdefault((min(i, j), max(i, j)), []).append((allP[p] + allP[q]) / 2)
    out = dict(source=os.path.basename(glb), sha256=sha(glb), faces=int(sum(d["faces"] for d in isl)),
               bbox=[allP.min(0).tolist(), allP.max(0).tolist()],
               islands=[{k: v for k, v in d.items() if k != "P"} for d in isl],
               contacts=[dict(a=a, b=b, n=len(p), p=np.mean(p, axis=0).tolist(), pts=np.round(np.array(p)[:: max(1, len(p) // 300)], 5).tolist()) for (a, b), p in sorted(contact.items())])
    json.dump(out, open(os.path.join(work, "analysis.json"), "w"))
    print("islands", len(isl), "contacts", len(contact), "fused(>900 faces):", [d["id"] for d in isl if d["faces"] > 900])


# ------------------------------------------------------------------ stage 2/3: classify (pure python)
def frame(an, forward):
    lo, hi = an["bbox"]
    ext = [hi[i] - lo[i] for i in range(3)]
    ax = 0 if ext[0] >= ext[1] else 1            # long horizontal axis
    lat = 1 - ax
    if forward in (None, "auto"):                  # head end = the end with more islands (fangs, mane, sensors); CONFIRM with --forward
        L = ext[ax]; A = B = 0
        for d in an["islands"]:
            t = (d["c"][ax] - lo[ax]) / L
            A += t < 0.25; B += t > 0.75
        forward = ("-" if A >= B else "+") + "xy"[ax]     # direction the creature FACES
    sign = -1 if forward[0] == "-" else 1
    ax = "xy".index(forward[1]); lat = 1 - ax
    return dict(forward=forward, ax=ax, lat=lat, sign=sign, lo=lo, hi=hi, ext=ext)


def island_vars(d, fr):
    lo, hi, ax, lat, s = fr["lo"], fr["hi"], fr["ax"], fr["lat"], fr["sign"]
    L = fr["ext"][ax]; W = fr["ext"][lat] / 2; H = fr["ext"][2]; mid = (lo[lat] + hi[lat]) / 2
    def u(x): t = (x - lo[ax]) / L; return t if s < 0 else 1 - t
    def v(y): return (y - mid) / W
    def w(z): return (z - lo[2]) / H
    ua, ub = u(d["lo"][ax]), u(d["hi"][ax])
    e = sorted([d["hi"][i] - d["lo"][i] for i in range(3)])
    return dict(c_u=u(d["c"][ax]), c_v=v(d["c"][lat]) * s * (1 if ax == 1 else -1), c_w=w(d["c"][2]),
                lo_u=min(ua, ub), hi_u=max(ua, ub), lo_w=w(d["lo"][2]), hi_w=w(d["hi"][2]),
                span_u=abs(ub - ua), span_v=(d["hi"][lat] - d["lo"][lat]) / W / 2, span_w=(d["hi"][2] - d["lo"][2]) / H,
                faces=d["faces"], closed=d["closed"], flat=e[0] / max(e[2], 1e-9),
                disc=0)


def split_at_necks(an, tpl, cfg, diag, fr):
    """Fused islands with a clear narrowing (tail links, knee/hip necks) are cut there. Returns islands with the fused ones replaced by segments."""
    import numpy as np
    out_isl, out_con, necks = [], [], {}
    cuts_cfg = cfg.get("cuts", {})
    seg_of = {}
    lat = fr["lat"]; mid = (fr["lo"][lat] + fr["hi"][lat]) / 2
    pre = {}
    for d in an["islands"]:
        pr = d.get("profile")
        if not pr: continue
        P = np.array(pr["perim"]); NB = len(P) - 1; w = 5
        sm = np.convolve(np.pad(P, 1, mode="edge"), np.ones(3) / 3, "valid"); cc = []
        for i in range(6, NB - 5):
            ref = min(sm[max(0, i - w * 2):i].max(), sm[i + 1:i + 1 + w * 2].max())
            if sm[i] == sm[max(0, i - 2):i + 3].min() and ref > 0 and sm[i] < 0.88 * ref: cc.append(dict(bin=i, confidence=round(float(1 - sm[i] / ref), 2)))
        pre[d["id"]] = [c for c in cc if c["confidence"] >= tpl.get("neck_min_conf", 0.3)]
    mirrored = {}
    ids = list(pre)
    for i in ids:                                  # left/right partner: same shape on the other side of the body -> same cuts
        for j in ids:
            if i >= j: continue
            a, b = [x for x in an["islands"] if x["id"] == i][0], [x for x in an["islands"] if x["id"] == j][0]
            ca, cb = np.array(a["c"]), np.array(b["c"]); cm = cb.copy(); cm[lat] = 2 * mid - cm[lat]
            if np.linalg.norm(ca - cm) < 0.06 * diag and abs(a["faces"] - b["faces"]) < 0.25 * max(a["faces"], b["faces"]):
                src, dst = (a, b) if len(pre[i]) >= len(pre[j]) else (b, a)
                if len(pre[src["id"]]) > len(pre[dst["id"]]):
                    cen = np.array(dst["profile"]["cen"])
                    out = []
                    for c in pre[src["id"]]:
                        p = np.array(src["profile"]["cen"][c["bin"]]); p[lat] = 2 * mid - p[lat]
                        out.append(dict(bin=int(np.argmin(np.linalg.norm(cen - p, axis=1))), confidence=c["confidence"], mirrored_from=src["id"]))
                    pre[dst["id"]] = out; mirrored[dst["id"]] = src["id"]
    for d in an["islands"]:
        pr = d.get("profile")
        if not pr or str(d["id"]) in cfg.get("no_cut", []) or d["id"] in tpl.get("no_neck_islands", []):
            out_isl.append(d); continue
        NB = len(pr["perim"]) - 1
        cand = [dict(c) for c in pre[d["id"]]]
        for c in cand: c["chain"] = False
        if str(d["id"]) in cuts_cfg: cand = [dict(bin=int(b), confidence=1.0) for b in cuts_cfg[str(d["id"])]]
        cand = sorted([c for c in cand if c["confidence"] >= tpl.get("neck_min_conf", 0.3)], key=lambda c: c["bin"])
        necks[d["id"]] = cand
        if not cand: out_isl.append(d); continue
        edges = [0] + [c["bin"] for c in cand] + [NB]; ax = np.array(pr["axis"])
        for k in range(len(edges) - 1):
            bs = [b for b in pr["bins"][edges[k]:edges[k + 1]] if b["c"]]
            if not bs: continue
            fc = sum(b["faces"] for b in bs); cc = np.average([b["c"] for b in bs], axis=0, weights=[b["faces"] for b in bs])
            sid = 1000 * (d["id"] + 1) + k
            seg = dict(id=sid, faces=fc, area=d["area"] * fc / d["faces"], closed=d["closed"], thin=d["thin"], c=cc.tolist(),
                       lo=np.min([b["lo"] for b in bs], axis=0).tolist(), hi=np.max([b["hi"] for b in bs], axis=0).tolist(), parent_island=d["id"], pv=island_vars(d, fr), bins=[edges[k], edges[k + 1]])
            out_isl.append(seg)
        for c in cand:                       # section ring = the connector contact patch between neighbouring segments
            i = c["bin"]; R = pr["perim"][i] / (2 * np.pi); cen = np.array(pr["cen"][i])
            u = np.cross(ax, [1, 0, 0]); u = u / np.linalg.norm(u) if np.linalg.norm(u) > 1e-6 else np.cross(ax, [0, 1, 0]); u = u / np.linalg.norm(u); v = np.cross(ax, u)
            ring = [(cen + 0.6 * R * (np.cos(a) * u + np.sin(a) * v)).tolist() for a in np.linspace(0, 2 * np.pi, 12, endpoint=False)]
            c.update(pos=cen.tolist(), radius=float(R))
            out_con.append(dict(a=1000 * (d["id"] + 1) + [e for e in range(len(edges) - 1) if edges[e + 1] == i][0],
                                b=1000 * (d["id"] + 1) + [e for e in range(len(edges) - 1) if edges[e] == i][0], n=40, p=cen.tolist(), pts=ring, neck=True))
        seg_of[d["id"]] = (pr, edges)
    # re-home contacts of split islands onto the segment each contact point lies in
    for k in an["contacts"]:
        sides = []
        for key in ("a", "b"):
            if k[key] in seg_of:
                pr, edges = seg_of[k[key]]; ax = np.array(pr["axis"]); o = np.array(pr["origin"]); NB = len(pr["perim"]) - 1
                groups = {}
                for p in k["pts"]:
                    b = int(np.clip((((np.array(p) - o) @ ax) - pr["t0"]) / (pr["t1"] - pr["t0"] + 1e-12) * NB, 0, NB - 1))
                    e = max(j for j in range(len(edges) - 1) if edges[j] <= b); groups.setdefault(e, []).append(p)
                sides.append([(1000 * (k[key] + 1) + e, pts) for e, pts in groups.items()])
            else: sides.append([(k[key], None)])
        for ia, pa in sides[0]:
            for ib, pb in sides[1]:
                pts = pa or pb or k["pts"]
                out_con.append(dict(a=ia, b=ib, n=max(1, len(pts) * k["n"] // max(len(k["pts"]), 1)), p=k["p"], pts=pts))
    an2 = dict(an); an2["islands"] = out_isl; an2["contacts"] = out_con
    return an2, necks


def segment_limbs(an, I, mod, adj, fr, spec, over):
    """Limb membership by seeded region growing instead of by centroid rules (legs touch each other near the body, and a staggered
    creature is not mirror symmetric, so neither centroids nor mirrored positions identify a leg reliably).
    Seeds: the lowest shell of each leg (feet clustered along the body, per side) and the biggest shell of each pincer. Every other limb
    shell joins the seed it is most strongly in contact with, growing outward along the heaviest contacts first. Legs are numbered
    front to back and pincers/legs are named per side, so equivalent limbs are built from the same kind of region."""
    import numpy as np, heapq
    lat, ax = fr["lat"], fr["ax"]
    mid = (fr["lo"][lat] + fr["hi"][lat]) / 2
    diag = float(np.linalg.norm(np.array(fr["hi"]) - np.array(fr["lo"])))
    limb_ids = [i for i in I if mod[i].startswith(("Leg ", "Pincer ")) and str(i) not in over]
    if not limb_ids: return
    seeds = {}
    for side, side_name in ((1, "R"), (-1, "L")):
        side_ids = [i for i in limb_ids if (I[i]["c"][lat] - mid) * side > 0.02 * diag]
        # pincer seed: the biggest shell of the module already called Pincer on this side
        pin = [i for i in side_ids if mod[i] == "Pincer " + side_name]
        if pin: seeds[max(pin, key=lambda i: I[i]["faces"])] = "Pincer " + side_name
        # feet: shells in the lowest band of the legs, clustered along the body axis
        zlo = min(I[i]["lo"][2] for i in side_ids); zhi = max(I[i]["hi"][2] for i in side_ids)
        feet = sorted([i for i in side_ids if I[i]["c"][2] < zlo + 0.36 * (zhi - zlo) and I[i]["faces"] >= 90 and not mod[i].startswith("Pincer")], key=lambda i: I[i]["c"][ax])
        groups = []
        for i in feet:
            if groups and abs(I[i]["c"][ax] - np.mean([I[j]["c"][ax] for j in groups[-1]])) < 0.07 * diag: groups[-1].append(i)
            else: groups.append([i])
        order = groups if fr["sign"] < 0 else groups[::-1]            # front (nose) first
        for k, g in enumerate(order):
            seeds[max(g, key=lambda i: I[i]["faces"])] = f"Leg {k + 1} {side_name}"
    # multi-source shortest path: an edge costs the distance between two shells, made dearer when they only barely touch, so a shell
    # ends up in the leg whose chain of strongly-touching shells reaches it first (not in the neighbouring leg it brushes against)
    best = {i: 0.0 for i in seeds}
    label = dict(seeds)
    pq = [(0.0, i) for i in seeds]
    heapq.heapify(pq)
    while pq:
        cst, u = heapq.heappop(pq)
        if cst > best.get(u, 1e18): continue
        for v, n in adj.get(u, {}).items():
            if v not in limb_ids or v in seeds: continue
            if (I[v]["c"][lat] - mid) * (1 if label[u].endswith("R") else -1) < 0: continue      # never grow across the body
            w = float(np.linalg.norm(np.array(I[u]["c"]) - np.array(I[v]["c"]))) / diag * (1.0 + 4.0 / max(n, 1) ** 0.5)
            if cst + w < best.get(v, 1e18):
                best[v] = cst + w; label[v] = label[u]; heapq.heappush(pq, (cst + w, v))
    for i in limb_ids:
        if i not in label:                                              # not touching any grown limb: nearest seed on the same side
            side = 1 if I[i]["c"][lat] > mid else -1
            cands = [s_ for s_ in seeds if (I[s_]["c"][lat] > mid) == (side > 0)]
            label[i] = seeds[min(cands, key=lambda s_: float(np.linalg.norm(np.array(I[s_]["c"]) - np.array(I[i]["c"]))))] if cands else mod[i]
    for i, lab in label.items(): mod[i] = lab


def construct(an, I, mod, adj, spec, fr, over):
    """Top-down construction template. Returns ({(module, station): [island ids]}, {module: [station names]}).
    Stations are distances from the limb root normalised to 0..1, so a left leg and a right leg - or leg 1 and leg 3 - are cut at the
    same places and get the same part list. Structural shells are placed by their centroid; small decorative shells (few faces, tiny share
    of the limb) are NOT placed on their own: they follow the structural shell they touch most, or else the nearest one."""
    import numpy as np
    out, names = {}, {}
    lat = fr["lat"]; mid = (fr["lo"][lat] + fr["hi"][lat]) / 2
    diag = float(np.linalg.norm(np.array(fr["hi"]) - np.array(fr["lo"])))
    segment_limbs(an, I, mod, adj, fr, spec, over)
    twins = {}
    flip = lambda m: m[:-1] + ("L" if m.endswith("R") else "R") if m.endswith((" L", " R")) else m
    by_mod = {}
    for d in an["islands"]:
        by_mod.setdefault(mod[d["id"]], []).append(d["id"])
    grp_all = {}
    for m, ids in by_mod.items():
        fam = next((f for f in spec["families"] if m.startswith(f["match"].strip()) or m == f["match"]), None)
        if fam is None or any(str(i) in over for i in ids): continue
        C = {i: np.array(I[i]["c"]) for i in ids}
        tot = sum(I[i]["faces"] for i in ids)
        big = [i for i in ids if not (I[i]["faces"] < spec["small_faces"] and I[i]["faces"] < spec["small_share"] * tot * 3) or I[i]["faces"] >= 600]
        if not big: big = list(ids)
        w = np.array([I[i]["faces"] for i in big], float)
        if fam.get("axis") == "body":                              # chassis: front to back along the body
            sgn = fr["sign"]; k = fr["ax"]
            val = {i: ((C[i][k] - fr["lo"][k]) / fr["ext"][k]) if sgn < 0 else 1 - (C[i][k] - fr["lo"][k]) / fr["ext"][k] for i in ids}
            s_of = {i: 1 - val[i] for i in ids}                   # 0 = nose
            lo, hi = min(s_of[i] for i in big), max(s_of[i] for i in big)
            s_of = {i: (s_of[i] - lo) / max(hi - lo, 1e-9) for i in ids}
        else:
            mid = (fr["lo"][fr["lat"]] + fr["hi"][fr["lat"]]) / 2
            # root = the structural shell nearest the body centre line (limbs) / the rear-lowest (tail); tip = farthest from it
            if fam["match"] == "Tail":
                root = min(big, key=lambda i: (C[i][2] + 0.4 * abs(C[i][fr["lat"]] - mid)))
            else:
                root = min(big, key=lambda i: abs(C[i][fr["lat"]] - mid) + 0.25 * abs(C[i][2] - max(C[j][2] for j in big)))
            dist = {i: float(np.linalg.norm(C[i] - C[root])) for i in ids}
            L = max(dist[i] for i in big) or 1.0
            s_of = {i: min(dist[i] / L, 1.0) for i in ids}
        edges = [0.0] + list(fam["stations"]) + [9.0]
        def station(sv):
            return next(k for k in range(len(edges) - 1) if edges[k] <= sv < edges[k + 1])
        grp = {i: station(s_of[i]) for i in big}
        for i in sorted([i for i in ids if i not in big], key=lambda i: -I[i]["faces"]):   # decorative shells follow their structural neighbour
            nb = sorted(((adj.get(i, {}).get(j, 0), j) for j in big), reverse=True)
            if nb and nb[0][0] > 0: grp[i] = grp[nb[0][1]]
            else: grp[i] = grp[min(big, key=lambda j: float(np.linalg.norm(C[i] - C[j])))]
        grp_all[m] = (fam, grp)
    for m, (fam, grp) in grp_all.items():                      # twins share their station (the right-hand shell is the reference)
        for i in list(grp):
            j = twins.get(i)
            if j is not None and j in grp_all.get(flip(m), (None, {}))[1] and I[i]["c"][lat] < mid:
                grp[i] = grp_all[flip(m)][1][j]
    for m, (fam, grp) in grp_all.items():
        peer = grp_all.get(flip(m), (None, {}))[1] if flip(m) != m else {}
        used = sorted(set(grp.values()) | set(peer.values()))   # mirrored modules always list the same stations
        names[m] = [fam["names"][k] for k in used]
        for new_k, k in enumerate(used):
            ids_k = sorted([i for i in grp if grp[i] == k], key=lambda i: -I[i]["faces"])
            if ids_k: out[(m, new_k)] = ids_k
    return out, names


def classify(work, template, forward=None):
    import numpy as np
    an = json.load(open(os.path.join(work, "analysis.json")))
    cfgp = os.path.join(work, "kit.config.json")
    cfg = json.load(open(cfgp)) if os.path.exists(cfgp) else {}
    tpl_name = template or cfg.get("template", "quadruped")
    tpl = json.load(open(os.path.join(HERE, "templates", tpl_name + ".json")))
    fr = frame(an, forward or cfg.get("forward"))
    corr = cfg.get("corrections", {})
    over = dict(cfg.get("assign", {}), **corr.get("assign", {})); merge = {int(k): int(v) for k, v in cfg.get("merge", {}).items()}
    diag = float(np.linalg.norm(np.array(an["bbox"][1]) - np.array(an["bbox"][0])))
    cutp = os.path.join(work, "cuts.json")
    if os.path.exists(cutp) and corr.get("plane_cuts"):
        cj = json.load(open(cutp)); rep = set(cj["replaced"])
        an = dict(an); an["islands"] = [d for d in an["islands"] if d["id"] not in rep] + cj["islands"]
        an["contacts"] = [k for k in an["contacts"] if k["a"] not in rep and k["b"] not in rep] + cj["contacts"]
        over = dict(over, **{k: v for k, v in cj["assign"].items() if k not in over}); cut_labels = cj.get("labels", {})
        for d in an["islands"]:
            if "cut_of" in d: d["pv"] = island_vars([x for x in json.load(open(os.path.join(work, "analysis.json")))["islands"] if x["id"] == d["cut_of"]][0], fr)
    an, necks = split_at_necks(an, tpl, cfg, diag, fr)
    I = {d["id"]: d for d in an["islands"]}
    mod, limb = {}, {}
    RING_MIN = tpl.get("ring_min_score", 0.68)
    ringv = {d["id"]: d["ring"] for d in an["islands"] if d.get("ring") and d["ring"]["score"] >= RING_MIN and d["faces"] >= 60 and d["ring"]["depth"] <= tpl.get("ring_max_depth_ratio", 2.0) * 2 * d["ring"]["R"]}   # long cylinders (barrels) are not pivots
    lat_, mid_ = fr["lat"], (fr["lo"][fr["lat"]] + fr["hi"][fr["lat"]]) / 2
    # limb pivots are hinges across the body: for side islands the ring must be round when seen from the SIDE (lateral axis); a tube along some other axis is a limb section, not a wheel
    LAT_MIN = tpl.get("limb_ring_lateral_min", 0.55)
    for d in an["islands"]:
        r_ = d.get("ring")
        if not r_ or abs(d["c"][lat_] - mid_) < 0.15 * fr["ext"][lat_] / 2: continue
        ca = [a for a in r_.get("alts", []) if abs(a["axis"][lat_]) > 0.85 and a["score"] >= LAT_MIN and d["faces"] >= 60 and a["depth"] <= tpl.get("ring_max_depth_ratio", 2.0) * 2 * a["R"]]
        if ca: ringv[d["id"]] = dict(r_, **max(ca, key=lambda a: a["score"])); ringv[d["id"]].pop("alts", None)
        else: ringv.pop(d["id"], None)
    for a in an["islands"]:                         # left/right partners must be classified alike: a ring on one side validates its mirror twin
        if a["id"] in ringv or not a.get("ring") or a["ring"]["score"] < 0.5: continue
        m = np.array(a["c"]); m[lat_] = 2 * mid_ - m[lat_]
        for b in an["islands"]:
            if b["id"] in ringv and abs(b["faces"] - a["faces"]) < 0.25 * max(a["faces"], 20) and np.linalg.norm(np.array(b["c"]) - m) < 0.05 * diag:
                ringv[a["id"]] = a["ring"]; break
    for d in an["islands"]:
        d["v"] = island_vars(d, fr); d["v"]["disc"] = int(d["id"] in ringv)      # geometric validation, not bbox ratios
        if str(d["id"]) in over: mod[d["id"]] = over[str(d["id"])]; continue
        for m in tpl["modules"]:      # segments of a fused island belong to the module of the whole island
            if eval(m["rule"], {"__builtins__": {}}, dict(d.get("pv") or d["v"], c_v=d["v"]["c_v"], abs=abs, min=min, max=max)):
                name = m["name"].replace("{side}", "R" if d["v"]["c_v"] > 0 else "L"); mod[d["id"]] = name; limb[name] = m.get("limb", False); break
    # pivot anchors: a validated ring on the left/right of the body is a limb pivot (shoulder, hip, knee, ankle) wherever it sits vertically;
    # armor sitting around a pivot belongs to that limb's assembly
    ring_mod = {}
    for i, rg in ringv.items():
        if abs(I[i]["v"]["c_v"]) < 0.15: continue
        var = dict(I[i]["v"], c_w=0.2, lo_w=0.0)
        for m in tpl["modules"]:
            if m.get("limb") and eval(m["rule"], {"__builtins__": {}}, dict(var, abs=abs, min=min, max=max)):
                ring_mod[i] = m["name"].replace("{side}", "R" if var["c_v"] > 0 else "L"); break
    for i, m in ring_mod.items():
        if str(i) not in over: mod[i] = m
    for d in an["islands"]:
        i = d["id"]
        if str(i) in over or i in ring_mod or d["faces"] >= tpl["armor_follow_faces"] or mod[i] != "Chassis" or not ring_mod: continue
        k = min(ring_mod, key=lambda r: np.linalg.norm(np.array(I[r]["ring"]["center"]) - np.array(d["c"])))
        reach = tpl.get("armor_ring_reach", 0.11) * diag
        if np.linalg.norm(np.array(I[k]["ring"]["center"]) - np.array(d["c"])) < reach and np.sign(I[k]["v"]["c_v"]) == np.sign(d["v"]["c_v"]): mod[i] = ring_mod[k]
    adj = {}
    for k in an["contacts"]:
        adj.setdefault(k["a"], {})[k["b"]] = k["n"]; adj.setdefault(k["b"], {})[k["a"]] = k["n"]
    # 1. mechanical ownership: armor follows the limb it is mounted on; small islands follow the big neighbour they touch most
    for d in sorted(an["islands"], key=lambda d: d["faces"]):
        i = d["id"]
        if str(i) in over or i not in adj: continue
        nb = max(adj[i].items(), key=lambda kv: kv[1])[0]; share = adj[i][nb] / sum(adj[i].values())
        if d["faces"] < tpl["armor_follow_faces"] and mod[i] == "Chassis" and limb.get(mod[nb]) and share >= 0.4:
            mod[i] = mod[nb]
        elif d["faces"] < tpl["small_island_vote_faces"] and I[nb]["faces"] >= 500 and mod[nb] != mod[i] and share > 0.6:
            mod[i] = mod[nb]
    # 1b. joint hardware: touching validated rings form a cluster (wheel + hub + cap). The cluster is a cap on ONE limb section; the axle joins the
    #     two sections it sits between (never "attach a decorative disc")
    rc = {i: i for i in ringv}
    def rfind(i):
        while rc[i] != i: i = rc[i]
        return i
    for i in ringv:
        for j in adj.get(i, {}):
            if j in ringv and abs(float(np.dot(ringv[i]["axis"], ringv[j]["axis"]))) > 0.9: rc[rfind(i)] = rfind(j)   # same pivot = parallel axes
    clusters = {}
    for i in ringv: clusters.setdefault(rfind(i), []).append(i)
    joints = []; hw_merge = {}
    for _, ids in clusters.items():
        if abs(I[ids[0]]["v"]["c_v"]) < 0.15 and not any(abs(I[i]["v"]["c_v"]) >= 0.15 for i in ids): continue
        touch_n = {}
        for i in ids:
            for j, n in adj.get(i, {}).items():
                if j not in ringv and I[j]["faces"] >= 60: touch_n[j] = touch_n.get(j, 0) + n
        if not touch_n: continue
        secs = sorted(touch_n, key=lambda j: -touch_n[j]); main = max(ids, key=lambda i: ringv[i]["R"])
        for i in ids:
            if str(i) not in over: hw_merge[i] = secs[0]
        joints.append(dict(main=main, ids=ids, sections=secs[:2], touch=touch_n))
        for i in ids: mod[i] = mod[secs[0]]
    # 2. parts = islands; merge details until the part count is inside the template target (smallest first, never across modules)
    parent_of = {i: i for i in I}
    def find(i):
        while parent_of[i] != i: i = parent_of[i]
        return i
    for i, j in list(merge.items()) + list(hw_merge.items()): parent_of[find(i)] = find(j)
    def pgroups():
        g = {}
        for i in I: g.setdefault(find(i), []).append(i)
        return g
    def touch(ga, gb):
        return sum(adj.get(i, {}).get(j, 0) for i in ga for j in gb)
    auto_merged = {}
    target_hi = (cfg.get("target_parts") or tpl["target_parts"])[1]
    seg_of, seg_names = {}, {}                    # (module, station index) -> islands ; module -> station names (top-down construction template)
    if tpl.get("construction") and os.environ.get("KITPIPE_CONSTRUCT"):      # draft stage, off by default (see docs/PIPELINE_AUDIT.md)
        seg_of, seg_names = construct(an, I, mod, adj, tpl["construction"], fr, over)
        for ids in seg_of.values():
            for i in ids[1:]: parent_of[find(i)] = find(ids[0])
        target_hi = 0                              # no cost-based merging: the template decides
    while target_hi:
        g = pgroups()
        if len(g) <= target_hi: break
        faces = {r: sum(I[i]["faces"] for i in ids) for r, ids in g.items()}
        cost = {r: faces[r] * (3 if all(I[i]["v"]["disc"] for i in g[r]) else 1) for r in g if len(g[r]) < 12 and not any(str(i) in over for i in g[r]) and not (all("parent_island" in I[i] for i in g[r]) and faces[r] >= 60)}
        done = False
        for r in sorted(cost, key=cost.get):
            if faces[r] > 1100: break
            mr = mod[g[r][0]]
            cands = [(touch(g[r], g[q]), q) for q in g if q != r and mod[g[q][0]] == mr and touch(g[r], g[q]) > 0]
            if not cands: continue
            q = max(cands)[1]
            for i in g[r]: mod[i] = mr
            parent_of[r] = q; auto_merged[r] = q; done = True; break
        if not done: break
    g = pgroups()
    pv = {}
    for r, ids in g.items():
        big = max(ids, key=lambda i: I[i]["faces"])
        pv[big] = dict(module=mod[big], islands=sorted(ids), faces=sum(I[i]["faces"] for i in ids))
    of = {i: p for p, d in pv.items() for i in d["islands"]}
    of_tmp = of
    # names: Module_Kind_nn ordered along the creature
    cnt = Counter(); cut_labels = locals().get("cut_labels", {})
    for p in sorted(pv, key=lambda p: (pv[p]["module"], I[p]["v"]["c_u"])):
        var = I[p]["v"]; kind = "Disc" if var["disc"] else "Plate" if var["flat"] < 0.22 else "Spike" if var["flat"] < 0.35 and var["span_u"] > 0.1 else "Block"
        if len(pv[p]["islands"]) > 3: kind = "Group"
        kind = cut_labels.get(str(p), kind)
        m = pv[p]["module"]; cnt[(m, kind)] += 1
        pv[p]["name"] = f"{m.replace(' ', '_')}_{kind}_{cnt[(m, kind)]:02d}"
        for (sm, si), ids in seg_of.items():
            if ids and of_tmp.get(ids[0]) == p:
                pv[p]["name"] = f"{m.replace(' ', '_')}_{seg_names[sm][si]}"; pv[p]["station"] = si
        pv[p]["var"] = {k: round(float(x), 3) for k, x in I[p]["v"].items()}
    # 3. connectors from the REAL contact patch between the two parts
    pairs = {}
    for k in an["contacts"]:
        a, b = of[k["a"]], of[k["b"]]
        if a != b: pairs.setdefault((min(a, b), max(a, b)), []).extend(k["pts"])
    mods = {}
    for p, d in pv.items(): mods.setdefault(d["module"], []).append(p)
    chassis_parts = set(mods.get("Chassis", []))
    def to_chassis(p): return sum(len(pairs.get((min(p, q), max(p, q)), [])) for q in chassis_parts if q != p)
    root = {m: max(ps, key=lambda p: (to_chassis(p) >= 8, pv[p]["faces"])) if m != "Chassis" else max(ps, key=lambda p: pv[p]["faces"]) for m, ps in mods.items()}   # attachment root = the part that really touches the chassis
    for m_, ps_ in mods.items():                  # construction template: the root is station 0 and parts chain outward in order
        if ps_ and all(pv[p_].get("station") is not None for p_ in ps_): root[m_] = min(ps_, key=lambda p_: pv[p_]["station"])
    ctype_of = {m["name"].replace("{side}", s): m["connector"] for m in tpl["modules"] for s in "LR"}
    order_of = {m["name"].replace("{side}", s): m["order"] for m in tpl["modules"] for s in "LR"}
    def centroid(p):
        ids = pv[p]["islands"]; w = [I[i]["faces"] for i in ids]
        return np.average([I[i]["c"] for i in ids], axis=0, weights=w)
    def connector(par, ch, ctype):
        pts = np.array(pairs.get((min(par, ch), max(par, ch)), []))
        cpar, cch = centroid(par), centroid(ch)
        conf = 1.0; note = []
        ins = cpar - cch; ins = ins / (np.linalg.norm(ins) + 1e-12)
        if len(pts) < 3:
            pos = (cpar + cch) / 2; axis = ins; conf = 0.2; note.append("parts do not touch: connector guessed between centres"); e = [0, 0]
        else:
            pos = pts.mean(0); Q = pts - pos; ev, evec = np.linalg.eigh(Q.T @ Q / len(Q))
            axis = evec[:, 0]; axis = axis if axis @ ins >= 0 else -axis
            proj = Q @ evec[:, 1:]; e = (proj.max(0) - proj.min(0)).tolist()
            if len(pts) < 8: conf *= 0.6; note.append("tiny contact patch")
            if ev[0] > 0.5 * ev[1] and len(pts) >= 8: conf *= 0.6; note.append("contact is not planar (axis uncertain)")
        smallest = lambda p: min(min(I[i]["hi"][k] - I[i]["lo"][k] for k in range(3)) for i in pv[p]["islands"][:1])
        r = min(0.3 * max(min(e), 0.0) if min(e) > 0 else 0.01 * diag, 0.25 * smallest(ch), 0.25 * smallest(par)); r = max(r, 0.004 * diag)
        if ctype == "axle": ctype = "peg"
        return dict(parent=par, child=ch, type=ctype, pos=[round(float(x), 4) for x in pos], axis=[round(float(x), 4) for x in axis],
                    radius=round(float(r), 4), length=round(float(3 * r), 4), confidence=round(conf, 2), notes=note)
    conns = []
    for m, ps in mods.items():
        r = root[m]
        if m != "Chassis":
            best = max(((len(pairs.get((min(r, q), max(r, q)), [])), q) for q in mods["Chassis"] if q != r), default=(0, None))
            par = best[1] if best[0] else root["Chassis"]
            c = connector(par, r, ctype_of.get(m, "peg")); c["kind"] = "module"; conns.append(c)
        if all(pv[p_].get("station") is not None for p_ in ps):      # chain Hip -> Thigh -> Foot (identical for equivalent limbs)
            order = sorted(ps, key=lambda p_: pv[p_]["station"])
            for a_, b_ in zip(order, order[1:]):
                c = connector(a_, b_, "peg"); c["kind"] = "part"; conns.append(c)
            continue
        done = {r}; q = [r]
        while q:
            u = q.pop(0)
            for (a, b), pts in pairs.items():
                if u in (a, b):
                    v = b if a == u else a
                    if v in ps and v not in done:
                        done.add(v); q.append(v)
                        var = pv[v]["var"]; t = next(x["connector"] for x in tpl["part_rules"] if eval(x["rule"], {"__builtins__": {}}, dict(var)))
                        c = connector(u, v, t); c["kind"] = "part"; conns.append(c)
        for v in ps:
            if v not in done:
                u = min(done, key=lambda p: float(np.linalg.norm(centroid(p) - centroid(v))))
                c = connector(u, v, "peg"); c["kind"] = "part"; conns.append(c); done.add(v)
    # 4. mechanical pivots: the axle sits at the ring's real centre on its real axis and joins the two limb sections the hardware sits between
    for jn in joints:
        rg = ringv[jn["main"]]; secs = [of[j] for j in jn["sections"] if of.get(j) is not None]; secs = list(dict.fromkeys(secs))
        if len(secs) < 2: continue
        ctr = np.array(rg["center"]); ax = np.array(rg["axis"]); R = rg["R"]
        for c in conns:
            if {c["parent"], c["child"]} == set(secs[:2]):
                ins = np.array(c["axis"]); ax = ax if ax @ ins >= 0 else -ax
                c.update(type="axle", pos=[round(float(x), 4) for x in ctr], axis=[round(float(x), 4) for x in ax], radius=round(float(0.35 * R), 4),
                         length=round(float(max(1.8 * rg["depth"], 1.4 * R)), 4), confidence=round(min(1.0, 0.5 + rg["score"] / 2), 2), source="ring", ring_island=jn["main"], ring_score=rg["score"], notes=[])
                break
    for j in corr.get("joints", []):          # manual joints from the corrector tool replace the automatic connector between the same two parts
        a_, b_ = j["parent"], j["child"]
        for c in conns:
            if {c["parent"], c["child"]} == {a_, b_}:
                c.update(type=j["type"], pos=j["pos"], axis=j["axis"], radius=j["radius"], length=round(2.6 * j["radius"], 4), confidence=1.0, source="manual", notes=[])
    for c in conns:
        pv[c["child"]]["connector"] = c["type"]; pv[c["child"]]["parent"] = c["parent"]
    modinfo = {m: dict(root=root[m], parts=ps, order=order_of.get(m, 1), connector=ctype_of.get(m, "root")) for m, ps in mods.items()}
    flags = [dict(island=d["id"], faces=d["faces"], reason="fused island, no reliable neck found - template cut or Region Painter") for d in an["islands"] if d["faces"] > tpl["fused_island_faces"] and "parent_island" not in d and "cut_of" not in d and str(d["id"]) not in cfg.get("resolved", [])]
    flags += [dict(island=i, faces=0, reason=f"auto-cut at {len(c)} necks (confidence {[x['confidence'] for x in c]}) - review in preview") for i, c in necks.items() if c]
    cfg_out = dict(manual_correction=cfg.get("manual_correction"), template=tpl_name, forward=fr["forward"], source=an["source"], sha256=an["sha256"], target_parts=cfg.get("target_parts"), snap_only=cfg.get("snap_only", []),
                   assign=cfg.get("assign", {}), merge={str(k): v for k, v in merge.items()}, resolved=cfg.get("resolved", []), regions=cfg.get("regions"), approved_connectors=cfg.get("approved_connectors", {}),
                   necks={str(i): c for i, c in necks.items()}, island_info={str(i): dict(c=I[i]["c"], faces=I[i]["faces"]) for i in I}, corrections=corr, modules=modinfo, parts={str(p): v for p, v in pv.items()}, connectors=conns, flags=flags,
                   assembly_order=[m for m, _ in sorted(modinfo.items(), key=lambda kv: kv[1]["order"])],
                   paint_steps=[dict(name=m, parts=[pv[p]["name"] for p in modinfo[m]["parts"]]) for m in modinfo])
    json.dump(cfg_out, open(cfgp, "w"), indent=1)
    return cfg_out


# ------------------------------------------------------------------ report + validation
def report(work):
    c = json.load(open(os.path.join(work, "kit.config.json")))
    print(f"{c['source']}  template={c['template']}  forward={c['forward']}  parts={len(c['parts'])}  modules={len(c['modules'])}")
    for m in c["assembly_order"]:
        mi = c["modules"][m]; print(f"  {m:14s} parts={len(mi['parts']):2d} faces={sum(c['parts'][str(p)]['faces'] for p in mi['parts']):6d}")
    warn = []
    for a in c["modules"]:                                 # L/R symmetry
        if a.endswith(" L"):
            b = a[:-1] + "R"
            if b not in c["modules"]: warn.append(f"{a} has no {b}"); continue
            fa = sum(c["parts"][str(p)]["faces"] for p in c["modules"][a]["parts"]); fb = sum(c["parts"][str(p)]["faces"] for p in c["modules"][b]["parts"])
            na, nb = len(c["modules"][a]["parts"]), len(c["modules"][b]["parts"])
            if abs(fa - fb) > 0.3 * max(fa, fb) or na != nb: warn.append(f"asymmetric: {a} {na} parts/{fa} faces vs {b} {nb}/{fb}")
    for k in c["connectors"]:
        if k["confidence"] < 0.7: warn.append(f"low-confidence connector {c['parts'][str(k['child'])]['name']} -> {c['parts'][str(k['parent'])]['name']} ({k['type']}, {k['confidence']}): " + "; ".join(k["notes"]))
    for f in c["flags"]: warn.append(f"island {f['island']} ({f['faces']} faces): {f['reason']}")
    print("VALIDATION:", "clean" if not warn else "")
    for w in warn: print("  !", w)



# ------------------------------------------------------------------ plane cuts (executed): polygons are ASSIGNED to a side, never re-meshed
CUT_BASE = 1_000_000


def apply_cuts(isl_of, pc, cuts, min_side=6):
    """A plane splits every piece of the target island that it actually crosses. Polygons keep their exact vertices, UVs and normals
    (a polygon belongs to the side its centroid is on); no exterior geometry is created or changed. Returns (piece id per polygon or -1, info)."""
    import numpy as np
    piece = np.full(len(pc), -1); nxt = {}; info = []
    for ci, c in enumerate(cuts):
        X = int(c["island"]); o = np.array(c["origin"], float); n = np.array(c["normal"], float); n = n / np.linalg.norm(n)
        if not (isl_of == X).any(): info.append(dict(cut=ci, ok=False, why="island not found")); continue
        if (piece[isl_of == X] < 0).all():
            piece[isl_of == X] = CUT_BASE + 1000 * X; nxt[X] = 1
        d = (pc - o) @ n; split = []
        for p in sorted(set(piece[(isl_of == X)].tolist())):
            m = piece == p
            if (m & (d > 0)).sum() >= min_side and (m & (d <= 0)).sum() >= min_side:
                new = CUT_BASE + 1000 * X + nxt[X]; nxt[X] += 1; piece[m & (d > 0)] = new; split.append((p, new))
        info.append(dict(cut=ci, ok=bool(split), island=X, splits=[dict(back=a, front=b) for a, b in split], why=None if split else "plane does not cross this island"))
    return piece, info


def cut_stage(glb, work):
    """Execute the approved plane cuts of kit.config.json -> cuts.json (pieces with real statistics, contacts between halves). Run before `classify`."""
    import numpy as np, bpy
    from scipy.spatial import cKDTree
    t0 = time.time()
    an = json.load(open(os.path.join(work, "analysis.json"))); cfgp = os.path.join(work, "kit.config.json"); cfg = json.load(open(cfgp))
    cuts = cfg.get("corrections", {}).get("plane_cuts", []); outp = os.path.join(work, "cuts.json")
    if not cuts:
        if os.path.exists(outp): os.remove(outp)
        print("no plane cuts"); return
    bpy.ops.wm.read_factory_settings(use_empty=True); bpy.ops.import_scene.gltf(filepath=glb)
    o = [x for x in bpy.data.objects if x.type == "MESH"][0]; me = o.data
    _, pc, _, isl_of = polygon_parts(me, an, dict(parts={}, necks={}, corrections={}))
    piece, info = apply_cuts(isl_of, pc, cuts)
    npoly = len(me.polygons); nl = len(me.loops); loops = np.empty(nl, int); me.loops.foreach_get("vertex_index", loops)
    st = np.empty(npoly, int); tt = np.empty(npoly, int); me.polygons.foreach_get("loop_start", st); me.polygons.foreach_get("loop_total", tt)
    nv = len(me.vertices); co = np.empty(nv * 3); me.vertices.foreach_get("co", co); co = co.reshape(-1, 3)
    area = np.empty(npoly); me.polygons.foreach_get("area", area)
    diag = float(np.linalg.norm(np.array(an["bbox"][1]) - np.array(an["bbox"][0]))); I = {d["id"]: d for d in an["islands"]}
    pieces = []; replaced = sorted({int(c["island"]) for c in cuts if (isl_of == int(c["island"])).any()})
    for pid in sorted(set(piece[piece >= 0].tolist())):
        ix = np.where(piece == pid)[0]; V = np.unique(np.concatenate([loops[st[i]:st[i] + tt[i]] for i in ix])); P = co[V]
        Q = P - P.mean(0); ev, evec = np.linalg.eigh(Q.T @ Q / len(Q)); base = I[(pid - CUT_BASE) // 1000]
        pieces.append(dict(id=int(pid), faces=len(ix), area=float(area[ix].sum()), thin=evec[:, 0].tolist(), closed=base["closed"], lo=P.min(0).tolist(), hi=P.max(0).tolist(), c=P.mean(0).tolist(), cut_of=base["id"]))
    # contacts: between halves of a cut (polygons within the contact distance of the plane) and old contacts re-homed to the piece that owns the nearest polygon
    contacts = []; tol = 0.015 * diag
    for ci, inf in enumerate(info):
        if not inf["ok"]: continue
        c = cuts[ci]; n = np.array(c["normal"], float); n /= np.linalg.norm(n); d = (pc - np.array(c["origin"])) @ n
        for sp in inf["splits"]:
            A = np.where((piece == sp["front"]) & (d < tol))[0]; B = np.where((piece == sp["back"]) & (d > -tol))[0]
            pts = pc[np.concatenate([A, B])]
            if len(pts) >= 3: contacts.append(dict(a=sp["back"], b=sp["front"], n=int(len(pts)), p=pts.mean(0).tolist(), pts=np.round(pts[:: max(1, len(pts) // 300)], 5).tolist(), cut=ci))
    own = {}
    for X in replaced:
        ix = np.where(isl_of == X)[0]; own[X] = (cKDTree(pc[ix]), piece[ix])
    for k in an["contacts"]:
        if k["a"] not in replaced and k["b"] not in replaced: continue
        sides = []
        for key in ("a", "b"):
            if k[key] in own:
                tree, pcs = own[k[key]]; g = {}
                for p in k["pts"]: g.setdefault(int(pcs[tree.query(p)[1]]), []).append(p)
                sides.append(list(g.items()))
            else: sides.append([(k[key], None)])
        for ia, pa in sides[0]:
            for ib, pb in sides[1]:
                pts = pa or pb or k["pts"]; contacts.append(dict(a=ia, b=ib, n=max(1, len(pts) * k["n"] // max(len(k["pts"]), 1)), p=np.mean(pts, axis=0).tolist(), pts=pts))
    assign = {}; labels = {}
    for ci, inf in enumerate(info):
        if not inf["ok"]: continue
        for sp in inf["splits"]:
            if cuts[ci].get("front_label"): labels[str(sp["front"])] = cuts[ci]["front_label"]
            if cuts[ci].get("back_label") and str(sp["back"]) not in labels: labels[str(sp["back"])] = cuts[ci]["back_label"]
            if cuts[ci].get("front"): assign[str(sp["front"])] = cuts[ci]["front"]
            if cuts[ci].get("back") and str(sp["back"]) not in assign: assign[str(sp["back"])] = cuts[ci]["back"]
    json.dump(dict(replaced=replaced, islands=pieces, contacts=contacts, assign=assign, labels=labels, info=info, seconds=round(time.time() - t0, 2)), open(outp, "w"))
    print("cuts:", [(i.get("island"), i["ok"], i["why"]) for i in info], "pieces", len(pieces), f"{time.time() - t0:.1f}s")


# ------------------------------------------------------------------ shared: polygons of the ORIGINAL mesh -> parts (used by geometry stages)
def polygon_parts(mesh, an, cfg):
    """Map every polygon of the untouched imported mesh to a part id from kit.config.json. Islands are rebuilt by vertex position (no welding of the
    real mesh), matched to analysis islands by centroid + face count; neck-cut islands are split by the same axis bins as the planner."""
    import numpy as np
    nv = len(mesh.vertices); co = np.empty(nv * 3); mesh.vertices.foreach_get("co", co); co = co.reshape(-1, 3)
    key = {}; vid = np.empty(nv, int)
    for i, p in enumerate(np.round(co * 2e6).astype(np.int64)):
        vid[i] = key.setdefault(tuple(p), len(key))
    npoly = len(mesh.polygons); loops = np.empty(len(mesh.loops), int); mesh.loops.foreach_get("vertex_index", loops)
    starts = np.empty(npoly, int); tot = np.empty(npoly, int); mesh.polygons.foreach_get("loop_start", starts); mesh.polygons.foreach_get("loop_total", tot)
    parent = list(range(npoly))
    def find(a):
        while parent[a] != a: parent[a] = parent[parent[a]]; a = parent[a]
        return a
    edge_owner = {}                                   # islands = polygons connected through shared EDGES (touching at a single vertex does not join them)
    for pi, (s_, t_) in enumerate(zip(starts, tot)):
        vs = vid[loops[s_:s_ + t_]]
        for k in range(t_):
            e = (min(vs[k], vs[(k + 1) % t_]), max(vs[k], vs[(k + 1) % t_]))
            if e in edge_owner: parent[find(pi)] = find(edge_owner[e])
            else: edge_owner[e] = pi
    lab = np.array([find(pi) for pi in range(npoly)]); uniq = {l: n for n, l in enumerate(sorted(set(lab)))}; lab = np.array([uniq[l] for l in lab])
    pc = np.array([co[loops[s_:s_ + t_]].mean(0) for s_, t_ in zip(starts, tot)])
    groups = {g: np.where(lab == g)[0] for g in range(len(uniq))}
    gcen = {g: pc[ix].mean(0) for g, ix in groups.items()}
    out = np.full(npoly, -1); isl_of = np.full(npoly, -1); iso = {d["id"]: d for d in an["islands"]}
    used = set(); gl = {}
    for d in an["islands"]:                           # match each analysis island to the unused polygon group with nearest centroid and similar size
        cands = [(np.linalg.norm(gcen[g] - np.array(d["c"])) + 1e-4 * abs(len(groups[g]) - d["faces"]), g) for g in groups if g not in used and abs(len(groups[g]) - d["faces"]) <= max(4, 0.02 * d["faces"])]
        if not cands: continue
        g = min(cands)[1]; used.add(g); gl[d["id"]] = g; isl_of[groups[g]] = d["id"]
    island_part = {i: int(p) for p, v in cfg["parts"].items() for i in v["islands"]}
    necks = {int(k): v for k, v in cfg.get("necks", {}).items() if v}
    for iid, g in gl.items():
        ix = groups[g]
        if iid in necks:
            pr = iso[iid]["profile"]; ax = np.array(pr["axis"]); org = np.array(pr["origin"]); NB = len(pr["perim"]) - 1
            edges = [0] + [c["bin"] for c in necks[iid]] + [NB]
            t = (pc[ix] - org) @ ax; b = np.clip(((t - pr["t0"]) / (pr["t1"] - pr["t0"] + 1e-12) * NB).astype(int), 0, NB - 1)
            seg = np.array([max(j for j in range(len(edges) - 1) if edges[j] <= bb) for bb in b])
            for k in set(seg): out[ix[seg == k]] = island_part.get(1000 * (iid + 1) + int(k), island_part.get(iid, -1))
        else: out[ix] = island_part.get(iid, -1)
    cuts = cfg.get("corrections", {}).get("plane_cuts", [])
    if cuts and cfg.get("parts"):
        piece, _ = apply_cuts(isl_of, pc, cuts)
        for pid in set(piece[piece >= 0].tolist()): out[piece == pid] = island_part.get(pid, -1)
    return out, pc, lab, isl_of


def apply_corrections(work, corr_json):
    """Merge corrections.json from tools/kit_corrector into kit.config.json and re-run classify (a second run of the same file is a no-op)."""
    cfgp = os.path.join(work, "kit.config.json"); cfg = json.load(open(cfgp)); new = json.load(open(corr_json))["corrections"]
    cur = cfg.setdefault("corrections", {})
    cur.setdefault("assign", {}).update(new.get("assign", {}))
    for k in ("plane_cuts", "joints"):
        have = {json.dumps(x, sort_keys=True) for x in cur.get(k, [])}
        cur[k] = cur.get(k, []) + [x for x in new.get(k, []) if json.dumps(x, sort_keys=True) not in have]
    mc = json.load(open(corr_json)).get("manual_correction")      # recorded by the corrector tool (active seconds only); reported separately from automatic processing time
    if mc:
        m = cfg.get("manual_correction") or dict(seconds=0, actions=0, sessions=0); cfg["manual_correction"] = m; m["seconds"] += mc.get("seconds", 0); m["actions"] += mc.get("actions", 0); m["sessions"] += 1
    json.dump(cfg, open(cfgp, "w"), indent=1); classify(work, None); report(work)


def export_viewer(glb, work):
    """viewer.json for tools/kit_corrector: per-polygon island + part ids, part/module tables, L/R island partners, current connectors."""
    import numpy as np, bpy
    an = json.load(open(os.path.join(work, "analysis.json"))); cfg = json.load(open(os.path.join(work, "kit.config.json")))
    bpy.ops.wm.read_factory_settings(use_empty=True); bpy.ops.import_scene.gltf(filepath=glb)
    o = [x for x in bpy.data.objects if x.type == "MESH"][0]
    part, pc, lab, isl = polygon_parts(o.data, an, cfg)
    lat = 0 if (an["bbox"][1][0] - an["bbox"][0][0]) < (an["bbox"][1][1] - an["bbox"][0][1]) else 1
    mid = (an["bbox"][1][lat] + an["bbox"][0][lat]) / 2; I = {d["id"]: d for d in an["islands"]}
    partner = {}
    for i, a in I.items():
        m = np.array(a["c"]); m[lat] = 2 * mid - m[lat]
        c = [(np.linalg.norm(np.array(b["c"]) - m), j) for j, b in I.items() if j != i and abs(b["faces"] - a["faces"]) < 0.25 * max(a["faces"], 20)]
        if c and min(c)[0] < 0.05 * np.linalg.norm(np.array(an["bbox"][1]) - np.array(an["bbox"][0])): partner[i] = min(c)[1]
    json.dump(dict(source=cfg["source"], face_island=isl.tolist(), face_part=part.tolist(), lat=lat, mid=mid, bbox=an["bbox"], partner=partner,
                   parts={p: dict(name=v["name"], module=v["module"], islands=v["islands"]) for p, v in cfg["parts"].items()},
                   modules=sorted({v["module"] for v in cfg["parts"].values()}), connectors=cfg["connectors"],
                   islands={str(i): dict(c=d["c"], faces=d["faces"]) for i, d in I.items()}), open(os.path.join(work, "viewer.json"), "w"))
    print("viewer.json written")


if __name__ == "__main__":
    ap = argparse.ArgumentParser(); ap.add_argument("cmd"); ap.add_argument("a"); ap.add_argument("b", nargs="?"); ap.add_argument("c", nargs="?"); ap.add_argument("--forward")
    args = ap.parse_args(sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else sys.argv[1:])
    if args.cmd == "analyze": analyze(args.a, args.b)
    elif args.cmd == "classify": classify(args.a, args.b, args.forward); report(args.a)
    elif args.cmd == "report": report(args.a)
    elif args.cmd == "viewer": export_viewer(args.a, args.b)
    elif args.cmd == "apply": apply_corrections(args.a, args.b)
    elif args.cmd == "cut": cut_stage(args.a, args.b)


