"""Calibrates the joints of one kit against the REAL mesh vertices of its blockout GLB (read only, nothing is modified):
 - the pivot is moved to the contact between the moving parts and what they hang on (so the joint really is where the pieces meet);
 - the limit of every axis is the largest angle at which the parts stay joined (the contact points do not open a gap) and do not
   sink into the rest of the model. Mirrored joints get the same (mirrored) range.
Python -I only: the GLB is an untrusted data file."""
import json, struct, math
import numpy as np
from scipy.spatial import cKDTree


def load_points(path, maxpts=1500, seed=7):
    b = open(path, 'rb').read()
    length = struct.unpack('<I', b[8:12])[0]
    off = 12
    js = None
    bn = None
    while off < length:
        cl, ct = struct.unpack('<II', b[off:off + 8])
        off += 8
        chunk = b[off:off + cl]
        off += cl
        if ct == 0x4E4F534A:
            js = json.loads(chunk)
        elif ct == 0x004E4942:
            bn = chunk
    rng = np.random.default_rng(seed)
    out = {}
    for node in js['nodes']:
        if 'mesh' not in node:
            continue
        pts = []
        for prim in js['meshes'][node['mesh']]['primitives']:
            acc = js['accessors'][prim['attributes']['POSITION']]
            bv = js['bufferViews'][acc['bufferView']]
            stride = bv.get('byteStride', 12)
            base = bv.get('byteOffset', 0) + acc.get('byteOffset', 0)
            raw = np.frombuffer(bn, dtype=np.uint8, count=stride * acc['count'], offset=base).reshape(acc['count'], stride)[:, :12]
            pts.append(np.ascontiguousarray(raw).view('<f4').reshape(acc['count'], 3).astype(np.float64))
        p = np.concatenate(pts)
        if len(p) > maxpts:
            p = p[rng.choice(len(p), maxpts, replace=False)]
        out[node['name']] = p
    return out


def rot(axis, deg):
    a = np.array(axis, dtype=float)
    a /= np.linalg.norm(a)
    t = math.radians(deg)
    c, s = math.cos(t), math.sin(t)
    x, y, z = a
    return np.array([[c + x * x * (1 - c), x * y * (1 - c) - z * s, x * z * (1 - c) + y * s],
                     [y * x * (1 - c) + z * s, c + y * y * (1 - c), y * z * (1 - c) - x * s],
                     [z * x * (1 - c) - y * s, z * y * (1 - c) + x * s, c + z * z * (1 - c)]])


def turn(pts, pivot, axes, degs):
    r = np.eye(3)
    for ax, d in zip(axes, degs):
        r = r @ rot(ax, d)
    return (pts - pivot) @ r.T + pivot


def descendants(joints, jid):
    out = [jid]
    for j in joints:
        if j['parent'] == jid:
            out += descendants(joints, j['id'])
    return out


