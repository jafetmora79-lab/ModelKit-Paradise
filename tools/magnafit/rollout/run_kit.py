"""Deterministic, resumable MagnaFit batch runner for one or more kits (no Meshy credits, no network).
  python tools/magnafit/rollout/run_kit.py <kit> [kit ...] [--force] [--stage=<name>]   (kit = id from KitDefs.IDS)
Stages (each cached by a hash of its inputs, skipped when unchanged):
  survey -> regions -> recipe -> build -> prune -> metrics -> export
Writes build/magnafit_rollout/<kit>/ (gitignored) and appends one compact record to build/magnafit_rollout/<kit>/result.json.
Installing into the game is a separate, explicit step (install_production.py) taken only for kits that pass the gate."""
import sys, os, json, subprocess, hashlib, time
REPO = os.path.abspath(os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "..", ".."))
T = os.path.join(REPO, "tools", "magnafit"); BL = r"C:\Program Files\Blender Foundation\Blender 5.2\blender.exe"
FWD = {"rhino": "+x", "cheetah": "-x", "hyena": "-x", "panther": "-x", "bull": "-x", "scorpion": "-x", "lobster": "-y", "lion": "-x"}
ARTHROPOD = ("scorpion", "lobster")
OLD_SCALE = {}                                  # game scale of the existing production kit (read from <kit>_kitdata.gd) so size stays identical
def sh(cmd, log, env=None):
    e = dict(os.environ); e.update(env or {})
    with open(log, "w") as f: r = subprocess.run(cmd, stdout=f, stderr=subprocess.STDOUT, env=e, cwd=REPO)
    return r.returncode
def blender(args, log, env=None): return sh([BL, "-b"] + args, log, env)
def fh(*paths):
    h = hashlib.sha256()
    for p in paths:
        if os.path.exists(p): h.update(open(p, "rb").read())
    return h.hexdigest()[:16]
def old_scale(kit):
    p = os.path.join(REPO, "scripts", f"{kit}_legacy_kitdata.gd")
    if not os.path.exists(p): p = os.path.join(REPO, "scripts", f"{kit}_kitdata.gd")
    t = open(p).read().split('JSON_TEXT := """', 1)[1].rsplit('"""', 1)[0]; return json.loads(t)["scale"]
def repair(W, P):
    """Focused local correction: a part that would FAIL on visible reconstructed surface gets strict rule-D passes (any visible direction)
    repeated until stable (max 5), then the metrics are recomputed. Parts that do not fail are untouched except by the same global pass."""
    s = json.load(open(P("status.json")))
    if not any(v["status"] == "FAIL" and v["vis_px"] >= 500 for v in s.values()): return True
    for _ in range(5):
        blender([P("pilot.blend"), "-P", os.path.join(T, "prune_caps.py"), "--", P("recipe.json"), W, "dilate=1", "min_visible_dirs=1", "save=" + P("pilot.blend")], P("repair.log"))
        if not any(r.get("visible") for r in json.load(open(P("prune_report.json"))).values()): break
    return all([blender([P("pilot.blend"), "-P", os.path.join(T, "audit_parts.py"), "--", P("recipe.json"), W], P("audit.log"), {"AUDIT_NORENDER": "1"}) == 0,
        blender([P("pilot.blend"), "-P", os.path.join(T, "diag_views.py"), "--", "attrib", P("recipe.json"), W], P("attrib.log")) == 0,
        sh([sys.executable, "-I", os.path.join(T, "rollout", "count_attrib.py"), W], P("count.log")) == 0,
        sh([sys.executable, os.path.join(T, "report_5b.py"), W, W], P("report.log"), {"NO_NOTES": "1"}) == 0])


