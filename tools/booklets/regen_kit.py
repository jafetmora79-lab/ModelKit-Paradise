"""Regenerates one supplied booklet with the part numbers the GAME assigns (the supplied generator numbered the runner-split parts differently).

  python -I tools/booklets/regen_kit.py <kit> <supplied generator dir> <game export dir (tools/manuals/export_kit.gd output)> <staging dir> <repo root>

Writes <staging>/booklet/<kit>/ and <staging>/pdf/<kit>.pdf and copies pages.zip/links.json/manifest.json into <repo>/booklet/<kit>/.
Only the numbers and step text are taken from the game export; geometry, covers, layout and fonts are the supplied ones.
The supplied r.cpp rasteriser is replaced by an equivalent numba kernel (no C++ compiler needed).
"""
import json, re, sys, shutil, zipfile, subprocess, hashlib
from pathlib import Path

kit, gen, exp, stage, repo = sys.argv[1], Path(sys.argv[2]), Path(sys.argv[3]), Path(sys.argv[4]), Path(sys.argv[5])
stage.mkdir(parents=True, exist_ok=True)
for n in ("covers", "fonts"):
    if not (stage / n).exists():
        shutil.copytree(gen / n, stage / n)
(stage / "booklet").mkdir(exist_ok=True); (stage / "pdf").mkdir(exist_ok=True)
shutil.copy(repo / "scripts/kit_defs.gd", stage / "kit_defs.gd")
shutil.copy(repo / f"assets/kits/{kit}/{kit}_blockout.glb", stage / f"{kit}.glb")
src = (repo / f"scripts/{kit}_kitdata.gd").read_text(encoding="utf8")
head, doc, tail = src.split('"""', 2)
cfg = json.loads(doc)
game = json.load(open(exp / kit / "manifest.json"))
cfg["numbers"] = {n: p["number"] for n, p in game["parts"].items()}
gsteps = game["step_text"]
assert len(gsteps) == len(cfg["steps"])
for s, g in zip(cfg["steps"], gsteps):          # same order; the booklet calls the first module Chassis, the game Body
    assert sorted(s["parts"]) == sorted(g["parts"]), (s["module"], g["module"])
    s["text"] = g["text"]
for extra in game["runners"]:
    cfg["runners"].setdefault(extra, {"letter": "?", "parts": game["runners"][extra]})
(stage / f"{kit}_kitdata.gd").write_text(head + '"""' + json.dumps(cfg) + '"""' + tail, encoding="utf8")
mk = (gen / "make.py").read_text(encoding="utf8")
mk = mk.replace("lib=ct.CDLL('./r.so')", '''from numba import njit
@njit(cache=True)
def _draw(p,tri,n,W,H,z,img,idv,color):
 for i in range(n):
  a=p[tri[i*3]];b=p[tri[i*3+1]];c=p[tri[i*3+2]]
  X=b[0]-a[0];Y=b[1]-a[1];U=c[0]-a[0];V=c[1]-a[1];D=X*V-Y*U
  if abs(D)<.00001:continue
  y0=max(0,int(min(a[1],min(b[1],c[1]))));y1=min(H-1,int(max(a[1],max(b[1],c[1]))))
  x0=max(0,int(min(a[0],min(b[0],c[0]))));x1=min(W-1,int(max(a[0],max(b[0],c[0]))))
  for y in range(y0,y1+1):
   for x in range(x0,x1+1):
    s=((x-a[0])*V-(y-a[1])*U)/D;t=((y-a[1])*X-(x-a[0])*Y)/D;h=1-s-t
    if min(s,min(t,h))<-.00001:continue
    d=s*b[2]+t*c[2]+h*a[2]
    if d<z[y,x]:continue
    z[y,x]=d;l=s*b[3]+t*c[3]+h*a[3]
    for j in range(3):
     img[y,x,j]=min(255,max(0,int(l*((color>>(16-j*8))&255))))
    img[y,x,3]=idv''')
mk = mk.replace("lib.draw(ptr(p),ptr(tr),len(tr)//3,int(w),int(h),ptr(Z),ptr(im),i+1,0xff862b if k in hi else 0xe2edf4)",
                "_draw(p,tr.astype('i'),len(tr)//3,int(w),int(h),Z,im,i+1,0xff862b if k in hi else 0xe2edf4)")
(stage / "make.py").write_text(mk, encoding="utf8")
(stage / "booklet" / kit).mkdir(parents=True, exist_ok=True)
subprocess.run([sys.executable, "-W", "ignore", "make.py", kit], cwd=stage, check=True)
import fitz
from PIL import Image
pdf = fitz.open(stage / "pdf" / f"{kit}.pdf")
mf_old = json.load(open(repo / f"booklet/{kit}/manifest.json"))
out = stage / "booklet" / kit
assert (out / "manifest.json").exists(), "make.py did not write the manifest"
mf = json.load(open(out / "manifest.json"))
print(kit, "pages", len(pdf), "old", mf_old["pages"], "ids changed:", sum(1 for k in mf["ids"] if mf["ids"][k] != mf_old["ids"].get(k)))
# the manifest records the repository's own kitdata hash (line endings normalised), not the staged copy with the game's numbers
mf["hashes"][kit + "_kitdata.gd"] = hashlib.sha256((repo / f"scripts/{kit}_kitdata.gd").read_bytes().replace(b"\r\n", b"\n")).hexdigest()
json.dump(mf, open(out / "manifest.json", "w"))
dest = repo / "booklet" / kit
with zipfile.ZipFile(dest / "pages.zip", "w", zipfile.ZIP_STORED) as z:
    for p in sorted(out.glob("*.png")):
        z.write(p, p.name)
shutil.copy(out / "links.json", dest / "links.json")
shutil.copy(out / "manifest.json", dest / "manifest.json")
print("installed", dest)
