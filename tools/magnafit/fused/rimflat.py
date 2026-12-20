"""Rim flattening for fused masters (run inside Blender on the IN-MEMORY copy of the master that build_pilot cuts; the master file is never touched).
The vertices on a cut between exactly two components are moved onto the best-fit plane of that cut when the loop is planar enough and the move is small.
Both neighbours move the same vertices, so the parts still mate exactly; UVs and custom normals are untouched, only the positions of the rim vertices change (REPAIR class: limited boundary cleanup).
Returns a report dict."""
import numpy as np

def flatten(me, comp, max_move_frac=0.05, max_planarity=0.12):
    npoly = len(me.polygons); nv = len(me.vertices)
    co = np.empty(nv * 3); me.vertices.foreach_get("co", co); co = co.reshape(nv, 3)
    q = np.round(co / 1e-6).astype(np.int64); _, wid = np.unique(q, axis=0, return_inverse=True); wid = wid.reshape(-1); nw = wid.max() + 1
    lv = np.empty(len(me.loops), np.int64); me.loops.foreach_get("vertex_index", lv)
    ls = np.empty(npoly, np.int64); lt = np.empty(npoly, np.int64); me.polygons.foreach_get("loop_start", ls); me.polygons.foreach_get("loop_total", lt)
    face_of = np.repeat(np.arange(npoly), lt); wl = wid[lv]; cl = comp[face_of]
    # components touching each welded vertex: min and max comp id, count of distinct (via sort)
    order = np.lexsort((cl, wl)); w_s = wl[order]; c_s = cl[order]
    first = np.r_[True, (w_s[1:] != w_s[:-1]) | (c_s[1:] != c_s[:-1])]            # unique (vertex, comp) pairs
    uw = w_s[first]; uc = c_s[first]; cnt = np.bincount(uw, minlength=nw)
    two = np.nonzero(cnt == 2)[0]; mask = np.isin(uw, two); uw2 = uw[mask]; uc2 = uc[mask].reshape(-1, 2)    # pairs come in order, 2 per vertex
    vtx = uw2[::2]; pair = uc2
    rep = np.zeros((nw, 3)); rep[wid] = co
    groups = {}
    for v, (a, b) in zip(vtx, pair): groups.setdefault((int(a), int(b)), []).append(int(v))
    newpos = rep.copy(); moved = 0; report = {}
    for (a, b), vs in groups.items():
        if len(vs) < 12: continue
        P = rep[vs]; c = P.mean(0); u, s, vt = np.linalg.svd(P - c, full_matrices=False); size = float(np.linalg.norm(P.max(0) - P.min(0)))
        if s[1] <= 1e-12 or s[2] / s[1] > max_planarity: report["%d-%d" % (a, b)] = dict(skipped="not planar", planarity=round(float(s[2] / max(s[1], 1e-12)), 3)); continue
        n = vt[2]; d = (P - c) @ n; mv = np.abs(d)
        if mv.max() > max_move_frac * size: report["%d-%d" % (a, b)] = dict(skipped="move too large", move=round(float(mv.max() / size), 3)); continue
        newpos[vs] = P - np.outer(d, n); moved += len(vs); report["%d-%d" % (a, b)] = dict(verts=len(vs), max_move_frac=round(float(mv.max() / size), 4), mean_move_frac=round(float(mv.mean() / size), 4))
    if moved:
        co2 = newpos[wid]; me.vertices.foreach_set("co", co2.reshape(-1)); me.update()
    report["_moved_vertices"] = moved
    return report
