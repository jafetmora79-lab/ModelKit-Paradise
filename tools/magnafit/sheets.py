"""Render the validation sheets from pilot.blend. blender -b <pilot.blend> -P sheets.py -- <recipe> <outdir>"""
import sys, os, json, math
HERE = os.path.dirname(os.path.abspath(__file__)); sys.path.insert(0, HERE)
import mlib as M, bpy, bmesh, numpy as np
from mathutils import Vector
recipe_path, out = sys.argv[sys.argv.index("--")+1:][:2]
R = json.load(open(recipe_path)); meta = json.load(open(os.path.join(out, "kit_meta.json")))
names = list(R["components"].keys())
comps = {n: bpy.data.objects[n] for n in names}
for _o in bpy.data.objects:
    if _o.type == 'MESH' and _o.name not in comps: _o.hide_render = True
REST = bpy.data.objects.get('context_rest')
GREY = (0.62, 0.62, 0.64, 1); MAG = (1.0, 0.0, 0.85, 1); CYAN = (0.0, 0.9, 1.0, 1)
sc = bpy.context.scene
sc.render.engine = 'BLENDER_WORKBENCH'; sc.display.shading.light = 'STUDIO'; sc.display.shading.show_cavity = False
sc.world = bpy.data.worlds.new("w"); sc.world.color = (0.17, 0.18, 0.21)
sc.render.image_settings.file_format = 'PNG'
VIEWS = {"front": (math.radians(180), 0.0), "back": (0.0, 0.0), "left": (math.radians(90), 0.0), "right": (math.radians(-90), 0.0),
         "top": (math.radians(90), math.radians(89)), "bottom": (math.radians(90), math.radians(-89)),
         "q_ext": (math.radians(140), math.radians(25)), "q_int": (math.radians(-40), math.radians(25)), "q_under": (math.radians(140), math.radians(-35))}
def shade(kind):
    sh = sc.display.shading; sh.color_type = 'TEXTURE' if kind == "tex" else 'MATERIAL'
def setcol(kind):
    """material 0 / 1 colours for the clay and diagnostic looks"""
    for n, ob in comps.items():
        if len(ob.data.materials) >= 2:
            ob.data.materials[0].diffuse_color = GREY
            ob.data.materials[1].diffuse_color = MAG if kind == "diag" else GREY
def render(path, center, size, view, res):
    sc.render.resolution_x = sc.render.resolution_y = res
    az, el = VIEWS[view]; cam = M.cam_view(center, size, az, el)
    sc.render.filepath = path; bpy.ops.render.render(write_still=True)
def only(vis):
    for n, ob in comps.items(): ob.hide_render = n not in vis
tiles = os.path.join(out, "tiles"); os.makedirs(tiles, exist_ok=True)
# keep the original texture colours for 'tex' mode, remember them
orig_col = {n: [m.diffuse_color[:] for m in comps[n].data.materials] for n in names}
# 1 and 2: per component sheets
for n in names:
    ob = comps[n]; ctr = ob.location; co = np.array([(ob.matrix_world @ v.co)[:] for v in ob.data.vertices]); size = float(np.linalg.norm(co.max(0)-co.min(0)))*0.95
    only([n])
    shade("tex")
    for v in ["front", "back", "left", "right", "top", "bottom"]: render(os.path.join(tiles, "%s_tex_%s.png" % (n, v)), ctr, size, v, 240)
    shade("mat"); setcol("clay")
    for v in ["q_ext", "q_int", "q_under"]: render(os.path.join(tiles, "%s_clay_%s.png" % (n, v)), ctr, size, v, 240)
    setcol("diag")
    render(os.path.join(tiles, "%s_diag_q_int.png" % n), ctr, size, "q_int", 240)
    render(os.path.join(tiles, "%s_diag_q_under.png" % n), ctr, size, "q_under", 240)
# assembled views
allco = np.vstack([np.array([(ob.matrix_world @ v.co)[:] for v in ob.data.vertices]) for ob in comps.values()])
C = (allco.max(0)+allco.min(0))/2; S = float(np.linalg.norm(allco.max(0)-allco.min(0)))*0.75
only(names)
AV = ["left", "q_ext", "q_under", "top"]
shade("tex")
for ob in comps.values():
    for i, m in enumerate(ob.data.materials): m.diffuse_color = orig_col[ob.name][i]
for v in AV: render(os.path.join(tiles, "asm_tex_%s.png" % v), C, S, v, 520)
shade("mat"); setcol("diag")
# markers (cyan) only for the diagnostic render
mk = []
for c in meta["connections"]:
    A = comps[c["part"]]; p = A.matrix_world @ Vector(c["local_source"])
    bpy.ops.mesh.primitive_uv_sphere_add(radius=0.004, location=p); s = bpy.context.object
    mat = bpy.data.materials.new("mk"); mat.diffuse_color = CYAN; s.data.materials.append(mat); mk.append(s)
for v in AV + ["q_int", "back", "front"]: render(os.path.join(tiles, "asm_diag_%s.png" % v), C, S, v, 520)
for s in mk: bpy.data.objects.remove(s)
# diagnostic with the rest of the lion present (is a reconstructed surface visible from outside the full model?)
REST.hide_render = False
for m in REST.data.materials: m.diffuse_color = (0.33, 0.38, 0.48, 1)
for v in ["left", "q_ext", "q_under", "top", "back"]: render(os.path.join(tiles, "ctx_diag_%s.png" % v), C, S*1.5, v, 520)
REST.hide_render = True
# exploded
base = {n: comps[n].location.copy() for n in names}
for n in names: comps[n].location = Vector(C) + (base[n]-Vector(C))*1.9
setcol("clay"); shade("tex")
for ob in comps.values():
    for i, m in enumerate(ob.data.materials): m.diffuse_color = orig_col[ob.name][i]
for n in names: comps[n].location = Vector(C) + (base[n]-Vector(C))*1.9
for v in ["left", "q_ext"]: render(os.path.join(tiles, "exploded_%s.png" % v), C, S*1.9, v, 700)
for n in names: comps[n].location = base[n]
json.dump(dict(C=[float(x) for x in C], S=S), open(os.path.join(out, 'cam.json'), 'w'))
print('SHEETS DONE')
