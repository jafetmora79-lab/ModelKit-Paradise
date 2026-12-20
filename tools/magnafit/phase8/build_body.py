"""blender -b -P build_body.py -- <out.blend>   (LIMB=torso|head)
Torso / head split into a hard-surface structure (procedural housings, reused from mech.py) plus shell components made from ALL original exterior faces
(colour/area-guided connected components per slab, each with the Phase 8C independent lining), so nothing of the original exterior is discarded."""
import sys, os
HERE = os.path.dirname(os.path.abspath(__file__)); sys.path.insert(0, os.path.join(HERE, "..")); sys.path.insert(0, HERE)
_src = open(os.path.join(HERE, "build_arm_b.py")).read()
exec(compile(_src[:_src.index("STUB = {}")], "build_arm_b_helpers", "exec"), globals())
SLN = {"torso": ["Chest", "Abdomen", "Pelvis"], "head": ["Head", "Neck"]}[LB.LIMB]; PFX = LB.C["P"]
SMAX = max(v.co.dot(AXV) for v in bm.verts) - OFF
cnames = {"black": "Frame", "grey": "Frame", "white": "White", "purple": "Purple", "other": "Accent", "gold": "Accent", "dark_purple": "Purple"}
used = {}
def comps_of(b, f_l, minfrac):
    grp = {f: (0 if _nm[CLS_BY_FID.get(f[f_l], 0)] in ("black", "grey") else 1 + int(CLS_BY_FID.get(f[f_l], 0))) if False else (0 if CLS_BY_FID.get(f[f_l], 0) not in PLATE_CLS else 1) for f in b.faces}
    lab = {}; comps = []
    for f in b.faces:
        if f in lab: continue
        st = [f]; lab[f] = len(comps); c = []
        while st:
            x = st.pop(); c.append(x)
            for e in x.edges:
                for y in e.link_faces:
                    if y not in lab and grp[y] == grp[x]: lab[y] = lab[f]; st.append(y)
        comps.append(c)
    area = [sum(f.calc_area() for f in c) for c in comps]; tot = sum(area)
    for _ in range(6):   # merge small components into the neighbour they share the most edges with
        small = [i for i, a in enumerate(area) if 0 < a < minfrac * tot]
        if not small or len(small) == sum(1 for a in area if a > 0): break
        for i in small:
            cnt = {}
            for f in comps[i]:
                for e in f.edges:
                    for y in e.link_faces:
                        if lab[y] != i: cnt[lab[y]] = cnt.get(lab[y], 0) + 1
            if not cnt: continue
            j = max(cnt, key=cnt.get)
            for f in comps[i]: lab[f] = j
            comps[j] += comps[i]; area[j] += area[i]; comps[i] = []; area[i] = 0
    return [c for c in comps if c], area, grp
def emit(bp, base):
    """split a plate into its connected components (fragments > 5 percent become their own plates, debris is trimmed) and build lined shells; returns names"""
    bp.faces.ensure_lookup_table(); seen_ = set(); comps_ = []
    for f0 in bp.faces:
        if f0.index in seen_: continue
        st_ = [f0]; seen_.add(f0.index); c_ = []
        while st_:
            x_ = st_.pop(); c_.append(x_.index)
            for e_ in x_.edges:
                for y_ in e_.link_faces:
                    if y_.index not in seen_: seen_.add(y_.index); st_.append(y_)
        comps_.append(c_)
    ar_ = [sum(bp.faces[i].calc_area() for i in c_) for c_ in comps_]; order_ = sorted(range(len(comps_)), key=lambda i: -ar_[i]); names_ = []
    for ci_, ix_ in enumerate(order_):
        if ar_[ix_] < 0.12 * ar_[order_[0]] or len(comps_[ix_]) < 60: continue
        bq = bp.copy(); bq.faces.ensure_lookup_table(); keep_ = set(comps_[ix_])
        bmesh.ops.delete(bq, geom=[f for f in bq.faces if f.index not in keep_], context='FACES')
        nm_ = base if ci_ == 0 else base + "x" + "BCDEFG"[ci_ - 1]; o = shell_plate(bq, nm_); pieces[o.name] = o; names_.append(nm_); bq.free()
    return names_
