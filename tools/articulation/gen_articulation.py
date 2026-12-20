"""Builds scripts/articulation_data.gd: rigid hierarchical joints for every kit, derived from the geometry of the
assembled blockout (never touches the meshes). Input: work/artic/dump.json from dump_parts.gd (part module + AABB in model space).
Usage: python -I tools/articulation/gen_articulation.py <dump.json> <out.gd>
Frame: forward +x, up +y, side z. Angles are degrees about the axis through the joint's rest-space pivot.
Rotation about +z by a positive angle swings a point below the pivot towards +x (forward)."""
import json, sys, math, os
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))

def vsub(a, b): return [a[i] - b[i] for i in range(3)]
def vadd(a, b): return [a[i] + b[i] for i in range(3)]
def vmul(a, k): return [x * k for x in a]
def dot(a, b): return sum(a[i] * b[i] for i in range(3))
def norm(a):
    l = math.sqrt(dot(a, a)) or 1.0
    return [x / l for x in a]

def centre(p): return [p['p'][i] + p['s'][i] / 2.0 for i in range(3)]
def vol(p): return max(p['s'][0] * p['s'][1] * p['s'][2], 1e-6)

def aabb_of(parts):
    lo = [1e9] * 3; hi = [-1e9] * 3
    for p in parts:
        for i in range(3):
            lo[i] = min(lo[i], p['p'][i]); hi[i] = max(hi[i], p['p'][i] + p['s'][i])
    return lo, hi

def extent_along(p, d):
    """projection range of the part's box on direction d"""
    lo = 1e9; hi = -1e9
    for cx in (0, 1):
        for cy in (0, 1):
            for cz in (0, 1):
                c = [p['p'][0] + cx * p['s'][0], p['p'][1] + cy * p['s'][1], p['p'][2] + cz * p['s'][2]]
                t = dot(c, d)
                lo = min(lo, t); hi = max(hi, t)
    return lo, hi

def wmean(parts):
    tot = sum(vol(p) for p in parts)
    c = [0.0] * 3
    for p in parts:
        cc = centre(p)
        for i in range(3):
            c[i] += cc[i] * vol(p) / tot
    return c

X = [1.0, 0.0, 0.0]; Y = [0.0, 1.0, 0.0]; Z = [0.0, 0.0, 1.0]

def ax(axis, mn, mx, label, mirror=1):
    return {"axis": axis, "min": mn, "max": mx, "label": label, "mirror": mirror}

def mirror_name(m):
    if m.endswith(" L"): return m[:-2] + " R"
    if m.endswith(" R"): return m[:-2] + " L"
    return ""

FORCE = {}      # (kit, module stem) -> segment count; used by tools/magnafit/rollout/regen_articulation.py to keep L/R chains identical

def chain(mod_parts, body_c, nseg_fn, fractions, force=None):
    """Order parts along the limb axis (from the body outwards) and cut them into segments.
    Returns (segments [[part,...],...], axis d). Parts are never split."""
    cs = [centre(p) for p in mod_parts]
    # start: part centre nearest the body centre; end: farthest
    near = min(range(len(cs)), key=lambda i: sum((cs[i][k] - body_c[k]) ** 2 for k in range(3)))
    far = max(range(len(cs)), key=lambda i: sum((cs[i][k] - cs[near][k]) ** 2 for k in range(3)))
    d = norm(vsub(cs[far], cs[near])) if near != far else [0.0, -1.0, 0.0]
    ts = [dot(c, d) for c in cs]
    t0, t1 = min(ts), max(ts)
    span = max(t1 - t0, 1e-6)
    order = sorted(range(len(cs)), key=lambda i: ts[i])
    n = force or nseg_fn(len(mod_parts))
    segs = [[] for _ in range(n)]
    for i in order:
        f = (ts[i] - t0) / span
        k = 0
        fr = fractions[n] if n in fractions else [(q + 1) / n for q in range(n - 1)]
        while k < n - 1 and f >= fr[k]:
            k += 1
        segs[k].append(mod_parts[i])
    segs = [s for s in segs if s]
    return segs, d

def pivot_between(a_parts, b_parts, d):
    """Pivot on the boundary between two consecutive segments, in the middle of the limb."""
    a_hi = max(extent_along(p, d)[1] for p in a_parts)
    b_lo = min(extent_along(p, d)[0] for p in b_parts)
    tb = (a_hi + b_lo) / 2.0
    # the boundary must lie between the two segments' centres
    ca = dot(wmean(a_parts), d); cb = dot(wmean(b_parts), d)
    tb = min(max(tb, ca), cb)
    c = wmean(a_parts + b_parts)
    return vadd(c, vmul(d, tb - dot(c, d)))

