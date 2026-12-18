"""Turn a Meshy auto-rig (GLB with a skin) into a rigid-joint map for our separated plastic parts.

Usage: python -I tools/rig_to_joints.py <rig.glb> <our_assembled.glb> <out.json>
Reads only glTF JSON + accessor bounds (no geometry upload, no Blender needed). The rig is never used for skinning: only its joint
centres, hierarchy and names. Our parts are assigned to the nearest bone segment; the result is a DRAFT for human correction.
Treat the input files as untrusted data: run with -I, from a directory that holds nothing else.
"""
import json, struct, sys, itertools
import numpy as np


def load(p):
    b = open(p, 'rb').read()
    if b[:4] != b'glTF':
        raise SystemExit('not a GLB: ' + p)
    n, = struct.unpack('<I', b[12:16])
    return json.loads(b[20:20 + n])


def quat_mat(q):
    x, y, z, w = q
    return np.array([[1-2*(y*y+z*z), 2*(x*y-z*w), 2*(x*z+y*w)], [2*(x*y+z*w), 1-2*(x*x+z*z), 2*(y*z-x*w)], [2*(x*z-y*w), 2*(y*z+x*w), 1-2*(x*x+y*y)]])


def local(n):
    if 'matrix' in n:
        return np.array(n['matrix']).reshape(4, 4).T
    S = np.diag(list(n.get('scale', [1, 1, 1])) + [1])
    R = np.eye(4); R[:3, :3] = quat_mat(n.get('rotation', [0, 0, 0, 1]))
    T = np.eye(4); T[:3, 3] = n.get('translation', [0, 0, 0])
    return T @ R @ S


def worlds(g):
    nodes = g['nodes']; parent = {}; W = {}
    for i, n in enumerate(nodes):
        for c in n.get('children', []):
            parent[c] = i
    def w(i):
        if i not in W:
            W[i] = (w(parent[i]) if i in parent else np.eye(4)) @ local(nodes[i])
        return W[i]
    for i in range(len(nodes)):
        w(i)
    return W, parent


def node_box(g, W, i):
    n = g['nodes'][i]; lo = np.full(3, 1e9); hi = np.full(3, -1e9)
    for pr in g['meshes'][n['mesh']]['primitives']:
        a = g['accessors'][pr['attributes']['POSITION']]
        mn, mx = np.array(a['min']), np.array(a['max'])
        for c in itertools.product(*zip(mn, mx)):
            p = (W[i] @ np.append(c, 1))[:3]; lo = np.minimum(lo, p); hi = np.maximum(hi, p)
    return lo, hi


def role(name):
    """Mechanical role of a Meshy bone name."""
    n = name.lower()
    base = n.split('_')[0]
    idx = int(n.split('_')[-1]) if n.split('_')[-1].isdigit() else 0
    side = 'R' if '.r' in n else 'L' if '.l' in n else ''
    if base.startswith('spine'):
        return 'spine'
    if base.startswith('tail'):
        return 'tail%d' % idx
    if base.startswith('head'):
        return {1: 'neck', 2: 'head', 3: 'snout'}.get(idx, 'head_detail%d' % idx)
    for leg, label in (('frontleg', 'fore'), ('rearleg', 'hind')):
        if base.startswith(leg):
            return '%s_%s_%s' % (label, side, {1: 'hip', 2: 'knee', 3: 'ankle'}.get(idx, str(idx)))
    if 'foot' in base:
        return ('fore' if base.startswith('front') else 'hind') + '_' + side + '_toe'
    return base


def main(rig_p, our_p, out_p):
    rig, ours = load(rig_p), load(our_p)
    WR, pr = worlds(rig); WO, _ = worlds(ours)
    js = rig['skins'][0]['joints']; jset = set(js)
    pos = {j: WR[j][:3, 3] for j in js}
    # fit: uniform scale from heights, then best of the sign flips on x and z by the mean part-to-bone distance
    rl = np.min([pos[j] for j in js], 0); rh = np.max([pos[j] for j in js], 0)
    parts = {}
    for i, n in enumerate(ours['nodes']):
        if 'mesh' in n:
            lo, hi = node_box(ours, WO, i); parts[n['name']] = ((lo + hi) / 2, hi - lo, lo, hi)
    ol = np.min([p[2] for p in parts.values()], 0); oh = np.max([p[3] for p in parts.values()], 0)
    # rig mesh bbox is the better yardstick than joint extents
    mlo = np.full(3, 1e9); mhi = np.full(3, -1e9)
    for i, n in enumerate(rig['nodes']):
        if 'mesh' in n:
            lo, hi = node_box(rig, WR, i); mlo = np.minimum(mlo, lo); mhi = np.maximum(mhi, hi)
    s = (oh[1] - ol[1]) / (mhi[1] - mlo[1])
    best = None
    for fx, fz in itertools.product((1, -1), (1, -1)):
        M = np.diag([s * fx, s, s * fz])
        pts = np.array([M @ pos[j] for j in js]) - np.array([0, mlo[1] * s, 0])
        # centre in x/z
        pts[:, 0] += ((ol[0] + oh[0]) / 2) - ((np.array([M @ mlo, M @ mhi])[:, 0].mean()))
        pts[:, 2] += ((ol[2] + oh[2]) / 2) - ((np.array([M @ mlo, M @ mhi])[:, 2].mean()))
        d = np.mean([np.min(np.linalg.norm(pts - c[0], axis=1)) for c in parts.values()])
        if best is None or d < best[0]:
            best = (d, fx, fz, pts)
    d, fx, fz, pts = best
    P = {j: pts[k] for k, j in enumerate(js)}
    # bone segment = joint -> each child joint (leaf joints get a short stub)
    segs = []
    for j in js:
        kids = [c for c in rig['nodes'][j].get('children', []) if c in jset]
        for c in kids:
            segs.append((j, P[j], P[c]))
        if not kids:
            segs.append((j, P[j], P[j]))
    def dist(p, a, b):
        ab = b - a; t = 0.0 if np.dot(ab, ab) < 1e-9 else float(np.clip(np.dot(p - a, ab) / np.dot(ab, ab), 0, 1))
        return float(np.linalg.norm(p - (a + ab * t)))
    out = {'fit': {'scale': s, 'flip_x': fx, 'flip_z': fz, 'mean_part_to_bone': d}, 'joints': {}, 'parts': {}}
    for j in js:
        out['joints'][rig['nodes'][j]['name']] = {'role': role(rig['nodes'][j]['name']), 'pivot': [round(float(v), 3) for v in P[j]],
            'parent': rig['nodes'][pr[j]]['name'] if pr.get(j) in jset else None}
    for name, (c, size, lo, hi) in parts.items():
        ranked = sorted(((dist(c, a, b), j) for j, a, b in segs))
        out['parts'][name] = {'joint': rig['nodes'][ranked[0][1]]['name'], 'role': role(rig['nodes'][ranked[0][1]]['name']),
            'distance': round(ranked[0][0], 3), 'runner_up': rig['nodes'][ranked[1][1]]['name'], 'margin': round(ranked[1][0] - ranked[0][0], 3), 'size': [round(float(v), 2) for v in size]}
    json.dump(out, open(out_p, 'w'), indent=1)
    print('fit scale %.3f flips x%d z%d mean part->bone %.3f' % (s, fx, fz, d))
    for name, p in out['parts'].items():
        print('%-24s -> %-16s %-18s d=%.2f margin=%.2f' % (name, p['joint'], p['role'], p['distance'], p['margin']))


if __name__ == '__main__':
    main(*sys.argv[1:4])