for k, nm in enumerate(SLN):
    if nm == "Neck": continue
    s0, s1 = EDGES[k], EDGES[k + 1]; b = cut(s0, s1); islands(b, 0.003); b.normal_update(); f_l = b.faces.layers.int["fid"]
    skin = [v.co.copy() for v in b.verts]
    lo = s0 if s0 is not None else 0.0; hi = s1 if s1 is not None else SMAX
    comps, area, grp = comps_of(b, f_l, 0.055 if LB.LIMB == "torso" else 0.10)
    comps.sort(key=lambda c: -sum(f.calc_area() for f in c)); print("SLAB", nm, "faces", len(b.faces), "components", len(comps))
    plates = []
    for ci, c in enumerate(comps):
        bp = b.copy(); fl2 = bp.faces.layers.int["fid"]; ids = {f[f_l] for f in c}
        bmesh.ops.delete(bp, geom=[f for f in bp.faces if f[fl2] not in ids], context='FACES')
        if len(bp.faces) < 30: bp.free(); continue
        cl = [CLS_BY_FID.get(f[fl2], 0) for f in bp.faces]; dom = max(set(cl), key=lambda x: sum(1 for y in cl if y == x))
        tag = cnames.get(_nm[dom], "Accent") if dom in PLATE_CLS else "Frame"
        key = f"{tag}" if nm == PFX else f"{nm}_{tag}"; used[key] = used.get(key, 0) + 1; base = f"{PFX}_{key}_{'ABCDEFGHIJKLMNOP'[used[key] - 1]}"
        ys = [v.co.y for v in bp.verts]; big = LB.LIMB == "torso" and (max(ys) - min(ys)) > 0.2 and sum(f.calc_area() for f in bp.faces) > 0.18 * sum(area)
        if big:   # clamshell: split along a coronal plane through the area-weighted centre so front/back halves are separate removable panels
            cy = sum(f.calc_center_median().y * f.calc_area() for f in bp.faces) / sum(f.calc_area() for f in bp.faces)
            bmesh.ops.bisect_plane(bp, geom=list(bp.verts) + list(bp.edges) + list(bp.faces), plane_co=Vector((0, cy, 0)), plane_no=Vector((0, 1, 0)))
            for suf, sgn in (("Front", -1), ("Back", 1)):
                bh = bp.copy(); bmesh.ops.delete(bh, geom=[f for f in bh.faces if (f.calc_center_median().y - cy) * sgn < 0], context='FACES')
                if len(bh.faces) >= 30: plates += emit(bh, base + "_" + suf)
                bh.free()
        else: plates += emit(bp, base)
        bp.free()
    sl, CS, RAD, ang = MC.measure(FR, skin, lo, hi, n=6)
    core = bmesh.new()
    sec = MC.housing(core, FR, sl, CS, RAD, ang, lo, hi, k=0.74, collars=((lo + 0.008, 0.012), (hi - 0.008, 0.012)), ribs=((lo + hi) / 2,), step=1)
    for pl in plates:
        pts = plate_inner[pl]
        if len(pts) < 30: continue
        for p in farthest([p for p, n in pts], 3, lambda p: (p.dot(AXV) - OFF) < lo + 0.012 or (p.dot(AXV) - OFF) > hi - 0.012):
            nn = min(pts, key=lambda q: (q[0] - p).length)[1]
            MC.mount_pad(core, FR, sec, min(max(p.dot(AXV) - OFF, lo), hi), p - nn * 0.0006, (0.024, 0.010))
    if LB.LIMB == "head":   # neck peg: gunmetal spigot that enters the chest core
        cN = CS[-1]; MC.cylinder(core, FR.W(cN[0], cN[1], hi + 0.03), AXV, 0.03, 0.12, 3, 32, 0.002)
    bmesh.ops.recalc_face_normals(core, faces=list(core.faces))
    o = new_obj(core, f"{PFX}_Core" if nm == PFX else f"{PFX}_{nm}_Core"); pieces[o.name] = o; core.free()
    for p_ in o.data.polygons: p_.use_smooth = False
    bpy.ops.object.select_all(action='DESELECT'); o.select_set(True); bpy.context.view_layer.objects.active = o
    try: bpy.ops.object.shade_auto_smooth(angle=math.radians(35))
    except Exception as e_: print("AUTOSMOOTH FAIL", e_)
    b.free()
bpy.context.view_layer.update()
for o in list(bpy.data.objects):
    if o.name.startswith("nf05") or o not in pieces.values() and o.type == 'MESH': bpy.data.objects.remove(o)
bpy.ops.wm.save_as_mainfile(filepath=os.path.abspath(out))
print("PIECES", json.dumps({k: len(v.data.polygons) for k, v in pieces.items()}))