def run(kit, force=False, only=None):
    W = os.path.join(REPO, "build", "magnafit_rollout", kit); os.makedirs(W, exist_ok=True)
    master = os.path.join(REPO, "source", "meshy", kit + ".glb"); fwd = FWD[kit]; st = os.path.join(W, "stamps.json")
    stamps = json.load(open(st)) if os.path.exists(st) and not force else {}; res = {"kit": kit, "forward": fwd, "stages": {}}
    code = fh(*[os.path.join(T, x) for x in ("auto_recipe.py", "mlib.py", "build_pilot.py", "prune_caps.py", "audit_parts.py", "diag_views.py", "report_5b.py", "export_production.py")], os.path.join(T, "rollout", "make_regions.py"))
    def stage(name, inputs, fn):
        if only and name != only: return True
        key = fh(*inputs) + code[:6] + "|" + fwd
        if stamps.get(name) == key: res["stages"][name] = "cached"; return True
        t0 = time.time(); ok = fn(); res["stages"][name] = ("ok %.0fs" % (time.time() - t0)) if ok else "FAILED"
        if ok: stamps[name] = key; json.dump(stamps, open(st, "w"))
        return ok
    P = lambda x: os.path.join(W, x)
    ok = (stage("survey", [master], lambda: blender(["-P", os.path.join(T, "rollout", "survey_master.py"), "--", master, P("survey.json")], P("survey.log")) == 0 and os.path.exists(P("survey.json")))
      and stage("regions", [P("survey.json")], lambda: sh([sys.executable, os.path.join(T, "rollout", "make_regions_arthropod.py" if kit in ARTHROPOD else "make_regions.py"), P("survey.json"), fwd, P("regions.json")], P("regions.log")) == 0)
      and stage("recipe", [master, P("regions.json")], lambda: blender(["-P", os.path.join(T, "auto_recipe.py"), "--", kit, P("regions.json"), P("recipe.json")], P("recipe.log")) == 0 and os.path.exists(P("recipe.json")))
      and stage("build", [P("recipe.json")], lambda: blender(["-P", os.path.join(T, "build_pilot.py"), "--", P("recipe.json"), W], P("build.log")) == 0 and os.path.exists(P("pilot.blend")))
      and stage("prune", [P("pilot.blend")], lambda: blender([P("pilot.blend"), "-P", os.path.join(T, "prune_caps.py"), "--", P("recipe.json"), W, "dilate=1", "min_visible_dirs=3", "save=" + P("pilot.blend")], P("prune.log")) == 0)
      and stage("metrics", [P("pilot.blend")], lambda: all([
            blender([P("pilot.blend"), "-P", os.path.join(T, "audit_parts.py"), "--", P("recipe.json"), W], P("audit.log"), {"AUDIT_NORENDER": "1"}) == 0,
            blender([P("pilot.blend"), "-P", os.path.join(T, "diag_views.py"), "--", "attrib", P("recipe.json"), W], P("attrib.log")) == 0,
            sh([sys.executable, "-I", os.path.join(T, "rollout", "count_attrib.py"), W], P("count.log")) == 0,
            sh([sys.executable, os.path.join(T, "report_5b.py"), W, W], P("report.log"), {"NO_NOTES": "1"}) == 0]))
      and stage("repair", [P("status.json")], lambda: repair(W, P))
      and stage("export", [P("pilot.blend")], lambda: blender([P("pilot.blend"), "-P", os.path.join(T, "export_production.py"), "--", kit, P("recipe.json"), os.path.join(T, "rules", "arthropod.json" if kit in ARTHROPOD else "quadruped.json"), P("prod"), "forward=" + fwd] + (["flip=1"] if kit == "lobster" else []) + ["scale=%s" % old_scale(kit)] + os.environ.get("MF_EXTRA", "").split(), P("export.log")) == 0 and os.path.exists(os.path.join(W, "prod", kit + "_blockout.glb"))))
    if os.path.exists(P("status.json")):
        s = json.load(open(P("status.json"))); c = {k: sum(1 for v in s.values() if v["status"] == k) for k in ("PASS", "REVIEW", "FAIL")}; res["components"] = len(s); res["counts"] = c
    res["ok"] = bool(ok); json.dump(res, open(P("result.json"), "w"), indent=1)
    print(kit, json.dumps(res["stages"]), res.get("counts"), "components", res.get("components")); return res
if __name__ == "__main__":
    a = sys.argv[1:]; force = "--force" in a; only = next((x.split("=")[1] for x in a if x.startswith("--stage=")), None)
    for k in [x for x in a if not x.startswith("--")]: run(k, force, only)
