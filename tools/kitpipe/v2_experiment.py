"""Manufacturing Standard V2.1 experiment: 5 connections on the lion, reusing connector_lib. Run:
  blender -b -P tools/kitpipe/v2_experiment.py -- <repo> <oldkit dir with lion_blockout.glb, lion_parts_flat.glb, lion_kitdata.gd (pre-peg)> <outdir>
Writes <out>/kit/lion_{blockout,parts_flat}.glb + lion_kitdata.gd (experimental kit for the game tests), connections.json, renders/*.png, manual_steps.json.
Joints: C1 leg->chassis keyed D peg | C2 axle through leg group + C2c retaining cap (own part D04) | C3 foot armor dual peg | H1 head keyed | B1 body armor dual peg."""
import bpy, sys, os, json, re, math, time
import numpy as np
from mathutils import Vector, Matrix
from bpy_extras.object_utils import world_to_camera_view
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import connector_lib as cl

repo, oldkit, out = sys.argv[-3:]; os.makedirs(out + "/renders", exist_ok=True); os.makedirs(out + "/kit", exist_ok=True); T0 = time.time()
bpy.ops.wm.read_factory_settings(use_empty=True)
bpy.ops.import_scene.gltf(filepath=oldkit + "/lion_blockout.glb")
part = {o.name: o for o in bpy.data.objects if o.type == "MESH"}
for n, o in part.items(): o.name = "B|" + n
bpy.ops.import_scene.gltf(filepath=oldkit + "/lion_parts_flat.glb")
flat = {o.name: o for o in bpy.data.objects if o.type == "MESH" and not o.name.startswith("B|")}
txt = open(oldkit + "/lion_kitdata.gd", encoding="utf-8").read(); kd = json.loads(re.search(r'"""(.*)"""', txt, re.S).group(1))
M = {m["a"]: m for m in kd["markers"]}; NUM = dict(kd["numbers"])
albedo = repo + "/assets/kits/lion/lion_albedo.png"; img = bpy.data.images.load(albedo)
for mat in bpy.data.materials:
    if mat.use_nodes:
        for nd in mat.node_tree.nodes:
            if nd.type == "TEX_IMAGE": nd.image = img
cl.set_plastic(albedo)
ob = dict(part)                                    # name -> object (assembled)
for o in flat.values(): o.hide_render = True
CAPN = None
bvh0 = {n: cl.bvh_of(o) for n, o in ob.items()}    # ORIGINAL meshes (before any change)
before = {n: o.data.copy() for n, o in ob.items()}

PLAN = [
    dict(id="C1", child="Front_Leg_R_Group_01", parent="Chassis_Block_01", spec=cl.ConnSpec(kind="dpeg", diameter=0.26, depth=0.5), art=False, dep=["C2", "C2c", "C3"], note="keyed structural: limb onto chassis (D peg)"),
    dict(id="C3", child="Front_Leg_R_Block_01", parent="Front_Leg_R_Group_01", spec=cl.ConnSpec(kind="dual", diameter=0.2, depth=0.4), art=False, dep=[], note="foot armor: dual peg on a boss"),
]
for cname in ("Front_Leg_R_Block_02", "Front_Leg_L_Block_02", "Hind_Leg_R_Block_02", "Hind_Leg_L_Block_02"):
    PLAN.append(dict(id="C2", child=cname, parent=M[cname]["b"], spec=cl.ConnSpec(kind="axle", diameter=0.27, depth=0.5, cap=True), art=True, dep=[], note="pivot axle through the parent, retained by a separate cap part"))
for cname in ("Head_Block_05", "Head_Block_04", "Head_Block_06", "Head_Block_03", "Head_Spike_01", "Head_Plate_03"):
    PLAN.append(dict(id="H1", child=cname, parent=M[cname]["b"], spec=cl.ConnSpec(kind="dpeg", diameter=0.16, depth=0.35), art=False, dep=[], note="head part: keyed D peg (orientation)"))
for cname in ("Chassis_Block_02", "Top_Mount_Mount_01", "Head_Plate_01", "Head_Plate_02", "Hind_Leg_R_Plate_01"):
    PLAN.append(dict(id="B1", child=cname, parent=M[cname]["b"], spec=cl.ConnSpec(kind="dual", diameter=0.2, depth=0.4), art=False, dep=[], note="body armor: dual peg on a boss"))
