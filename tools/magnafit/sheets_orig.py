"""Original master restricted to the pilot shells, same cameras as sheets.py. blender -b -P sheets_orig.py -- <recipe> <outdir>"""
import sys, os, json, math
HERE = os.path.dirname(os.path.abspath(__file__)); sys.path.insert(0, HERE)
import mlib as M, bpy, bmesh
from mathutils import Vector
recipe_path, out = sys.argv[sys.argv.index("--")+1:][:2]
R = json.load(open(recipe_path)); cam = json.load(open(os.path.join(out, "cam.json"))); C, S = cam["C"], cam["S"]
sc = bpy.context.scene
VIEWS = {"left": (math.radians(90), 0.0), "q_ext": (math.radians(140), math.radians(25)), "q_under": (math.radians(140), math.radians(-35)), "top": (math.radians(90), math.radians(89))}
# original master, restricted to the pilot shells, with identical cameras
o = M.load_master(R["master"]); isl = M.welded_islands(o)
sc = bpy.context.scene
sc.render.engine = 'BLENDER_WORKBENCH'; sc.display.shading.light = 'STUDIO'; sc.display.shading.show_cavity = False
sc.world = bpy.data.worlds.new("w"); sc.world.color = (0.17, 0.18, 0.21); sc.display.shading.color_type = 'TEXTURE'
tiles = os.path.join(out, "tiles")
def render(path, center, size, view, res):
    sc.render.resolution_x = sc.render.resolution_y = res
    az, el = VIEWS[view]; M.cam_view(center, size, az, el)
    sc.render.filepath = path; bpy.ops.render.render(write_still=True)
AV = ["left", "q_ext", "q_under", "top"]
keep = set(fi for c in R["components"].values() for s in c["shells"] for fi in isl[s])
bm = bmesh.new(); bm.from_mesh(o.data); bm.faces.ensure_lookup_table()
bmesh.ops.delete(bm, geom=[f for f in bm.faces if f.index not in keep], context='FACES'); bm.to_mesh(o.data); bm.free()
for v in AV: render(os.path.join(tiles, "orig_tex_%s.png" % v), C, S, v, 520)
print("ORIG DONE")
