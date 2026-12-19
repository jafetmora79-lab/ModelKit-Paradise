"""Manufacturing V2 full-kit pass (lion pilot). Reuses connector_lib; no new deconstruction. Run:
  blender -b -P tools/kitpipe/v2_kit.py -- <repo> <source kit dir: lion_blockout.glb, lion_parts_flat.glb, lion_kitdata.gd> <outdir>
For every flush joint of the kit (marker geometry False, child not snap_only) a connector is attempted with an automatic fallback chain (max 4 builds per joint):
  L1 keyed D peg or dual peg | L2 smaller peg + internal reinforcement pad (standoff into a recess of the parent) | L3 shallow tab and slot | L4 shallow round pin on a short pad | L5 flush (kept)
Each attempt must pass connector_lib.validate() and not touch any third part; otherwise it is rolled back. Joints that already carry real pegs are kept.
Writes <out>/kit/lion_{blockout,parts_flat}.glb + lion_kitdata.gd, report.json, renders/*.png, manual_steps.json."""
import bpy, sys, os, json, re, math, time
import numpy as np
from mathutils import Vector
from bpy_extras.object_utils import world_to_camera_view
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import connector_lib as cl

repo, src, out = sys.argv[-3:]; KIT = "lion"; os.makedirs(out + "/renders", exist_ok=True); os.makedirs(out + "/kit", exist_ok=True); T0 = time.time()
bpy.ops.wm.read_factory_settings(use_empty=True)
bpy.ops.import_scene.gltf(filepath=src + f"/{KIT}_blockout.glb"); part = {o.name: o for o in bpy.data.objects if o.type == "MESH"}
for n, o in part.items(): o.name = "B|" + n
bpy.ops.import_scene.gltf(filepath=src + f"/{KIT}_parts_flat.glb"); flat = {o.name: o for o in bpy.data.objects if o.type == "MESH" and not o.name.startswith("B|")}
kd = json.loads(re.search(r'"""(.*)"""', open(src + f"/{KIT}_kitdata.gd", encoding="utf-8").read(), re.S).group(1)); NUM = kd["numbers"]
cfg = json.load(open(repo + f"/configs/{KIT}/kit.config.json", encoding="utf-8")); SNAP_ONLY = set(cfg.get("snap_only", []))
albedo = repo + f"/assets/kits/{KIT}/{KIT}_albedo.png"; img = bpy.data.images.load(albedo)
for mat in bpy.data.materials:
    for nd in (mat.node_tree.nodes if mat.node_tree else []):
        if nd.type == "TEX_IMAGE": nd.image = img
cl.set_plastic(albedo)
PROT = {}
for m_ in kd['markers']:
    if m_.get('geometry'):
        for k_ in ('tip', 'base', 'p'):
            if k_ in m_: PROT.setdefault(m_['a'], []).append(Vector(m_[k_])); PROT.setdefault(m_['b'], []).append(Vector(m_[k_]))
PROTP = {}; PROT_TOL = {}
for m_ in kd['markers']:
    if m_.get('geometry') and 'tip' in m_:
        q_ = Vector(m_['tip'])
        for k_ in (m_['a'], m_['b']):
            PROTP.setdefault(k_, []).append(q_); PROT_TOL[(k_, tuple(q_))] = min((v.co - q_).length for v in part[k_].data.vertices) if k_ in part else 0
SPIKES = {}
for n_, o_ in part.items():
    k_ = cl.despike(o_, protect=PROT.get(n_, ()))
    if k_[0] or k_[1]: SPIKES[n_] = k_
