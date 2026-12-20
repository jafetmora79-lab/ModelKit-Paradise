import sys, json, os
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import mlib as M
name, out = sys.argv[sys.argv.index("--")+1:][:2]
o = M.load_master(name)
px, w, h = M.texture_px(o)
isl = M.welded_islands(o)
rows = []
for i, f in enumerate(isl):
    s = M.island_stats(o, f, px, w, h); s["id"] = i; rows.append(s)
json.dump(dict(faces=len(o.data.polygons), islands=rows), open(out, "w"))
print("islands", len(isl), "faces", len(o.data.polygons))
for r in rows[:60]:
    print(r["id"], r["faces"], "open", r["open_edges"], "nm", r["nonmanifold"], "vol", r["vol"], "c", r["centroid"], "rgb", r.get("rgb"))
