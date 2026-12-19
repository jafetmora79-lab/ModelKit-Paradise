"""Manufacturing Standard V2 proof of concept: ONE lion leg (3 connections). Run:
  blender -b -P tools/kitpipe/leg_experiment.py -- <repo> <pre-peg lion_blockout.glb> <outdir>
Writes leg_before.glb, leg_after.glb, connections.json, renders/*.png and render_meta.json (projected points for the manual page)."""
import bpy, sys, os, json, re, math, time
import numpy as np
from mathutils import Vector
from bpy_extras.object_utils import world_to_camera_view
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import connector_lib as cl

repo, glb, out = sys.argv[-3:]; os.makedirs(out + "/renders", exist_ok=True); T0 = time.time()
bpy.ops.wm.read_factory_settings(use_empty=True); bpy.ops.import_scene.gltf(filepath=glb)
txt = open(repo + "/scripts/lion_kitdata.gd", encoding="utf-8").read(); data = json.loads(re.search(r'"""(.*)"""', txt, re.S).group(1))
M = {m["a"]: m for m in data["markers"]}; NUM = data["numbers"]
PARTS = ["Chassis_Block_01", "Front_Leg_R_Group_01", "Front_Leg_R_Block_02", "Front_Leg_R_Block_01"]
ob = {n: bpy.data.objects[n] for n in PARTS}
for o in bpy.data.objects:
    if o.name not in ob.values() and o.name not in PARTS: o.hide_render = True; o.hide_viewport = True
# real albedo on every material (GLB carries an 8x8 stub)
img = bpy.data.images.load(repo + "/assets/kits/lion/lion_albedo.png")
for mat in bpy.data.materials:
    if not mat.use_nodes: continue
    for n in mat.node_tree.nodes:
        if n.type == "TEX_IMAGE": n.image = img
bpy.ops.export_scene.gltf  # (kept for symmetry; export below)
before = {n: ob[n].data.copy() for n in PARTS}

# ---- the three connections (parent <- child); spec chosen per joint, never one type for all
PLAN = [
    dict(id="C1", child="Front_Leg_R_Group_01", parent="Chassis_Block_01", spec=cl.ConnSpec(kind="dpeg", diameter=0.26, depth=0.5, boss_d=2.2), note="keyed structural (D peg)", art=False, depends=[]),
    dict(id="C2", child="Front_Leg_R_Block_02", parent="Front_Leg_R_Group_01", spec=cl.ConnSpec(kind="axle", diameter=0.27, depth=0.55, boss_d=2.3), note="pivot axle + retaining cap", art=True, depends=[]),
    dict(id="C3", child="Front_Leg_R_Block_01", parent="Front_Leg_R_Group_01", spec=cl.ConnSpec(kind="dual", diameter=0.2, depth=0.4, boss_d=2.0), note="armor mount (dual peg on boss)", art=False, depends=[]),
]
recs = []; blockers = []
for P in PLAN:
    ch, pa = ob[P["child"]], ob[P["parent"]]; fb = M[P["child"]]
    patch = cl.contact_patch(ch, pa, tol=0.12, fallback=fb)
    print(P["id"], "patch", patch["source"], "n", patch["patch_n"], "size", round(patch["patch_size"], 2), "gap", round(patch["gap"], 3), "axis", np.round(patch["axis"], 2), "t=%.0fs" % (time.time() - T0))
    patch["gap"] = max(0.0, min(patch["gap"], 0.3))
    built = cl.build_connection(ch, pa, patch, P["spec"])
    hole = True
    for c in built["cutters"]:
        ok = cl._guarded_hole(pa, c); hole = hole and ok; bpy.data.objects.remove(c)
    if not hole: blockers.append(f'{P["id"]}: hole cut refused by guard, socket kept as hidden cup (no opening)')
    ob[P["child"]] = cl.attach(ch, built["male"]); ob[P["parent"]] = cl.attach(pa, built["female"])
    chk = cl.checks(ob[P["child"]], ob[P["parent"]], patch, P["spec"], built)
    rec = cl.metadata(P["id"], P["parent"], P["child"], P["spec"], patch, built, chk, NUM, P["depends"], P["art"], hole, retaining_cap=(P["spec"].kind == "axle"), explode=0.9)
    rec["note"] = P["note"]; recs.append(rec)
# dependencies: limb is built first (C2, C3 onto Group_01), then installed on the chassis (C1)
for r in recs:
    if r["id"] == "C1": r["depends_on"] = ["C2", "C3"]
axes = {}
for r in recs: axes.setdefault(r["child"], []).append(r["insertion_direction"])
axes_chk = {k: cl.compatible_axes(v) for k, v in axes.items() if len(v) > 1}
json.dump(dict(part_ids=NUM, connections=recs, blockers=blockers, axis_compat={k: dict(ok=bool(v[0]), worst_deg=round(v[1], 1)) for k, v in axes_chk.items()}), open(out + "/connections.json", "w"), indent=1)
print("blockers:", blockers, "axes", axes_chk, "t=%.0fs" % (time.time() - T0))

