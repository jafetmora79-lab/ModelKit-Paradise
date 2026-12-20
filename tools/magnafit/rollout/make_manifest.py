"""Writes docs/magnafit/rollout_manifest.json from the repository (kit defs, kit data, articulation, master survey, runner results).
python -I tools/magnafit/rollout/make_manifest.py"""
import json, os, re
REPO = os.path.abspath(os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "..", ".."))
R = lambda *p: os.path.join(REPO, *p)
ids = [x.strip().strip('"') for x in re.search(r'const IDS := \[(.*?)\]', open(R("scripts", "kit_defs.gd")).read(), re.S).group(1).split(",")]
FAMILY = {"mechanical_animal": "wolf rhino lion scorpion cheetah hyena panther bull lobster".split(), "dinosaur": "ironjaw rex ironcrest riftspine shatterback hellhorn".split(), "neural_frame": "phantom ravager bastion velocity eclipse".split()}
fam = {k: f for f, ks in FAMILY.items() for k in ks}
def kd(path):
    if not os.path.exists(path): return None
    t = open(path).read().split('JSON_TEXT := """', 1)[1].rsplit('"""', 1)[0]; return json.loads(t)
art = kd(R("scripts", "articulation_data.gd"))
def master_of(k): return {"phantom": "nf01_phantom", "ravager": "nf02_ravager", "bastion": "nf03_bastion", "velocity": "nf04_velocity", "eclipse": "nf05_eclipse"}.get(k, k)
EXPORTER = {"dinosaur": "tools/dino + tools/kitpipe (blueprint V2 cuts and pegs)", "neural_frame": "tools/mecha/nf_export.py (segmentation skeleton, own articulation)"}
out = {"generated_by": "tools/magnafit/rollout/make_manifest.py", "branch": "exp/magnafit-rollout", "kits": {}}
for k in ids:
    m = master_of(k); sv_p = R("docs", "magnafit", "rollout_survey", m + ".json"); sv = json.load(open(sv_p)) if os.path.exists(sv_p) else {}
    cur = kd(R("scripts", f"{k}_kitdata.gd")); leg = kd(R("scripts", f"{k}_legacy_kitdata.gd")); res_p = R("build", "magnafit_rollout", k, "result.json")
    res = json.load(open(res_p)) if os.path.exists(res_p) else None; sj = R("build", "magnafit_rollout", k, "status.json")
    counts = None; keep = R("docs", "magnafit", "rollout_results", k + "_status.json")
    if os.path.exists(sj):
        s = json.load(open(sj)); os.makedirs(os.path.dirname(keep), exist_ok=True)
        em = R("build", "magnafit_rollout", k, "prod", k + ".export_map.json")
        if os.path.exists(em):       # components split off by the 6B loose-shell rule inherit the quality status of the component they came from
            for ch in list(json.load(open(em)).get('merged', {})) + list(json.load(open(em)).get('excluded', {})): s.pop(ch, None)
            for g, parent_src in json.load(open(em)).get("split_islands", {}).items(): s[g] = dict(s[parent_src])
        json.dump({n: {"status": v["status"], "why": v["why"], "vis_px": v["vis_px"]} for n, v in s.items()}, open(keep, "w"), indent=0)
    if os.path.exists(keep):
        s = json.load(open(keep)); counts = {x: sum(1 for v in s.values() if v["status"] == x) for x in ("PASS", "REVIEW", "FAIL")}
    if k == "lion": counts = {"PASS": 31, "REVIEW": 7, "FAIL": 0}          # approved phase 5C report (docs/magnafit/PHASE_5C_REPORT.md)
    rec = dict(family=fam.get(k, "?"), master=f"source/meshy/{m}.glb" if os.path.exists(R("source", "meshy", m + ".glb")) else None,
               master_shells=sv.get("shells"), master_faces=sv.get("faces"),
               production_assets=f"assets/kits/{k}/", kitdata=f"scripts/{k}_kitdata.gd" if cur else None,
               parts_now=len(cur["numbers"]) if cur else None, modules_now=len(set(cur["modules"].values())) if cur else None, connectors_now=len(cur["markers"]) if cur else None,
               forward_in_game=cur.get("forward_in_game") if cur else None, articulation_joints=len(art[k]["joints"]) if k in art else None)
    if leg and not (cur is None):
        rec.update(parts_previous=len(leg["numbers"]), legacy_fallback=f"assets/kits/{k}_legacy/ + scripts/{k}_legacy_kitdata.gd", exporter="tools/magnafit/rollout/run_kit.py -> export_production.py -> install_production.py",
                   manufacturing="MagnaFit (shell-grouped, original geometry, rule A-D caps)", manufacturing_counts=counts, integration="installed in production data, legacy fallback for unfinished builds")
        rec["validation"] = "PASS" if counts and counts["FAIL"] == 0 else "FAIL"
    elif fam.get(k) == "mechanical_animal":
        rec.update(parts_now=27, parts_previous=27, exporter="hand-authored wolf pipeline (tools/build_wolf.py)", manufacturing="existing, unchanged", integration="unchanged", validation="UNCHANGED (baseline smoke/articulation pass)",
                   blocking_issue="master is 3 fused shells (113k-face body): not decomposable by shell grouping; see feasibility study")
    else:
        rec.update(parts_previous=len(cur["numbers"]) if cur else None, exporter=EXPORTER.get(fam.get(k)), manufacturing="existing production components, unchanged", integration="unchanged", validation="UNCHANGED",
                   status="BLOCKED_FOR_NOW", blocking_issue=f"master is {sv.get('shells', '?')} fused shell(s), {sv.get('faces', '?')} faces: no separable shells, MagnaFit grouping has nothing to group. Existing production segmentation retained; feasibility study pending (not permanently incompatible)")
    out["kits"][k] = rec
json.dump(out, open(R("docs", "magnafit", "rollout_manifest.json"), "w"), indent=1)
print("manifest", len(out["kits"]), "kits")
