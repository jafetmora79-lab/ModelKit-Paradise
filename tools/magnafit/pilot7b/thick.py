import sys, bpy, bmesh, statistics
from mathutils import Vector
from mathutils.bvhtree import BVHTree
glb, *names = sys.argv[sys.argv.index("--") + 1:]
bpy.ops.wm.read_factory_settings(use_empty=True); bpy.ops.import_scene.gltf(filepath=glb)
for o in bpy.data.objects:
    if o.type != 'MESH' or o.name.split(".")[0] not in names: continue
    bm = bmesh.new(); bm.from_mesh(o.data); bmesh.ops.remove_doubles(bm, verts=bm.verts, dist=1e-6); bm.faces.ensure_lookup_table()
    t = BVHTree.FromBMesh(bm); diag = o.dimensions.length; th = []; miss = 0
    for f in list(bm.faces)[::5]:
        c = f.calc_center_median(); n = f.normal
        hit = t.ray_cast(c - n * 1e-4, -n)
        if hit[0] is None: miss += 1
        else: th.append(hit[3] / diag)
    th.sort(); q = lambda p: round(th[int(p * (len(th) - 1))], 4) if th else None
    # volume sign: closed solid should have positive volume w/ outward normals
    vol = bm.calc_volume(signed=True)
    print("THICK", o.name, "thick_q10/50/90", q(.1), q(.5), q(.9), "no_back_hit", round(miss / max(1, miss + len(th)), 2), "volume", round(vol, 5), "diag", round(diag, 3))
