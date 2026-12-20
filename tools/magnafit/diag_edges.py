"""Are the leftover open / non-manifold source edges visible from outside? blender -b pilot.blend -P diag_edges.py -- <outdir> part,part,..
Faces touching such an edge get magenta; 12 views; counts pixels."""
import sys, os, json, math
HERE = os.path.dirname(os.path.abspath(__file__)); sys.path.insert(0, HERE)
import mlib as M, bpy, bmesh, numpy as np
out, plist = sys.argv[sys.argv.index("--")+1:][:2]; parts = plist.split(",")
dd = os.path.join(out, "diag"); cj = json.load(open(os.path.join(dd, "cam.json"))); C = np.array(cj["C"]); S = cj["S"]
VIEWS = [(a, 20) for a in range(0, 360, 60)] + [(a, 60) for a in (30, 150, 270)] + [(a, -30) for a in (60, 240)] + [(0, -80)]
sc = bpy.context.scene; sc.render.engine = 'BLENDER_WORKBENCH'; sc.display.shading.color_type = 'MATERIAL'; sc.display.shading.light = 'STUDIO'; sc.display.shading.show_cavity = False
sc.world = bpy.data.worlds.new("w"); sc.world.color = (0.17, 0.18, 0.21); sc.render.resolution_x = sc.render.resolution_y = 400
R = json.load(open(os.path.join(HERE, "recipes", "lion_full.json"))); comps = [bpy.data.objects[n] for n in R["components"]]
for o in bpy.data.objects:
    if o.type == 'MESH':
        o.hide_render = o not in comps
        for m in o.data.materials: m.diffuse_color = (0.62, 0.62, 0.64, 1)
magm = bpy.data.materials.new("e"); magm.diffuse_color = (1, 0, .85, 1)
rep = {}
for pn in parts:
    ob = bpy.data.objects[pn]; me = ob.data; me.materials.append(magm); slot = len(me.materials) - 1
    key = lambda v: tuple(int(round(c * 1e5)) for c in v.co)
    bm = bmesh.new(); bm.from_mesh(me); bm.faces.ensure_lookup_table(); ed = {}
    for f in bm.faces:
        if f.material_index != 0: continue
        for e in f.edges:
            k = tuple(sorted((key(e.verts[0]), key(e.verts[1])))); ed.setdefault(k, []).append(f.index)
    # edges also shared with cap faces count as closed
    for f in bm.faces:
        if f.material_index == 1:
            for e in f.edges:
                k = tuple(sorted((key(e.verts[0]), key(e.verts[1]))))
                if k in ed: ed[k].append(-1)
    bad = {fi for k, fs in ed.items() if len(fs) != 2 for fi in fs if fi >= 0}
    for fi in bad: me.polygons[fi].material_index = slot
    me.update(); c = []
    for k, (az, el) in enumerate(VIEWS):
        M.cam_view(C, S, math.radians(az + 180), math.radians(el)); fp = os.path.join(dd, "edge_%s_%02d.png" % (pn, k)); sc.render.filepath = fp; bpy.ops.render.render(write_still=True)
    rep[pn] = dict(bad_faces=len(bad))
    for fi in bad: me.polygons[fi].material_index = 0
    me.materials.pop(index=slot); bm.free()
    print(pn, rep[pn])
json.dump(rep, open(os.path.join(dd, "edge_vis.json"), "w"), indent=1); print("EDGE DONE")