recs = []; blockers = []; selftests = {}; cap_info = None
DONE = set()
for P in PLAN:
    if P["id"] in DONE: continue
    ch, pa = ob[P["child"]], ob[P["parent"]]; spec = P["spec"]; snap_c, snap_p = ch.data.copy(), pa.data.copy()
    patch = cl.contact_patch(ch, pa, bvh0[P["parent"]], fallback=M[P["child"]], d=spec.diameter, trust_marker=bool(M[P["child"]]["geometry"] or M[P["child"]]["type"] == "axle"))
    if patch is None: blockers.append(f'{P["id"]}: no contact patch'); continue
    P["patch"] = patch; through = None; fe = None
    if spec.kind == "axle":
        g = min(max(patch["gap"], 0.0), 0.3); fe = cl.far_exit(bvh0[P["parent"]], np.asarray(patch["cc"]) + np.asarray(patch["axis"]) * (g + 0.1 * spec.diameter), patch["axis"], 3.0)
        if fe is not None and fe + g >= 0.8 * spec.diameter: through = fe + g + 0.1 * spec.diameter
        else: blockers.append("C2: no far wall found, axle stays blind (no cap)"); spec.cap = False
    print(P["id"], patch["source"], "n", patch["patch_n"], "ang_to_marker", patch["angle_to_marker"], "axis", np.round(patch["axis"], 2), "through", None if through is None else round(through, 2))
    built = cl.build_connection(ch, pa, patch, spec, bvh0[P["child"]], bvh0[P["parent"]], through=through, with_cap=bool(spec.cap and through is not None))
    if "error" in built: blockers.append(f'{P["id"]} {P["child"]}->{P["parent"]}: {built["error"]}'); continue
    spec = built["spec"]; DONE.add(P["id"])
    hole = True; cutinfo = 0
    for c in built["cutters"]:
        okc, nslv = cl.guarded_hole(pa, c, patch["cp"], 3 * spec.diameter); hole = hole and okc; cutinfo += nslv; bpy.data.objects.remove(c)
    if not hole: blockers.append(f'{P["id"]}: hole cut refused by the surface guard (hidden socket only)')
    ob[P["child"]] = cl.attach(ch, built["male"]); ob[P["parent"]] = cl.attach(pa, built["female"])
    val = cl.validate(ob[P["parent"]], patch, spec, built, bvh0[P["child"]], bvh0[P["parent"]], cap=bool(spec.cap and through is not None))
    if not val["pass"]:
        blockers.append(f'{P["id"]} {P["child"]}->{P["parent"]}: rejected by validation ({",".join(val["fails"])}); rolled back'); ob[P["child"]].data = snap_c; ob[P["parent"]].data = snap_p; DONE.discard(P["id"])
        for pr in built["probes"]: bpy.data.objects.remove(pr)
        continue
    val["slivers_removed"] = cutinfo; val["boss_scale"] = built["info"]["boss_scale"]; val["socket_boss_scale"] = built["info"]["sboss_scale"]
    rec = cl.metadata(P["id"], P["parent"], P["child"], spec, patch, built, val, NUM, P["dep"], P["art"], hole, retaining_cap=("C2c" if spec.cap and through is not None else None), note=P["note"])
    recs.append(rec); P["built"] = built
    print("  ", P["id"], "pass" if val["pass"] else "FAIL " + ",".join(val["fails"]), {k: v for k, v in val.items() if k not in ("fails", "pass")})
    if spec.kind == "axle" and through is not None and spec.cap:
        # ---- retaining cap as an independent part
        mod = kd["modules"][P["child"]]; rn_ = kd["runners"][mod]; CAPN = P["child"].rsplit("_", 2)[0] + "_Cap_01"; CAPID = f'{rn_["letter"]}{len(rn_["parts"]) + 1:02d}'; NUM[CAPN] = CAPID
        ax = np.asarray(patch["axis"]); d = spec.diameter; T = np.asarray(built["pegs"][0]["tip"]); cap = cl.build_cap(T, ax, d, CAPN)
        cap.data.materials.append(ob[P["child"]].data.materials[0]) if len(ob[P["child"]].data.materials) else None
        ob[CAPN] = cap; before[CAPN] = cap.data.copy()
        side, up = cl.frame_of(ax, (0, 0, 1)); pin = cl.prism(T, ax, side, up, cl.circle(), [(-0.5 * d, 0.3), (-0.4 * d, 0.4), (0.01 * d, 0.4)], d / 2, "pinprobe")
        stub = cl.bvh_of(ob[P["child"]])
        bad = cl.sweep_overlap(pin, stub, -ax, 1.2)           # cap moves along -ax onto the stub
        pv = np.array([v.co[:] for v in pin.data.vertices]); rel = pv - T; axl = rel @ ax; perp = np.linalg.norm(rel - np.outer(axl, ax), axis=1); sel = (axl < -0.12 * d) & (perp > 0.9 * perp.max())
        cmin = min(stub.find_nearest(Vector(p))[3] for p in pv[sel][::3]); bore_r = 0.22 * d; pin_r = float(perp.max())
        room = stub.ray_cast(Vector(T - ax * 0.5 * d), Vector(-ax), 1.0)
        hit_leg = len(cl.sweep_overlap(cap, cl.bvh_of(ob[P["parent"]]), -ax, 0.0, steps=1)) > 0           # cap head must not intersect the leg group
        capv = dict(pin_diameter=round(2 * pin_r, 4), bore_diameter=round(2 * bore_r, 4), clearance_min=round(cmin, 4), path_collisions=len(bad), seat_room_behind_tip=round(0.55 * d - 0.5 * d, 4), cap_head_hits_leg=hit_leg)
        capv["fails"] = [k for k, c in (("clearance", not (0.01 * d <= cmin <= 0.08 * d)), ("path_collision", bool(bad)), ("cap_head_in_leg", hit_leg)) if c]; capv["pass"] = not capv["fails"]
        crec = dict(id="C2c", parent=P["child"], child=CAPN, parent_id=NUM[P["child"]], child_id=CAPID, type="cap_pin", note="retaining cap: push-in pin into the axle end, head covers the far side of the leg group",
                    spec=dict(diameter=round(0.4 * d, 4), bore=round(2 * bore_r, 4), depth=round(0.5 * d, 4)), position=[round(float(x), 4) for x in T],
                    orientation=dict(insertion_axis=[round(float(x), 4) for x in -ax], key="round"), insertion_direction=[round(float(x), 4) for x in -ax], assembled_transform=[[1, 0, 0, 0], [0, 1, 0, 0], [0, 0, 1, 0], [0, 0, 0, 1]],
                    exploded_offset=[round(float(x), 4) for x in ax * (0.5 * d + 1.1)], depends_on=["C2"], articulated=False, retaining_cap=None, runner=rn_["letter"], placement_source="axle stub end",
                    pegs=[dict(offset=0.0, position=T.tolist(), tip=(T - ax * 0.5 * d).tolist(), seat=T.tolist(), exit=None)], validation=capv, hole_cut=True)
        recs.append(crec); cap_info = dict(T=T.tolist(), ax=ax.tolist(), d=d); bpy.data.objects.remove(pin)
        print("   C2c cap", "pass" if capv["pass"] else "FAIL " + ",".join(capv["fails"]), {k: v for k, v in capv.items() if k not in ("fails", "pass")})
    for pr in built["probes"]: bpy.data.objects.remove(pr)