def pivot_root(seg, d, inset=0.12):
    lo = min(extent_along(p, d)[0] for p in seg)
    hi = max(extent_along(p, d)[1] for p in seg)
    t = lo + (hi - lo) * inset
    c = wmean(seg)
    return vadd(c, vmul(d, t - dot(c, d)))

def build(kit, parts):
    mods = {}
    for name, p in parts.items():
        p = dict(p); p['name'] = name
        mods.setdefault(p['m'], []).append(p)
    body = mods.get("Body", [])
    blo, bhi = aabb_of(body) if body else aabb_of(list(mods.values())[0])
    body_c = [(blo[i] + bhi[i]) / 2.0 for i in range(3)]
    joints = []

    def add(jid, mod, kind, parent, pivot, axes, seg, side=""):
        joints.append({"id": jid, "module": mod, "kind": kind, "parent": parent, "side": side,
                       "pivot": [round(x, 4) for x in pivot], "axes": axes, "parts": sorted(p['name'] for p in seg)})

    for mod, mp in mods.items():
        if mod == "Body":
            continue
        side = "L" if mod.endswith(" L") else ("R" if mod.endswith(" R") else "")
        stem = mod[:-2] if side else mod
        front = stem.startswith("Front") or stem in ("Arm",)
        if stem in ("Front Leg", "Hind Leg", "Rear Leg", "Leg"):
            segs, d = chain(mp, body_c, lambda n: 1 if n == 1 else (2 if n == 2 else 3), {2: [0.5], 3: [0.38, 0.74]}, FORCE.get((kit, stem)))
            kinds = ["hip", "knee", "ankle"]
            par = ""
            for i, seg in enumerate(segs):
                kind = kinds[i] if len(segs) == 3 else (["hip", "knee"][i] if len(segs) == 2 else "hip")
                piv = pivot_root(seg, d, 0.10) if i == 0 else pivot_between(segs[i - 1], seg, d)
                if kind == "hip":
                    axes = [ax(Z, -35, 40, "swing back / forward"), ax(X, -14, 14, "splay in / out", -1)]
                elif kind == "knee":
                    axes = [ax(Z, -75, 6, "bend (knee)")]
                else:
                    axes = [ax(Z, -30, 30, "foot up / down")]
                jid = "%s:%s" % (mod, kind)
                add(jid, mod, kind, par, piv, axes, seg, side)
                par = jid
        elif stem == "Arm":
            segs, d = chain(mp, body_c, lambda n: 1 if n == 1 else 2, {2: [0.5]}, FORCE.get((kit, stem)))
            par = ""
            for i, seg in enumerate(segs):
                if i == 0:
                    add("%s:shoulder" % mod, mod, "shoulder", "", pivot_root(seg, d, 0.12), [ax(Z, -70, 70, "swing"), ax(X, -35, 35, "splay", -1)], seg, side)
                    par = "%s:shoulder" % mod
                else:
                    add("%s:elbow" % mod, mod, "elbow", par, pivot_between(segs[i - 1], seg, d), [ax(Z, -8, 105, "bend")], seg, side)
        elif stem == "Head":
            jaw = [p for p in mp if "jaw" in p['name'].lower() and "upper" not in p['name'].lower()]
            skull = [p for p in mp if p not in jaw] or mp
            lo, hi = aabb_of(skull)
            rear = [p for p in skull if centre(p)[0] < lo[0] + (hi[0] - lo[0]) * 0.35] or skull
            c = wmean(rear)
            piv = [lo[0] + (hi[0] - lo[0]) * 0.08, c[1], (lo[2] + hi[2]) / 2.0]
            add("Head:neck", mod, "neck", "", piv, [ax(Y, -55, 55, "look left / right", -1), ax(Z, -30, 35, "look down / up")], mp if not jaw else skull)
            if jaw:
                jl, jh = aabb_of(jaw)
                jc = wmean(jaw)
                add("Head:jaw", mod, "jaw", "Head:neck", [jl[0] + (jh[0] - jl[0]) * 0.1, jh[1] - (jh[1] - jl[1]) * 0.25, jc[2]], [ax(Z, -34, 4, "open (jaw)")], jaw)
        elif stem == "Tail":
            segs, d = chain(mp, body_c, lambda n: 1 if n <= 1 else min(n, 5), {})
            par = ""
            for i, seg in enumerate(segs):
                piv = pivot_root(seg, d, 0.06) if i == 0 else pivot_between(segs[i - 1], seg, d)
                jid = "Tail:%d" % (i + 1)
                lim = 40 if len(segs) == 1 else 30
                add(jid, mod, "tail", par, piv, [ax(Y, -lim, lim, "sway left / right", -1), ax(Z, -lim * 0.8, lim, "lift down / up")], seg)
                par = jid
        elif stem == "Pincer":
            segs, d = chain(mp, body_c, lambda n: 1 if n == 1 else 2, {2: [0.5]}, FORCE.get((kit, stem)))
            par = ""
            for i, seg in enumerate(segs):
                if i == 0:
                    add("%s:arm" % mod, mod, "pincer_arm", "", pivot_root(seg, d, 0.1), [ax(Y, -40, 40, "swing", -1), ax(Z, -15, 20, "lift")], seg, side)
                    par = "%s:arm" % mod
                else:
                    add("%s:claw" % mod, mod, "claw", par, pivot_between(segs[i - 1], seg, d), [ax(Y, -32, 32, "open", -1)], seg, side)
        elif stem in ("Leg 1", "Leg 2", "Leg 3"):
            segs, d = chain(mp, body_c, lambda n: 1 if n == 1 else 2, {2: [0.5]}, FORCE.get((kit, stem)))
            par = ""
            for i, seg in enumerate(segs):
                if i == 0:
                    add("%s:hip" % mod, mod, "spider_hip", "", pivot_root(seg, d, 0.08), [ax(Y, -28, 28, "swing", -1), ax(X, -22, 22, "lift", -1)], seg, side)
                    par = "%s:hip" % mod
                else:
                    add("%s:knee" % mod, mod, "spider_knee", par, pivot_between(segs[i - 1], seg, d), [ax(X, -40, 40, "bend", -1)], seg, side)
        elif stem == "Top Mount":
            lo, hi = aabb_of(mp)
            c = [(lo[0] + hi[0]) / 2.0, lo[1] + (hi[1] - lo[1]) * 0.15, (lo[2] + hi[2]) / 2.0]
            add("Top Mount:turn", mod, "turret", "", c, [ax(Y, -150, 150, "turn", -1)], mp)
        elif stem == "Pod":
            lo, hi = aabb_of(mp)
            c = [(lo[0] + hi[0]) / 2.0, (lo[1] + hi[1]) / 2.0, (lo[2] + hi[2]) / 2.0]
            add("%s:pod" % mod, mod, "pod", "", c, [ax(Z, -30, 30, "tilt")], mp, side)
        else:
            print("UNHANDLED module", kit, mod)
    # every part belongs to a joint or the body
    owned = {p for j in joints for p in j["parts"]}
    free = sorted(set(parts) - owned)
    return {"joints": joints, "body": free}