print('DESPIKE', sum(v[0] for v in SPIKES.values()), sum(v[1] for v in SPIKES.values()))
# cut_fins() tried here: no visible effect (the wedges are solid corners of the cut, not thin sheets) - left out
TRIM = {n_: cl.trim_and_cap(o_, protect=PROT.get(n_, ())) for n_, o_ in part.items()}
print('TRIM', {k: v for k, v in TRIM.items() if v['peeled'] or v['shards'] or v['caps']})
FLOAT = {n_: cl.drop_floaters(o_, protect=PROT.get(n_, ())) for n_, o_ in part.items() if not n_.startswith('Head_')}
print('FLOATERS', {k: v for k, v in FLOAT.items() if v})
SOLID = {n_: cl.hull_solid(part[n_]) for n_ in ('Head_Block_04', 'Head_Block_05') if n_ in part}
print('SOLID', SOLID)
import recon_lumps as rl
LUMPS = {n_: rl.lump_rebuild(part[n_]) for n_ in ('Hind_Leg_L_Block_01', 'Hind_Leg_R_Block_01') if n_ in part}      # lump-by-lump sealed solids, texture restored (owner approved for the pilot)
print('LUMPS', {k: (v['lumps'], v['boundary']) for k, v in LUMPS.items()})
print('TRIMSUM', sum(v['peeled'] for v in TRIM.values()), sum(v['shards'] for v in TRIM.values()), sum(v['caps'] for v in TRIM.values()), sum(v['open_after'] for v in TRIM.values()))
ob = dict(part); bvh0 = {n: cl.bvh_of(o) for n, o in ob.items()}; before = {n: o.data.copy() for n, o in ob.items()}
for o in flat.values(): o.hide_render = True
def mirror(n):
    for a, b in (("_L_", "_R_"), ("_R_", "_L_")):
        if a in n: return n.replace(a, b)
    return None
KIND_NAME = {"dpeg": "keyed D peg", "dual": "dual peg", "tab": "tab and slot", "pin": "shallow pin"}
MTYPE = {"dpeg": "keyed", "dual": "peg", "tab": "tabs", "pin": "peg"}
def spec_for(level, kind1, d0):
    if level == 1: return cl.ConnSpec(kind=kind1, diameter=d0, depth=round(1.9 * d0, 4))
    if level == 2: return cl.ConnSpec(kind=kind1, diameter=round(0.85 * d0, 4), depth=round(1.9 * 0.85 * d0, 4), pad=0.6)
    if level == 3: return cl.ConnSpec(kind="tab", diameter=round(0.8 * d0, 4), depth=round(1.5 * 0.8 * d0, 4))
    return cl.ConnSpec(kind="pin", diameter=round(0.6 * d0, 4), depth=round(1.6 * 0.6 * d0, 4), pad=0.3)
def cleanup(built):
    for k in ("male", "female", "cutters", "probes"):
        for o in built.get(k, []):
            try: bpy.data.objects.remove(o)
            except ReferenceError: pass
joints = [m for m in kd["markers"] if not m.get("geometry")]; kept = [m for m in kd["markers"] if m.get("geometry")]
RES = {}; recs = {}; log = []; CLIPPED = {}
ALLM = {m["a"]: m for m in kd["markers"]}; ROW = {}
def prep(m):
    c, p = m["a"], m["b"]; row = ROW.get(c) or dict(child=c, parent=p, ids=f"{NUM[c]}->{NUM[p]}", tried=[], result="flush"); ROW[c] = row
    d0 = min(0.28, max(0.14, 2 * m["r"]))
    patch0 = cl.contact_patch(ob[c], ob[p], bvh0[p], fallback=m, d=d0, trust_marker=(m["type"] == "axle"))
    if patch0 is not None and c not in CLIPPED:
        fr = cl.planar_clip(ob[c], patch0["cp"], patch0["axis"], max_frac=0.3); row["clip"] = round(fr, 3)
        if fr: CLIPPED[c] = fr; bvh0[c] = cl.bvh_of(ob[c]); patch0 = cl.contact_patch(ob[c], ob[p], bvh0[p], fallback=m, d=d0, trust_marker=(m["type"] == "axle"))
    return row, patch0, d0
