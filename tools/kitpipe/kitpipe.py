#!/usr/bin/env python3
"""kitpipe - semi-automatic model-kit planning from ONE Meshy GLB.   (stages 1-4 implemented; see README.md)

  python kitpipe.py analyze  model.glb  work/NAME            # islands + contacts  (needs bpy; run once per GLB)
  python kitpipe.py classify work/NAME  quadruped [--forward -x]   # template -> kit.config.json  (no bpy, instant)
  python kitpipe.py report   work/NAME                       # text summary + validation flags
  python kitpipe.py preview  model.glb work/NAME out_prefix  # exploded preview PNGs (needs bpy)

kit.config.json is the SAVED state: template, forward axis, per-island overrides, painter regions. Re-running classify
re-applies it, so manual corrections are never lost. The source GLB is only ever read.
"""
import sys, os, json, hashlib, math, argparse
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
        isl.append(dict(id=i, faces=len(fs), area=float(sum(f.calc_area() for f in fs)), thin=evec[:, 0].tolist(),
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
                disc=int(d["closed"] and e[0] / max(e[2], 1e-9) < 0.65 and e[1] / max(e[2], 1e-9) > 0.8))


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


def classify(work, template, forward=None):
    import numpy as np
    an = json.load(open(os.path.join(work, "analysis.json")))
    cfgp = os.path.join(work, "kit.config.json")
    cfg = json.load(open(cfgp)) if os.path.exists(cfgp) else {}
    tpl_name = template or cfg.get("template", "quadruped")
    tpl = json.load(open(os.path.join(HERE, "templates", tpl_name + ".json")))
    fr = frame(an, forward or cfg.get("forward"))
    over = cfg.get("assign", {}); merge = {int(k): int(v) for k, v in cfg.get("merge", {}).items()}
    diag = float(np.linalg.norm(np.array(an["bbox"][1]) - np.array(an["bbox"][0])))
    an, necks = split_at_necks(an, tpl, cfg, diag, fr)
    I = {d["id"]: d for d in an["islands"]}
    mod, limb = {}, {}
    for d in an["islands"]:
        d["v"] = island_vars(d, fr)
        if str(d["id"]) in over: mod[d["id"]] = over[str(d["id"])]; continue
        for m in tpl["modules"]:      # segments of a fused island belong to the module of the whole island
            if eval(m["rule"], {"__builtins__": {}}, dict(d.get("pv") or d["v"], c_v=d["v"]["c_v"], abs=abs, min=min, max=max)):
                name = m["name"].replace("{side}", "R" if d["v"]["c_v"] > 0 else "L"); mod[d["id"]] = name; limb[name] = m.get("limb", False); break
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
    # 2. parts = islands; merge details until the part count is inside the template target (smallest first, never across modules)
    parent_of = {i: i for i in I}
    def find(i):
        while parent_of[i] != i: i = parent_of[i]
        return i
    for i, j in merge.items(): parent_of[find(i)] = find(j)
    def pgroups():
        g = {}
        for i in I: g.setdefault(find(i), []).append(i)
        return g
    def touch(ga, gb):
        return sum(adj.get(i, {}).get(j, 0) for i in ga for j in gb)
    auto_merged = {}
    target_hi = cfg.get("target_parts", tpl["target_parts"])[1]
    while True:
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
    # names: Module_Kind_nn ordered along the creature
    cnt = Counter()
    for p in sorted(pv, key=lambda p: (pv[p]["module"], I[p]["v"]["c_u"])):
        var = I[p]["v"]; kind = "Disc" if var["disc"] else "Plate" if var["flat"] < 0.22 else "Spike" if var["flat"] < 0.35 and var["span_u"] > 0.1 else "Block"
        if len(pv[p]["islands"]) > 3: kind = "Group"
        m = pv[p]["module"]; cnt[(m, kind)] += 1
        pv[p]["name"] = f"{m.replace(' ', '_')}_{kind}_{cnt[(m, kind)]:02d}"; pv[p]["var"] = {k: round(float(x), 3) for k, x in I[p]["v"].items()}
    # 3. connectors from the REAL contact patch between the two parts
    pairs = {}
    for k in an["contacts"]:
        a, b = of[k["a"]], of[k["b"]]
        if a != b: pairs.setdefault((min(a, b), max(a, b)), []).extend(k["pts"])
    mods = {}
    for p, d in pv.items(): mods.setdefault(d["module"], []).append(p)
    root = {m: max(ps, key=lambda p: pv[p]["faces"]) for m, ps in mods.items()}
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
        disc = [i for p in (par, ch) for i in pv[p]["islands"] if I[i]["v"]["disc"] and I[i]["faces"] > 60]
        if ctype == "root" or ctype == "peg" or ctype == "axle":
            if disc and ctype != "keyed" and len(pv[ch]["islands"]) + len(pv[par]["islands"]) > 0 and any(np.linalg.norm(np.array(I[i]["c"]) - pos) < 0.08 * diag for i in disc):
                i = min(disc, key=lambda i: np.linalg.norm(np.array(I[i]["c"]) - pos)); ctype = "axle"; pos = np.array(I[i]["c"]); axis = np.array(I[i]["thin"])
                r = max(0.3 * min(I[i]["hi"][k] - I[i]["lo"][k] for k in range(3)) * 2, r) if False else r
            elif ctype == "axle": ctype = "peg"
        return dict(parent=par, child=ch, type=ctype, pos=[round(float(x), 4) for x in pos], axis=[round(float(x), 4) for x in axis],
                    radius=round(float(r), 4), length=round(float(3 * r), 4), confidence=round(conf, 2), notes=note)
    conns = []
    for m, ps in mods.items():
        r = root[m]
        if m != "Chassis":
            best = max(((len(pairs.get((min(r, q), max(r, q)), [])), q) for q in mods["Chassis"]), default=(0, None))
            par = best[1] if best[0] else root["Chassis"]
            c = connector(par, r, ctype_of.get(m, "peg")); c["kind"] = "module"; conns.append(c)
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
    for c in conns:
        pv[c["child"]]["connector"] = c["type"]; pv[c["child"]]["parent"] = c["parent"]
    modinfo = {m: dict(root=root[m], parts=ps, order=order_of.get(m, 1), connector=ctype_of.get(m, "root")) for m, ps in mods.items()}
    flags = [dict(island=d["id"], faces=d["faces"], reason="fused island, no reliable neck found - template cut or Region Painter") for d in an["islands"] if d["faces"] > tpl["fused_island_faces"] and "parent_island" not in d and str(d["id"]) not in cfg.get("resolved", [])]
    flags += [dict(island=i, faces=0, reason=f"auto-cut at {len(c)} necks (confidence {[x['confidence'] for x in c]}) - review in preview") for i, c in necks.items() if c]
    cfg_out = dict(template=tpl_name, forward=fr["forward"], source=an["source"], sha256=an["sha256"], target_parts=cfg.get("target_parts", tpl["target_parts"]),
                   assign=over, merge={str(k): v for k, v in merge.items()}, resolved=cfg.get("resolved", []), regions=cfg.get("regions"), approved_connectors=cfg.get("approved_connectors", {}),
                   necks={str(i): c for i, c in necks.items()}, island_info={str(i): dict(c=I[i]["c"], faces=I[i]["faces"]) for i in I}, modules=modinfo, parts={str(p): v for p, v in pv.items()}, connectors=conns, flags=flags,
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


if __name__ == "__main__":
    ap = argparse.ArgumentParser(); ap.add_argument("cmd"); ap.add_argument("a"); ap.add_argument("b", nargs="?"); ap.add_argument("c", nargs="?"); ap.add_argument("--forward")
    args = ap.parse_args(sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else sys.argv[1:])
    if args.cmd == "analyze": analyze(args.a, args.b)
    elif args.cmd == "classify": classify(args.a, args.b, args.forward); report(args.a)
    elif args.cmd == "report": report(args.a)