# ---- renders (workbench, textured, cheap)
sc = bpy.context.scene; sc.render.engine = "BLENDER_WORKBENCH"; sh = sc.display.shading; sh.light = "STUDIO"; sh.color_type = "TEXTURE"; sh.show_cavity = False; sh.show_object_outline = True; sh.object_outline_color = (0.1, 0.1, 0.1)
sc.render.film_transparent = False; sc.world = bpy.data.worlds.new("w"); sc.world.color = (0.93, 0.94, 0.96)
cam = bpy.data.objects.new("cam", bpy.data.cameras.new("cam")); sc.collection.objects.link(cam); cam.data.type = "ORTHO"; sc.camera = cam
def swap_meshes(state):
    pass
def shoot(name, view, center, scale, size=(900, 760), explode=None, show=None, xray=False):
    cam.location = Vector(center) + Vector(view).normalized() * 30; d = Vector(center) - cam.location
    cam.rotation_euler = d.to_track_quat("-Z", "Y").to_euler(); cam.data.ortho_scale = scale; cam.data.clip_end = 100
    sc.render.resolution_x, sc.render.resolution_y = size; sh.show_xray = xray
    for n, o in ob.items(): o.hide_render = (show is not None and n not in show); o.location = Vector(explode.get(n, (0, 0, 0))) if explode else Vector((0, 0, 0))
    bpy.context.view_layer.update(); sc.render.filepath = f"{out}/renders/{name}.png"; bpy.ops.render.render(write_still=True)
    pts = {}
    for r in recs:
        for k, pg in enumerate(r["pegs"]):
            for tag, nm, co in (("tip", r["child"], pg["tip"]), ("socket", r["parent"], pg["position"]), ("base", r["child"], pg["position"])):
                w = Vector(co) + Vector(explode.get(nm, (0, 0, 0)) if explode else (0, 0, 0)) ; p = world_to_camera_view(sc, cam, w); pts[f'{r["id"]}.{k}.{tag}'] = [round(p.x * size[0], 1), round((1 - p.y) * size[1], 1)]
    return pts
cen = np.mean([np.array(ob[n].matrix_world.translation) + 0 * 1 for n in PARTS], 0); allv = np.vstack([np.array([ (ob[n].matrix_world @ v.co)[:] for v in ob[n].data.vertices]) for n in PARTS[1:]]); center = allv.mean(0).tolist()
VIEW = (-1.0, -1.35, 0.55); LEG = PARTS[1:]
def offsets():
    e = {}
    r = {x["id"]: x for x in recs}
    for c in ("C2", "C3"): e[r[c]["child"]] = tuple(r[c]["exploded_offset"])
    g = tuple(r["C1"]["exploded_offset"]); e["Front_Leg_R_Group_01"] = g
    for c in ("C2", "C3"): e[r[c]["child"]] = tuple(np.array(e[r[c]["child"]]) + np.array(g))
    return e
EXP = offsets(); meta = {}
# AFTER (connectors in): assembled + exploded
meta["after_assembled"] = shoot("after_assembled", VIEW, center, 4.6, show=PARTS)
XC = (np.array(center) + np.mean([np.array(v) for v in EXP.values()], 0) * 1.0).tolist(); XV = (-1.0, -1.35, 0.55)
meta["after_exploded"] = shoot("after_exploded", XV, XC, 6.0, explode=EXP, show=PARTS)
# x-ray close-ups of each connection, side view perpendicular to its axis
for r in recs:
    ax = np.array(r["insertion_direction"]); up = np.array([0, 0, 1.0]); v = np.cross(ax, up); v = v / np.linalg.norm(v) if np.linalg.norm(v) > 1e-6 else np.array([1, 0, 0])
    meta["close_" + r["id"]] = shoot("close_" + r["id"], v.tolist(), r["position"], 1.9, size=(560, 560), xray=True, show=[r["child"], r["parent"]])
# sub-assembly thumbnail (limb built first)
meta["sub"] = shoot("sub_assembly", VIEW, center, 4.3, size=(420, 360), show=LEG)
# swap in BEFORE meshes and shoot the same two views
after = {n: ob[n].data for n in PARTS}
for n in PARTS: ob[n].data = before[n]
meta["before_assembled"] = shoot("before_assembled", VIEW, center, 4.6, show=PARTS)
fake = {}
for r in recs: fake[r["child"]] = r["exploded_offset"]
e0 = {k: (np.array(v) * 0 + np.array(v)).tolist() for k, v in EXP.items()}
meta["before_exploded"] = shoot("before_exploded", XV, XC, 6.0, explode=EXP, show=PARTS)
for n in PARTS: ob[n].data = after[n]
json.dump(dict(meta=meta, center=center), open(out + "/render_meta.json", "w"), indent=1)
# export after-state leg
for o in bpy.data.objects:
    o.select_set(o.name in PARTS)
bpy.ops.export_scene.gltf(filepath=out + "/leg_after.glb", use_selection=True, export_yup=True)
for n in PARTS: ob[n].data = before[n]; ob[n].location = (0, 0, 0)
bpy.ops.export_scene.gltf(filepath=out + "/leg_before.glb", use_selection=True, export_yup=True)
print("DONE t=%.0fs" % (time.time() - T0))