def attempt(m, row, patch0, spec, level, kind1, d0):
    """one build attempt; on failure everything is restored; on success returns an undo token"""
    c, p = m["a"], m["b"]; key = (c, p); others = {n: b for n, b in bvh0.items() if n not in (c, p)}
    patch = dict(patch0); snap_c, snap_p = ob[c].data.copy(), ob[p].data.copy(); tag = f"L{level} {spec.kind}"
    built = cl.build_connection(ob[c], ob[p], patch, spec, bvh0[c], bvh0[p])
    if "error" in built: row["tried"].append(f"{tag}: {built['error']}"); cleanup(built); return None
    spec = built["spec"]; hit = cl.neighbors_hit(built["male"], others)
    if hit: row["tried"].append(f"{tag}: touches neighbour {hit[0]}"); cleanup(built); return None
    okh = True
    for cu in built["cutters"]:
        ok_, _ = cl.guarded_hole(ob[p], cu, patch["cp"], 3 * spec.diameter); okh = okh and ok_; bpy.data.objects.remove(cu)
    if not okh: ob[p].data = snap_p; row["tried"].append(f"{tag}: hole cut refused by surface guard"); cleanup(built); return None
    ob[c] = cl.attach(ob[c], built["male"]); ob[p] = cl.attach(ob[p], built["female"])
    val = cl.validate(ob[p], patch, spec, built, bvh0[c], bvh0[p])
    if not val["pass"]: ob[c].data = snap_c; ob[p].data = snap_p; row["tried"].append(f"{tag}: validation {','.join(val['fails'])}"); cleanup(built); return None
    dmg = [k_ for k_, qs in PROTP.items() if k_ in (c, p) for q in qs if min((v.co - q).length for v in ob[k_].data.vertices) > PROT_TOL[(k_, tuple(q))] + 0.05]
    if dmg: ob[c].data = snap_c; ob[p].data = snap_p; row["tried"].append(f"{tag}: would damage an existing connector on {dmg[0]}"); cleanup(built); return None
    for pr in built["probes"]: bpy.data.objects.remove(pr)
    pg = built["pegs"][0]; floor = (np.asarray(pg["seat"]) + np.asarray(patch["axis"]) * (spec.pad * spec.diameter + 0.14 * spec.diameter)) if spec.pad > 0 else np.asarray(pg["seat"])
    rec = cl.metadata(f"J{len(recs) + 1:02d}", p, c, spec, patch, built, val, NUM, [], False, True, note=f"L{level} {KIND_NAME[spec.kind]}" + (" + reinforcement pad" if spec.pad else ""))
    rec["floor"] = [round(float(x), 4) for x in floor]; rec["level"] = level; recs[key] = rec
    old = dict(row); row.update(result=f"L{level} {KIND_NAME[spec.kind]}" + (" + reinforcement pad" if spec.pad else ""), level=level, kind=spec.kind, kind1=kind1, d0=d0, pad=spec.pad, diameter=spec.diameter, validation={k: v for k, v in val.items() if k != "fails"})
    return (c, p, snap_c, snap_p, key, row, old)
def undo(u):
    c, p, sc, sp, key, row, old = u; ob[c].data = sc; ob[p].data = sp; recs.pop(key, None); row.clear(); row.update(old); row["tried"] = list(old["tried"]) + ["rolled back: mirror side could not match"]
