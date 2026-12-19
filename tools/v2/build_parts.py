"""Build the three Phase 2A leg parts from the master.  blender -b -P tools/v2/build_parts.py -- <out_dir> [parts...]"""
import sys, os, json
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import bpy, v2lib as L
args = sys.argv[sys.argv.index("--")+1:]
out = args[0]; which = args[1:] or ["01", "02", "04"]
os.makedirs(out, exist_ok=True)
o = L.load_master(); isl = L.islands(o); px = L.texture_px()
built = {}
if "01" in which:
    import part01_plate as P1
    ob, uvf = P1.build(o, isl, px); built["01"] = ob
if "04" in which:
    import part04_band as P4
    ob, uvf = P4.build(o, isl, px, built); built["04"] = ob
if "02" in which:
    import part02_housing as P2
    ob, uvf = P2.build(o, isl, px, built); built["02"] = ob
if "03" in which:
    import part03_hiphub as P3
    ob, uvf = P3.build(o, isl, px, built); built["03"] = ob
if "05" in which:
    import part05_kneehub as P5
    ob, uvf = P5.build(o, isl, px, built); built["05"] = ob
if any(k in which for k in ("06", "07", "08", "09", "10", "11")):
    import part_leg2 as P6
    for k, fn in (("06", P6.build06), ("07", P6.build07), ("08", P6.build08), ("09", P6.build09), ("10", P6.build10), ("11", P6.build11)):
        if k in which: ob, uvf = fn(o, isl, px, built); built[k] = ob
if "CONN" in os.environ and "R" not in which:
    import part_conn as PC; PC.connect_all(built)
if "R" in which:
    import part_rear as PR; PR.build_all(o, isl, px, built)
if "CONN" in os.environ and "R" in which:
    import part_conn as PC2; PC2.connect_rear(built)
report = {}
for k, ob in built.items():
    if k.endswith('_outer'): continue
    for p_ in ob.data.polygons: p_.material_index = 0      # booleans with material-less cutters add empty slots (render white)
    while len(ob.data.materials) > 1: ob.data.materials.pop(index=len(ob.data.materials)-1)
    L.cleanup(ob); L.finish(ob); report[k] = L.qc(ob, ob.name)
    print("QC", json.dumps(report[k]))
json.dump(report, open(os.path.join(out, "qc.json"), "w"), indent=1)
keep = {ob.name for k, ob in built.items() if not k.endswith('_outer')} | {o.name}
for ob in list(bpy.data.objects):
    if ob.name not in keep: bpy.data.objects.remove(ob, do_unlink=True)   # helper solids / cut tools
o.hide_render = True; o.hide_viewport = True
bpy.ops.wm.save_as_mainfile(filepath=os.path.join(out, "parts.blend"))
