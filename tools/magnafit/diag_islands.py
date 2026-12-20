"""Per-cap-patch visibility for chosen parts. blender -b pilot.blend -P diag_islands.py -- <outdir> part1,part2,..."""
import sys, os, json, math
HERE = os.path.dirname(os.path.abspath(__file__)); sys.path.insert(0, HERE)
import mlib as M, bpy, bmesh, numpy as np
out, plist = sys.argv[sys.argv.index("--")+1:][:2]; parts = plist.split(",")
dd = os.path.join(out, "diag"); cj = json.load(open(os.path.join(dd, "cam.json"))); C = np.array(cj["C"]); S = cj["S"]
VIEWS = [(a, 20) for a in range(0, 360, 60)] + [(a, 60) for a in (30, 150, 270)] + [(a, -30) for a in (60, 240)] + [(0, -80)]
sc = bpy.context.scene; sc.render.engine = 'BLENDER_WORKBENCH'; sc.display.shading.color_type = 'MATERIAL'; sc.display.shading.light = 'STUDIO'; sc.display.shading.show_cavity = False
sc.world = bpy.data.worlds.new("w"); sc.world.color = (0.17, 0.18, 0.21); sc.render.resolution_x = sc.render.resolution_y = 300
GREY = (0.62, 0.62, 0.64, 1); MAG = (1.0, 0.0, 0.85, 1)
R = json.load(open(os.path.join(HERE, "recipes", "lion_full.json"))); comps = [bpy.data.objects[n] for n in R["components"]]
for o in bpy.data.objects:
    if o.type == 'MESH': o.hide_render = o not in comps
    if o.type == 'MESH':
        for m in o.data.materials: m.diffuse_color = GREY
magm = bpy.data.materials.new("isl"); magm.diffuse_color = MAG
ad = os.path.join(dd, "isl"); os.makedirs(ad, exist_ok=True); report = {}
for pn in parts:
    ob = bpy.data.objects[pn]; me = ob.data; me.materials.append(magm); slot = len(me.materials) - 1
    bm = bmesh.new(); bm.from_mesh(me); bm.faces.ensure_lookup_table()
    cap = {f.index for f in bm.faces if f.material_index == 1}; seen = set(); isl = []
    for fi in cap:
        if fi in seen: continue
        st = [fi]; grp = []; seen.add(fi)
        while st:
            x = st.pop(); grp.append(x)
            for e in bm.faces[x].edges:
                for f2 in e.link_faces:
                    if f2.index in cap and f2.index not in seen: seen.add(f2.index); st.append(f2.index)
        isl.append(grp)
    W = ob.matrix_world; info = []
    for gi, grp in enumerate(sorted(isl, key=lambda g: -len(g))):
        ctr = np.mean([(W @ bm.faces[i].calc_center_median())[:] for i in grp], axis=0); area = sum(bm.faces[i].calc_area() for i in grp)
        for i in grp: me.polygons[i].material_index = slot
        me.update(); counts = []
        for k, (az, el) in enumerate(VIEWS):
            M.cam_view(C, S, math.radians(az + 180), math.radians(el)); sc.render.filepath = os.path.join(ad, "%s_%d_%02d.png" % (pn, gi, k)); bpy.ops.render.render(write_still=True)
        for i in grp: me.polygons[i].material_index = 1
        info.append(dict(island=gi, faces=len(grp), area=float(area), center=[float(x) for x in ctr]))
    me.materials.pop(index=slot)
    for ob2 in comps: pass
    report[pn] = info; bm.free()
json.dump(report, open(os.path.join(dd, "islands.json"), "w"), indent=1); print("ISL DONE")