def pin_spec(d, pad): return cl.ConnSpec(kind="pin", diameter=round(d, 4), depth=round(1.6 * d, 4), pad=pad)
done = set(); PAIRS = []
for m in joints:
    c = m["a"]
    if c in done: continue
    done.add(c); row, patch0, d0 = prep(m)
    if c in SNAP_ONLY: row.update(reason="snap_only part (by design)"); continue
    if patch0 is None: row.update(reason="no contact patch"); continue
    mc = mirror(c); mo = ALLM.get(mc) if mc else None
    if mo is not None and mc not in SNAP_ONLY and not mo.get("geometry") and mc in {j["a"] for j in joints}:
        # flush/flush pair: same connector on both sides, or neither
        done.add(mc); row2, patch2, d2 = prep(mo)
        if patch2 is None: row.update(reason="mirror has no contact patch: pair kept flush"); row2.update(reason="no contact patch"); PAIRS.append((c, mc, "flush (mirror no patch)")); continue
        dd = min(d0, d2); kind1 = "dpeg" if (m["type"] in ("keyed", "axle") or min(patch0["patch_size"], patch2["patch_size"]) < 2.2 * dd) else "dual"
        for level in range(1, 5):
            spec = spec_for(level, kind1, dd); u1 = attempt(m, row, patch0, spec, level, kind1, dd)
            if u1 is None: continue
            u2 = attempt(mo, row2, patch2, spec, level, kind1, dd)
            if u2 is None: undo(u1); continue
            break
        PAIRS.append((c, mc, row["result"] + " / " + row2["result"])); continue
    if mo is not None and mo.get("geometry"):
        # the mirror part already has a real peg: match it (same single round peg), or stay flush
        dm = 2 * mo["r"] if mo["r"] > 0.05 else d0
        for level, spec in ((1, pin_spec(dm, 0.0)), (2, pin_spec(dm, 0.3)), (3, spec_for(1, "dpeg", dm)), (4, spec_for(2, "dpeg", dm)), (5, pin_spec(0.8 * dm, 0.3))):
            if attempt(m, row, patch0, spec, level, spec.kind, dm): break
        PAIRS.append((c, mc, row["result"] + " / legacy peg")); continue
    kind1 = "dpeg" if (m["type"] in ("keyed", "axle") or patch0["patch_size"] < 2.2 * d0) else "dual"
    for level in range(1, 5):
        if attempt(m, row, patch0, spec_for(level, kind1, d0), level, kind1, d0): break
for c, row in ROW.items(): row["seconds"] = 0; log.append(row)
for r_ in log: print(f"{r_['ids']}  {r_['result']}", "" if r_["result"] != "flush" else r_["tried"][:2])
print("PAIRS", PAIRS)
T_GEN = time.time() - T0
# one-direction check per child part
axes = {}
for r in recs.values(): axes.setdefault(r["child"], []).append(r["insertion_direction"])
axis_chk = {k: bool(cl.compatible_axes(v)[0]) for k, v in axes.items()}
rep = dict(pairs=[list(x) for x in PAIRS], kit=KIT, generation_seconds=round(T_GEN, 1), total_joints=len(kd["markers"]), kept_existing_connectors=len(kept), new_v2_connectors=len(recs), remaining_flush=[r for r in log if r["result"] == "flush"],
           levels={f"L{k}": sum(1 for r in log if r.get("level") == k) for k in (1, 2, 3, 4)}, rows=log, axis_compat_ok=all(axis_chk.values()))
json.dump(rep, open(out + "/report.json", "w"), indent=1); json.dump(dict(connections=list(recs.values()), part_ids=NUM), open(out + "/connections.json", "w"), indent=1)
print("GENERATION %.1fs  new %d  kept %d  flush %d" % (T_GEN, len(recs), len(kept), len(rep["remaining_flush"])))

# ============================================================ kit data + GLBs (same flow as kit_add_pegs)
for n in ob: ob[n].location = (0, 0, 0)
for n in list(flat):
    if n in ob: flat[n].data = ob[n].data.copy(); flat[n].data.name = n
def export(path, objs):
    for o in bpy.data.objects: o.select_set(False)
    for o in objs: o.select_set(True)
    bpy.ops.export_scene.gltf(filepath=path, use_selection=True, export_format="GLB", export_image_format="NONE", export_apply=False, export_yup=True, export_vertex_color="NONE")