def calibrate(kit, joints, pts, body_names, verbose=True):
    allpts = np.concatenate(list(pts.values()))
    L = float(allpts[:, 0].max() - allpts[:, 0].min())
    tau = 0.03 * L
    by_id = {j['id']: j for j in joints}
    report = []
    for j in joints:
        ids = descendants(joints, j['id'])
        m_names = sorted({p for i in ids for p in by_id[i]['parts'] if p in pts})
        if not m_names:
            continue
        gap_names = [p for p in (by_id[j['parent']]['parts'] if j['parent'] else body_names) if p in pts and p not in m_names]
        if not gap_names:
            gap_names = [p for p in body_names if p in pts]
        static_names = [n for n in pts if n not in m_names]
        M = np.concatenate([pts[n] for n in m_names])
        G = np.concatenate([pts[n] for n in gap_names])
        gt = cKDTree(G)
        d0, i0 = gt.query(M)
        k = int(min(max(0.04 * len(M), 25), 300))
        order = np.argsort(d0)[:k]
        C0 = M[order]
        partner = G[i0[order]]
        # the pivot: where the moving parts meet what they hang on (only if it is near the generic pivot)
        cand = (C0.mean(axis=0) + partner.mean(axis=0)) / 2.0
        gen = np.array(j['pivot'])
        moved = float(np.linalg.norm(cand - gen))
        pivot = cand if moved < 0.18 * L else gen
        gap0 = float(np.percentile(gt.query(C0)[0], 90))
        boxes = []
        for n in static_names:
            if j['kind'] == 'jaw' and n.startswith('Head_'):
                continue                         # the jaw sits inside the head's boxes by design
            lo, hi = pts[n].min(axis=0), pts[n].max(axis=0)
            c = (lo + hi) / 2.0
            h = (hi - lo) / 2.0 * 0.70
            if (h > 0.02).all():
                boxes.append((c - h, c + h))

        def inside(P):
            cnt = np.zeros(len(P), dtype=bool)
            for lo, hi in boxes:
                cnt |= ((P >= lo) & (P <= hi)).all(axis=1)
            return float(cnt.mean())
        in0 = inside(M)
        axes = [a['axis'] for a in j['axes']]

        def ok(degs):
            Mt = turn(M, pivot, axes, degs)
            Ct = turn(C0, pivot, axes, degs)
            gap = float(np.percentile(gt.query(Ct)[0], 90)) - gap0
            return gap <= tau and inside(Mt) - in0 <= 0.06

        lims = []
        for i, a in enumerate(j['axes']):
            res = []
            for sgn, cap in ((-1, a['min']), (1, a['max'])):
                best = 0
                for step in range(1, int(abs(cap)) + 1):
                    degs = [0.0] * len(axes)
                    degs[i] = sgn * step
                    if ok(degs):
                        best = step
                    else:
                        break
                res.append(best * sgn)
            lims.append(res)
        # both axes at once: shrink until the corners hold
        for _ in range(6):
            bad = False
            if len(axes) == 2:
                for s0 in (-1, 1):
                    for s1 in (-1, 1):
                        d0_ = (lims[0][1] if s0 > 0 else lims[0][0]) * 0.85
                        d1_ = (lims[1][1] if s1 > 0 else lims[1][0]) * 0.85
                        if not ok([d0_, d1_]):
                            bad = True
            if not bad:
                break
            lims = [[int(v * 0.85) for v in r] for r in lims]
        report.append((j['id'], round(moved, 2), lims, round(gap0, 3), len(M)))
        j['pivot'] = [round(float(x), 4) for x in pivot]
        for i, a in enumerate(j['axes']):
            a['min'], a['max'] = int(lims[i][0]), int(lims[i][1])
    # a mirrored pair gets the same range (mirrored)
    idx = {j['id']: j for j in joints}
    done = set()
    for j in joints:
        if j['side'] == '' or j['id'] in done:
            continue
        m = j['module']
        other = m[:-1] + ('R' if m.endswith('L') else 'L')
        oid = other + j['id'][len(m):]
        o = idx.get(oid)
        if o is None or len(o['axes']) != len(j['axes']):
            continue
        for a, b in zip(j['axes'], o['axes']):
            s = b['mirror'] * a['mirror']
            blo, bhi = (b['min'] * s, b['max'] * s) if s > 0 else (b['max'] * s, b['min'] * s)
            lo, hi = max(a['min'], blo), min(a['max'], bhi)
            a['min'], a['max'] = lo, hi
            b['min'], b['max'] = (lo * s, hi * s) if s > 0 else (hi * s, lo * s)
        done.add(j['id'])
        done.add(oid)
    for j in joints:                                     # an axis with almost no room is not offered
        if len(j['axes']) == 2:
            keep = [a for a in j['axes'] if a['max'] - a['min'] >= 8]
            if len(keep) == 1:
                j['axes'] = keep
    if verbose:
        for r in report:
            print("   %-26s pivot moved %.2f  limits %s  (gap %.3f, %d pts)" % r)
    return report