T_GEN = time.time() - T0
# one-direction check per child part (all connectors a part carries must share an insertion direction)
axes = {}
for r in recs: axes.setdefault(r["child"], []).append(r["insertion_direction"])
axis_chk = {k: dict(ok=bool(cl.compatible_axes(v)[0]), worst_deg=round(cl.compatible_axes(v)[1], 1)) for k, v in axes.items()}
json.dump(dict(part_ids=NUM, connections=recs, blockers=blockers, axis_compat=axis_chk, generation_seconds=round(T_GEN, 1)), open(out + "/connections.json", "w"), indent=1)
print("BLOCKERS", blockers, "generation %.1fs" % T_GEN)

# ============================================================ renders (workbench, original albedo)
sc = bpy.context.scene; sc.render.engine = "BLENDER_WORKBENCH"; sh = sc.display.shading; sh.light = "STUDIO"; sh.color_type = "TEXTURE"; sh.show_cavity = False; sh.show_object_outline = True; sh.object_outline_color = (0.1, 0.1, 0.1)
sc.world = bpy.data.worlds.new("w"); sc.world.color = (0.93, 0.94, 0.96)
cam = bpy.data.objects.new("cam", bpy.data.cameras.new("cam")); sc.collection.objects.link(cam); cam.data.type = "ORTHO"; sc.camera = cam
R = {r["id"]: r for r in recs}; AFTER = {n: o.data for n, o in ob.items()}
def swap(state):
    for n in ob:
        if n in before: ob[n].data = AFTER[n] if state == "after" else before[n]