def main():
    dump = json.load(open(sys.argv[1]))
    glb_root = sys.argv[3] if len(sys.argv) > 3 else None
    out = {}
    for kit, parts in dump.items():
        out[kit] = build(kit, parts)
        j = out[kit]["joints"]
        if glb_root:
            import calibrate
            print("calibrating", kit)
            pts = calibrate.load_points(os.path.join(glb_root, kit, kit + "_blockout.glb"))
            calibrate.calibrate(kit, j, pts, out[kit]["body"])
        print(kit, len(j), "joints,", len(out[kit]["body"]), "body parts")
    # humanoid kits (tools/mecha/nf_export.py) carry their own joints, pivoted on the segmentation skeleton
    mecha = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "mecha", "kits")
    for f in sorted(os.listdir(mecha)):
        if f.endswith("_articulation.json"):
            out[f[:-len("_articulation.json")]] = json.load(open(os.path.join(mecha, f)))
    txt = json.dumps(out, separators=(",", ":"))
    with open(sys.argv[2], "w", encoding="utf-8", newline="\n") as f:
        f.write("class_name ArticulationData\nextends RefCounted\n## Generated by tools/articulation/gen_articulation.py - do not edit by hand.\n\nconst JSON_TEXT := \"\"\"" + txt + "\"\"\"\n")

if __name__ == "__main__":
    main()
