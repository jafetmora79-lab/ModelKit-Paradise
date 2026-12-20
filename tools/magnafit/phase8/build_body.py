"""blender -b -P build_body.py -- <out.blend>   (LIMB=torso|head)
Torso / head split into a hard-surface structure (procedural housings, reused from mech.py) plus shell components made from ALL original exterior faces
(colour/area-guided connected components per slab, each with the Phase 8C independent lining), so nothing of the original exterior is discarded."""
import sys, os
HERE = os.path.dirname(os.path.abspath(__file__)); sys.path.insert(0, os.path.join(HERE, "..")); sys.path.insert(0, HERE)
_src = open(os.path.join(HERE, "build_arm_b.py")).read()
exec(compile(_src[:_src.index("STUB = {}")], "build_arm_b_helpers", "exec"), globals())
SLN = {"torso": ["Chest", "Abdomen", "Pelvis"], "head": ["Head"]}[LB.LIMB]; PFX = LB.C["P"]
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
for k, nm in enumerate(SLN):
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
        tag = cnames.get(_nm[dom], "Accent") if CLS_BY_FID and dom in PLATE_CLS else "Frame"
        key = f"{tag}" if nm == PFX else f"{nm}_{tag}"; used[key] = used.get(key, 0) + 1; name = f"{PFX}_{key}_{'ABCDEFGHIJKLMNOP'[used[key] - 1]}"
        o = shell_plate(bp, name); pieces[o.name] = o; plates.append(name); bp.free()
    sl, CS, RAD, ang = MC.measure(FR, skin, lo, hi, n=6)
    core = bmesh.new()
    sec = MC.housing(core, FR, sl, CS, RAD, ang, lo, hi, k=0.74, collars=((lo + 0.008, 0.012), (hi - 0.008, 0.012)), ribs=((lo + hi) / 2,), step=1)
    for pl in plates:
        pts = plate_inner[pl]
        if len(pts) < 30: continue
        for p in farthest([p for p, n in pts], 3, lambda p: (p.dot(AXV) - OFF) < lo + 0.012 or (p.dot(AXV) - OFF) > hi - 0.012):
            nn = min(pts, key=lambda q: (q[0] - p).length)[1]
            MC.mount_pad(core, FR, sec, min(max(p.dot(AXV) - OFF, lo), hi), p - nn * 0.0006, (0.024, 0.010))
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
