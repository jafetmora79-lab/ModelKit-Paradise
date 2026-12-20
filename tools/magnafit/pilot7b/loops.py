import sys, os, bpy, bmesh
from mathutils import Vector
glb, *names = sys.argv[sys.argv.index("--") + 1:]
bpy.ops.wm.read_factory_settings(use_empty=True); bpy.ops.import_scene.gltf(filepath=glb)
for o in bpy.data.objects:
    if o.type != 'MESH' or o.name.split(".")[0] not in names: continue
    bm = bmesh.new(); bm.from_mesh(o.data); bmesh.ops.remove_doubles(bm, verts=bm.verts, dist=1e-6)
    diag = o.dimensions.length; open_e = [e for e in bm.edges if len(e.link_faces) == 1]; seen = set(); loops = []
    ve = {}
    for e in open_e:
        for v in e.verts: ve.setdefault(v, []).append(e)
    for e in open_e:
        if e in seen: continue
        st = [e]; L = 0; n = 0
        while st:
            x = st.pop()
            if x in seen: continue
            seen.add(x); L += x.calc_length(); n += 1
            for v in x.verts: st += [y for y in ve[v] if y not in seen]
        loops.append((round(L / diag, 3), n))
    loops.sort(reverse=True)
    nm = sum(1 for e in bm.edges if len(e.link_faces) > 2)
    print("LOOPS", o.name, "faces", len(bm.faces), "diag", round(diag, 3), "nonmanifold", nm, loops[:12], "n", len(loops))