def shoot(name, view, center, scale, show, off=None, size=(560, 460), xray=False, labels=()):
    cam.location = Vector(center) + Vector(view).normalized() * 30; cam.rotation_euler = (Vector(center) - cam.location).to_track_quat("-Z", "Y").to_euler(); cam.data.ortho_scale = scale; cam.data.clip_end = 100
    sc.render.resolution_x, sc.render.resolution_y = size; sh.show_xray = xray; off = off or {}
    for n, o in ob.items(): o.hide_render = n not in show; o.location = Vector(off.get(n, (0, 0, 0)))
    bpy.context.view_layer.update(); sc.render.filepath = f"{out}/renders/{name}.png"; bpy.ops.render.render(write_still=True)
    pr = lambda w: (lambda p: [round(p.x * size[0], 1), round((1 - p.y) * size[1], 1)])(world_to_camera_view(sc, cam, Vector(w)))
    meta = dict(size=size, labels={n: pr(np.mean([np.array((ob[n].matrix_world @ v.co)[:]) for v in ob[n].data.vertices], 0)) for n in labels})
    return meta, pr
def views(rec):
    ax = np.asarray(rec["insertion_direction"]); side, up = cl.frame_of(ax, (0, 0, 1)); return ax, side, up
MAN = {}; TILES = {}
for r in recs:
    if r["id"] == "C2c": continue
    ax, side, up = views(r); c, ch_, pa_ = np.asarray(r["position"]), r["child"], r["parent"]; show = [ch_, pa_] + ([CAPN] if r["id"] == "C2" else [])
    far = float(r["spec"]["diameter"]) * 0 + r["spec"]["depth"] + 1.2; off = {ch_: tuple(-ax * far)}
    if r["id"] == "C2": off[CAPN] = tuple(np.asarray(R["C2c"]["exploded_offset"]) - 0)
    Va = -ax * 0.55 + side * 0.65 + up * 0.5; Vx = side * 0.93 + up * 0.37; S = 3.2 if r["id"] in ("C1", "C2", "C3") else 2.4
    t = {}
    for st in ("before", "after"): swap(st); shoot(f"{r['id']}_{st}", Va, c, S, [x for x in show if x != CAPN or st == "after"]); t[st] = f"{r['id']}_{st}"
    swap("after"); shoot(f"{r['id']}_exploded", Vx, c + (-ax * far * 0.45), S * 2.0, show, off=off); t["exploded"] = f"{r['id']}_exploded"
    pg = r["pegs"][0]; shoot(f"{r['id']}_peg", ax * 0.5 + side * 0.6 + up * 0.55, np.asarray(pg["position"]) + ax * 0.2, 1.5, [ch_], size=(420, 380)); t["peg"] = f"{r['id']}_peg"
    shoot(f"{r['id']}_socket", -ax * 0.45 + side * 0.65 + up * 0.55, np.asarray(pg["seat"]), 1.5, [pa_], size=(420, 380)); t["socket"] = f"{r['id']}_socket"
    if r["orientation"]["key"] == "D": shoot(f"{r['id']}_orient", ax, np.asarray(pg["tip"]), 0.9, [ch_], size=(320, 320)); t["orient"] = f"{r['id']}_orient"
    TILES[r["id"]] = t