for o in ob.values(): o.hide_render = False
export(out + f"/kit/{KIT}_parts_flat.glb", list(flat.values()))
for n, o in flat.items(): o.name = n + "_f"
for n, o in ob.items(): o.name = n
export(out + f"/kit/{KIT}_blockout.glb", list(ob.values()))
def newtext(r):
    a, b = r["child_id"], r["parent_id"]; k = r["spec"]["kind"]
    return {"dual": f"Press {a} onto {b} (two pegs - both must go in together).", "dpeg": f"Plug {a} into {b} (keyed pin - line up the flat side).", "tab": f"Slot the tab of {a} into {b}.", "pin": f"Press the pin of {a} into {b}."}[k]
for (c, p), r in recs.items():
    mk = next(x for x in kd["markers"] if x["a"] == c and x["b"] == p); pg = r["pegs"][0]; sp = r["spec"]
    mk.update(type=("axle" if mk["type"] == "axle" else MTYPE[sp["kind"]]), geometry=True, valid=False, v2=sp["kind"], pad=sp["pad"], d=[round(x, 4) for x in r["insertion_direction"]], r=round(sp["diameter"] / 2, 4),
              p=r["floor"] if sp["pad"] > 0 else [round(x, 4) for x in pg["seat"]], tip=[round(x, 4) for x in pg["tip"]], base=[round(x, 4) for x in pg["position"]])
    if len(r["pegs"]) > 1: mk["pegs"] = [[round(x, 4) for x in q["tip"]] for q in r["pegs"]]
    for s in kd["steps"]:
        if c in s["parts"]:
            pat = re.compile(rf"^(Seat|Plug) {r['child_id']} (into|flush on) {r['parent_id']} .*$"); s["text"] = [newtext(r) if pat.match(x) else x for x in s["text"]]
text = json.dumps(kd, separators=(",", ":")); assert '"""' not in text
open(out + f"/kit/{KIT}_kitdata.gd", "w", encoding="utf-8").write(f'class_name LionKitData\nextends RefCounted\n## Generated by tools/kitpipe/kit_export_game.py - do not edit by hand.\n\nconst JSON_TEXT := """{text}"""\n')

# ============================================================ renders: assembled comparison, exploded view, manual steps (workbench, original albedo)
for mat in bpy.data.materials:
    if not mat.node_tree: continue
    nt = mat.node_tree; bsdf = next((n for n in nt.nodes if n.type == 'BSDF_PRINCIPLED'), None)
    if bsdf is None: continue
    tn = nt.nodes.new('ShaderNodeTexImage'); tn.image = img; nt.links.new(tn.outputs['Color'], bsdf.inputs['Base Color'])
sc = bpy.context.scene; sc.render.engine = "BLENDER_WORKBENCH"; sh = sc.display.shading; sh.light = "STUDIO"; sh.color_type = "TEXTURE"; sh.show_cavity = False; sh.show_object_outline = True; sh.object_outline_color = (0.1, 0.1, 0.1)
sc.world = bpy.data.worlds.new("w"); sc.world.color = (0.93, 0.94, 0.96); cam = bpy.data.objects.new("cam", bpy.data.cameras.new("cam")); sc.collection.objects.link(cam); cam.data.type = "ORTHO"; sc.camera = cam
AFTER = {n: o.data for n, o in ob.items()}
def swap(state):
    for n in ob: ob[n].data = AFTER[n] if state == "after" else before[n]
