"""blender -b -P survey_master.py -- <master.glb> <out.json> : shell structure of a master (no edits)."""
import sys, os, json
sys.path.insert(0, os.path.join(os.path.dirname(os.path.abspath(__file__)), ".."))
import mlib as M, numpy as np
master, out = sys.argv[sys.argv.index("--")+1:][:2]
o = M.load_master(os.path.splitext(os.path.basename(master))[0]); isl = M.welded_islands(o); st = [M.island_stats(o, f) for f in isl]
allmin = np.min([s["bmin"] for s in st], 0); allmax = np.max([s["bmax"] for s in st], 0)
faces = sorted([s["faces"] for s in st], reverse=True)
json.dump(dict(master=os.path.basename(master), shells=len(st), faces=int(sum(faces)), top_shell_faces=faces[:8], tiny_shells=int(sum(1 for f in faces if f < 150)),
               bmin=[float(x) for x in allmin], bmax=[float(x) for x in allmax], size=[float(x) for x in (allmax-allmin)]), open(out, "w"))
print("SURVEY", os.path.basename(master), len(st), int(sum(faces)))