# ---- manual steps: one operation per step, camera chosen from the connector axis (generic: whatever joints were built)
def step(sid, title, conn, moves, show, labels, scale=None):
    r = R[conn]; ax, side, up = views(r); pgs = r["pegs"]; swap("after"); off = {n: tuple(v) for n, v in moves.items()}
    mvv = np.asarray(off.get(r["child"], (0, 0, 0))); cen = np.asarray(pgs[0]["position"]) + mvv * 0.5; scale = scale if scale and scale > 5 else max(2.6, float(np.linalg.norm(mvv)) * 2.0 + 1.6)
    V = side * 0.93 + up * 0.37 if abs(float(ax @ np.array([0, 0, 1]))) < 0.8 else side * 0.5 + up * 0.5 + ax * 0.3
    meta, pr = shoot(f"step_{sid}", V, cen, scale or 4.0, show, off=off, size=(760, 560), labels=labels)
    dash = []
    for pg in pgs:
        mv = np.asarray(off.get(r["child"], (0, 0, 0))); tipx = np.asarray(pg["tip"]) + mv; seat = np.asarray(pg["seat"]); dash.append(dict(a=pr(tipx), b=pr(seat)))
    meta.update(title=title, conn=conn, dashes=dash, key=r["orientation"]["key"], child_id=r["child_id"], parent_id=r["parent_id"], child=r["child"], parent=r["parent"]); MAN[sid] = meta
def subtree(n): return [n] + [x for r_ in recs if r_["parent"] == n for x in subtree(r_["child"])]
def mvec(rid): r_ = R[rid]; return tuple(-np.asarray(r_["insertion_direction"]) * (r_["spec"]["depth"] + 1.6))
steps = []
if "C2" in R and "C2c" in R:
    c2, cc_ = R["C2"], R["C2c"]
    step(1, f'Slide the axle of {c2["child_id"]} through {c2["parent_id"]}', "C2", {c2["child"]: mvec("C2")}, [c2["parent"], c2["child"]], [c2["parent"], c2["child"]], scale=3.6)
    step(2, f'Press cap {cc_["child_id"]} onto the end of the axle', "C2c", {cc_["child"]: tuple(cc_["exploded_offset"])}, [c2["parent"], c2["child"], cc_["child"]], [cc_["child"], c2["child"]], scale=3.6)
for k_, cid_, how in ((1, "B1", "(two pegs)"), (2, "H1", "(line up the key)")):
    if cid_ in R: r_ = R[cid_]; step(k_, f'Press {r_["child_id"]} onto {r_["parent_id"]} {how}', cid_, {r_["child"]: mvec(cid_)}, [r_["parent"], r_["child"]], [r_["child"], r_["parent"]], scale=2.8)
if "C1" in R:
    r_ = R["C1"]; mset = subtree(r_["child"]); step(3, f'Fit the finished {r_["child_id"]} assembly onto {r_["parent_id"]}', "C1", {n: mvec("C1") for n in mset}, [r_["parent"]] + mset, [r_["child"], r_["parent"]], scale=7.0)
    shoot("sub_limb", Vector((-1, -1.35, 0.55)), np.mean([np.array(v.co[:]) for n in mset for v in ob[n].data.vertices], 0), 3.6, mset, size=(300, 260))
json.dump(dict(steps=MAN, tiles=TILES), open(out + "/manual_steps.json", "w"), indent=1)


# ============================================================ experimental kit for the game (same flow as kit_add_pegs)
swap("after")
for n in ob: ob[n].location = (0, 0, 0)
def flat_bbox(names):
    pts = np.array([(flat[n].matrix_world @ v.co)[:] for n in names for v in flat[n].data.vertices]); return pts.min(0), pts.max(0)
C2 = R.get("C2"); mod = kd["modules"][C2["child"]] if C2 else None; runner = kd["runners"][mod] if mod else None
for n in list(flat):
    if n in before and n != CAPN: flat[n].data = ob[n].data.copy(); flat[n].data.name = n
