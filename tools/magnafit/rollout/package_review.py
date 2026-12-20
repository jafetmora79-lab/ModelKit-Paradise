"""Packages the production game of the current checkout as a Windows review build (bundled Godot runtime + launchers), plus a kit viewer.
python tools/magnafit/rollout/package_review.py <godot_editor_exe> [--zip]
Output: build/MagnaFit_Rollout_Review/ (gitignored). Saves of the review build live in its own review_saves folder, never in the real user folder."""
import sys, os, json, shutil, zipfile
REPO = os.path.abspath(os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "..", ".."))
exe = sys.argv[1]; out = os.path.join(REPO, "build", os.environ.get("REVIEW_OUT", "MagnaFit_Rollout_Review")); proj = os.path.join(out, "project")
if os.path.exists(out): shutil.rmtree(out)
SKIP = {".git", ".godot", "build", "source", "work", "docs", "tools", "tests", "scratch", "__pycache__"}
def ignore(d, names):
    rel = os.path.relpath(d, REPO)
    bad = [n for n in names if (rel == "." and n in SKIP) or n.endswith((".blend", ".blend1", ".b64.txt", ".zip")) or n in ("export_presets.cfg", ".gdignore")]
    return bad
shutil.copytree(REPO, proj, ignore=ignore)
os.makedirs(os.path.join(proj, "review")); shutil.copy(os.path.join(REPO, "tools", "magnafit", "rollout", "review_viewer.gd"), os.path.join(proj, "review", "review_viewer.gd"))
open(os.path.join(proj, "review", "review_viewer.tscn"), "w").write('[gd_scene load_steps=2 format=3]\n\n[ext_resource type="Script" path="res://review/review_viewer.gd" id="1"]\n\n[node name="Viewer" type="Node3D"]\nscript = ExtResource("1")\n')
man = json.load(open(os.path.join(REPO, "docs", "magnafit", "rollout_manifest.json")))["kits"]; info = {}
for k, v in man.items():
    L = []
    if v.get("legacy_fallback"):
        c = v.get("manufacturing_counts") or {}
        L.append("RE-MANUFACTURED (MagnaFit): parts %s -> %s, modules %s, connectors %s" % (v.get("parts_previous"), v.get("parts_now"), v.get("modules_now"), v.get("connectors_now")))
        L.append("Quality: %s pass, %s review, %s fail   |   articulation joints: %s" % (c.get("PASS"), c.get("REVIEW"), c.get("FAIL"), v.get("articulation_joints")))
        L.append("Previous version stays available as a fallback for unfinished builds")
    elif v.get("status") == "BLOCKED_FOR_NOW":
        L.append("UNCHANGED production kit (fused single-shell master: %s faces). MagnaFit feasibility study pending." % v.get("master_faces"))
        L.append("parts %s, modules %s, articulation joints %s" % (v.get("parts_now"), v.get("modules_now"), v.get("articulation_joints")))
    else:
        L.append("UNCHANGED production kit (wolf: hand-authored, 3 fused shells). Parts %s" % v.get("parts_now"))
    info[k] = {"lines": L}
json.dump(info, open(os.path.join(proj, "review_info.json"), "w"))
shutil.copy(exe, os.path.join(out, "MagnaFit_Engine.exe")); shutil.copy(exe.replace(".exe", "_console.exe"), os.path.join(out, "MagnaFit_Engine_console.exe"))
# a from-scratch font import segfaults on this machine: seed the import cache from the repo and let the engine refresh the differences
shutil.copytree(os.path.join(REPO, ".godot"), os.path.join(proj, ".godot"), ignore=shutil.ignore_patterns("editor"))
os.makedirs(os.path.join(out, "review_saves"), exist_ok=True)
print("next: APPDATA=<out>/review_saves godot_console --headless --path <out>/project -s res://tools/magnafit/rollout/make_review_save.gd (copy the script in), then --import")
common = '@echo off\nsetlocal\ncd /d "%~dp0"\nset APPDATA=%~dp0review_saves\nif not exist review_saves mkdir review_saves\nif not exist project\\.godot (\n  echo First start: importing assets, this takes a few minutes...\n  MagnaFit_Engine.exe --headless --path project --import\n)\n'
open(os.path.join(out, "Play_Game.bat"), "w", newline="\r\n").write(common + 'start "" MagnaFit_Engine.exe --path project --rendering-method gl_compatibility\n')
open(os.path.join(out, "Inspect_Kits.bat"), "w", newline="\r\n").write(common + 'start "" MagnaFit_Engine.exe --path project --rendering-method gl_compatibility res://review/review_viewer.tscn\n')
open(os.path.join(out, "README.txt"), "w").write("""MagnaFit rollout review build (branch exp/magnafit-rollout)
Play_Game.bat      the real game on a FRESH save (review_saves folder next to this file; your real saves are never touched)
Inspect_Kits.bat   kit viewer for all 20 kits: previous vs new version, mouse only (drag orbit, wheel zoom, buttons on top)
First start imports the assets (a few minutes, needs ~1 GB free). Delete the folder to remove everything.
Not tested in this build: audio output, real mouse play-through (scripted tests only).
""")
if "--zip" in sys.argv:
    z = out + ".zip"
    with zipfile.ZipFile(z, "w", zipfile.ZIP_DEFLATED, compresslevel=1) as zf:
        for d, _, fs in os.walk(out):
            for f in fs: p = os.path.join(d, f); zf.write(p, os.path.relpath(p, os.path.dirname(out)))
    print("zip", round(os.path.getsize(z) / 1e6), "MB")
print("packaged", out)