def shoot(name, view, center, scale, show, off=None, size=(900, 700), labels=()):
    cam.location = Vector(center) + Vector(view).normalized() * 40; cam.rotation_euler = (Vector(center) - cam.location).to_track_quat("-Z", "Y").to_euler(); cam.data.ortho_scale = scale; cam.data.clip_end = 200
    sc.render.resolution_x, sc.render.resolution_y = size; off = off or {}
    for n, o in ob.items(): o.hide_render = n not in show; o.location = Vector(off.get(n, (0, 0, 0)))
    bpy.context.view_layer.update(); sc.render.filepath = f"{out}/renders/{name}.png"; bpy.ops.render.render(write_still=True)
    pr = lambda w: (lambda q: [round(q.x * size[0], 1), round((1 - q.y) * size[1], 1)])(world_to_camera_view(sc, cam, Vector(w)))
    return dict(size=size, labels={n: pr(np.mean([np.array(v.co[:]) + np.array(off.get(n, (0, 0, 0))) for v in ob[n].data.vertices], 0)) for n in labels}), pr
ALL = list(ob); allv = np.vstack([np.array([v.co[:] for v in ob[n].data.vertices]) for n in ALL]); cen = allv.mean(0); VIEW = (-0.55, -1.0, 0.55)
swap("before"); shoot("lion_before", VIEW, cen, 9.5, ALL); swap("after"); shoot("lion_after", VIEW, cen, 9.5, ALL)
# exploded: every part moves along its joint axis, cumulative along the build tree
M2 = {m["a"]: m for m in kd["markers"]}; offs = {}
def off_of(n):
    if n in offs: return offs[n]
    m = M2.get(n)
    if m is None or m["b"] not in ob: offs[n] = np.zeros(3); return offs[n]
    d = np.asarray(m["d"], float); d /= np.linalg.norm(d); offs[n] = off_of(m["b"]) - d * 1.1; return offs[n]
for n in ALL: off_of(n)
ex_allv = np.vstack([np.array([v.co[:] for v in ob[n].data.vertices]) + offs[n] for n in ALL]); excen = ex_allv.mean(0)
shoot("lion_exploded", (-0.5, -1.0, 0.45), excen, float(np.ptp(ex_allv, axis=0).max()) * 1.08, ALL, off={n: tuple(offs[n]) for n in ALL}, size=(1500, 1000))
# manual steps: every joint in kit order, one operation each
def subtree(n): return [n] + [x for m in kd["markers"] if m["b"] == n for x in subtree(m["a"])]
MAN = {}; order = [x for s in kd["steps"] for x in s["parts"]]
for sid, c in enumerate([x for x in order if x in M2], 1):
    m = M2[c]; p = m["b"]; d = np.asarray(m["d"], float); d /= np.linalg.norm(d); depth = float(np.linalg.norm(np.asarray(m.get("tip", m["p"])) - np.asarray(m["p"]))) if m.get("geometry") else 0.3
    mv = -d * (depth + 1.5); mset = subtree(c); side, up = cl.frame_of(d, (0, 0, 1)); V = side * 0.93 + up * 0.37; pos = np.asarray(m["p"]); cen_ = pos + mv * 0.5; scale = max(2.8, float(np.linalg.norm(mv)) * 2.0 + 1.6)
    meta, pr = shoot(f"step_{sid:02d}", V, cen_, scale, [p] + mset, off={n: tuple(mv) for n in mset}, size=(760, 560), labels=[c, p])
    tips = [np.asarray(q) for q in m.get("pegs", [m.get("tip", m["p"])])]; dash = [dict(a=pr(t_ + mv), b=pr(t_ - d * depth)) for t_ in tips] if m.get("geometry") else []
    meta.update(title=("" if m.get("geometry") else "Seat "), child=c, parent=p, child_id=NUM[c], parent_id=NUM[p], dashes=dash, key=("D" if m.get("v2") == "dpeg" or m["type"] == "keyed" else ""), connector=m.get("v2", "legacy" if m.get("geometry") else "flush"))
    MAN[sid] = meta
json.dump(dict(steps=MAN, texts={s["module"]: s["text"] for s in kd["steps"]}, part_ids=NUM), open(out + "/manual_steps.json", "w"), indent=1)
print("DONE total %.1fs (generation %.1fs)" % (time.time() - T0, T_GEN))
