"""python tools/magnafit/fused/fused_qa.py <kit>...   (system python)  Classification of the candidate kits in build/fused/<kit>/ BEFORE anything is installed.
Fixed rules (never relaxed to force a pass):
 FAIL   an open / non-manifold / multi-shell component, UV or normal change on exterior faces, missing master faces, floating or unsupported module, rim roughness > 1.60 on any loop >= 0.02 (master units)
 REVIEW rim roughness 1.25-1.60, unequal L/R component counts, fragments flagged for review
 PASS   everything else.   Writes build/fused/<kit>/qa.json and prints one line per kit."""
import sys, os, json, subprocess
REPO = os.path.abspath(os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "..", ".."))
BL = r"C:\Program Files\Blender Foundation\Blender 5.2\blender.exe"
def qa(k):
    W = os.path.join(REPO, "build", "fused", k); P = os.path.join(W, "prod"); q = json.load(open(os.path.join(W, "qc.json")))["components"]; kd = json.load(open(os.path.join(P, k + ".kitdata.json")))
    env = dict(os.environ, CA_KD=os.path.join(P, k + ".kitdata.json"), CA_GLB=os.path.join(P, k + "_blockout.glb"))
    subprocess.run([BL, "-b", "-P", os.path.join(REPO, "tools", "magnafit", "rollout", "contact_audit.py"), "--", k, os.path.join(W, "audit.json")], env=env, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
    au = json.load(open(os.path.join(W, "audit.json"))); em = json.load(open(os.path.join(P, k + ".export_map.json")))
    fail = []; review = []; rough = 0.0
    for n, r in q.items():
        c = r["qc"]
        if c["open_boundary_edges"] or c["non_manifold_edges"] or c["welded_shells"] != 1: fail.append("%s open/nm/shells %s/%s/%s" % (n, c["open_boundary_edges"], c["non_manifold_edges"], c["welded_shells"]))
        if c.get("uv_max_diff", 0) > 1e-4 or c.get("normals_dot", 1) < 0.98 or c.get("missing_faces", 0): fail.append("%s exterior changed uv=%s nd=%s missing=%s" % (n, c.get("uv_max_diff"), c.get("normals_dot"), c.get("missing_faces")))
        for size, ratio in r.get("rim_rough", []):
            if size >= 0.02: rough = max(rough, ratio)
    if rough > 1.60: fail.append("rim roughness %.2f" % rough)
    elif rough > 1.25: review.append("rim roughness %.2f" % rough)
    flags = au.get("flags", 0); fl = au.get("floating_total", 0)
    if flags: fail.append("contact audit flags %s %s" % (flags, au.get("counts")))
    mods = {}
    for n, m in kd["modules"].items(): mods[m] = mods.get(m, 0) + 1
    asym = {m[:-2]: (mods[m], mods.get(m[:-2] + " R")) for m in mods if m.endswith(" L") and mods.get(m[:-2] + " R") != mods[m]}
    if asym: review.append("L/R counts %s" % asym)
    if em.get("fragments_for_review"): review.append("fragments for review %s" % list(em["fragments_for_review"]))
    status = "FAIL" if fail else ("REVIEW" if review else "PASS")
    res = dict(kit=k, status=status, parts=len(kd["modules"]), modules=mods, fail=fail, review=review, rim_rough_max=round(rough, 2), floating=fl, debris_excluded=list(em.get("excluded", {})), runners={r: len(v["parts"]) for r, v in kd["runners"].items()})
    json.dump(res, open(os.path.join(W, "qa.json"), "w"), indent=1); print(k, status, "parts", res["parts"], "rough", res["rim_rough_max"], "flags", flags, fail[:2], review[:2]); return res
for k in sys.argv[1:]: qa(k)