if CAPN:
    lo, hi = flat_bbox(runner["parts"]); print("flat runner bbox", np.round(lo, 2), np.round(hi, 2), "runner dict", {k: round(runner[k], 2) for k in "xywh"})
    cm = ob[CAPN].data.copy(); cm.name = CAPN; fo = bpy.data.objects.new(CAPN, cm); sc.collection.objects.link(fo)
    axv = Vector(cap_info["ax"]); rot = axv.rotation_difference(Vector((0, 0, 1))).to_matrix().to_4x4(); cen = Vector(cap_info["T"])
    spot = Vector(((hi[0] + 0.45), (lo[1] + hi[1]) / 2, (lo[2] + hi[2]) / 2)); fo.matrix_world = Matrix.Translation(spot) @ rot @ Matrix.Translation(-cen); flat[CAPN] = fo
def export(path, objs):
    for o in bpy.data.objects: o.select_set(False)
    for o in objs: o.select_set(True)
    bpy.ops.export_scene.gltf(filepath=path, use_selection=True, export_format="GLB", export_image_format="NONE", export_apply=False, export_yup=True, export_vertex_color="NONE")
for o in ob.values(): o.hide_render = False
export(out + "/kit/lion_parts_flat.glb", list(flat.values()))
for n, o in flat.items(): o.name = n + "_f"
for n, o in ob.items(): o.name = n
export(out + "/kit/lion_blockout.glb", list(ob.values()))
for r in recs:
    if r["id"] == "C2c": continue
    m = M[r["child"]]; pg = r["pegs"][0]; ax = r["insertion_direction"]; dd = r["spec"]["diameter"]
    m.update(type={"dpeg": "keyed", "axle": "axle", "dual": "peg"}[r["type"]], geometry=True, valid=False, d=[round(x, 4) for x in ax], r=round(dd / 2, 4), p=[round(x, 4) for x in pg["seat"]], tip=[round(x, 4) for x in pg["tip"]], base=[round(x, 4) for x in pg["position"]])
if CAPN:
    cr = R["C2c"]; dcap = cap_info["d"]; kd["markers"].append(dict(a=CAPN, b=C2["child"], type="peg", valid=False, geometry=True, d=[round(x, 4) for x in cr["insertion_direction"]], r=round(0.2 * dcap, 4),
        p=[round(x, 4) for x in cr["pegs"][0]["seat"]], tip=[round(x, 4) for x in cr["pegs"][0]["tip"]], base=[round(x, 4) for x in (np.asarray(cr["pegs"][0]["seat"]) + np.asarray(cap_info["ax"]) * 0.3 * dcap)]))
    kd["numbers"][CAPN] = NUM[CAPN]; kd["modules"][CAPN] = mod; runner["parts"].append(CAPN); runner["w"] = max(runner["w"], float(spot.x + 0.4 - runner["x"]))
def newtext(r):
    a, b = r["child_id"], r["parent_id"]
    if r["type"] == "axle": return f"Slide the axle of {a} through {b}, then press cap {NUM[CAPN]} onto the axle end." if CAPN else f"Insert the axle of {a} into {b}."
    if r["type"] == "dual": return f"Press {a} onto {b} (two pegs)."
    return f"Plug {a} into {b} (keyed pin - line up the key)."
for s in kd["steps"]:
    mset_ = set(s["parts"])
    for r in recs:
        if r["id"] == "C2c" or r["child"] not in mset_: continue
        pat = re.compile(rf"^(Seat|Plug) {r['child_id']} (into|flush on) {r['parent_id']} .*$")
        s["text"] = [newtext(r) if pat.match(x) else x for x in s["text"]]
        if r["id"] == "C1": s["text"] = [x.replace("connector.", "keyed peg (flat side up).") if x.startswith("Fit the finished") else x for x in s["text"]]
    if CAPN and s["module"] == mod:
        s["parts"].append(CAPN); s["text"][0] = "Clip " + ", ".join(NUM[x] for x in s["parts"]) + f" from runner {runner['letter']}."
text = json.dumps(kd, separators=(",", ":")); assert '"""' not in text
open(out + "/kit/lion_kitdata.gd", "w", encoding="utf-8").write(f'class_name LionKitData\nextends RefCounted\n## Generated by tools/kitpipe/kit_export_game.py - do not edit by hand.\n\nconst JSON_TEXT := """{text}"""\n')
print("DONE total %.1fs (generation %.1fs)" % (time.time() - T0, T_GEN))
