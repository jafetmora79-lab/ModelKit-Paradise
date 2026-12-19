"""Localized component reconstruction (experiment): open torn shell -> sealed molded part. Per part: weld, drop floating specks, fit a plane to every open boundary loop, flatten the loop onto it,
cap it flat in the colour of the surface it closes, recompute normals. Exterior faces away from the loops are untouched. blender -b -P recon_part.py -- <repo> <kit dir> <out dir> [parts...]"""
import bpy, bmesh, sys, os, math
import numpy as np
from mathutils import Vector

def boundary_loops(bm):
    be = [e for e in bm.edges if e.is_boundary]; adj = {}
    for e in be:
        for v in e.verts: adj.setdefault(v, []).append(e)
    used = set(); out = []
    for e in be:
        if e in used: continue
        loop = []; st = [e]; used.add(e)
        while st:
            x = st.pop(); loop.append(x)
            for v in x.verts:
                for y in adj[v]:
                    if y not in used: used.add(y); st.append(y)
        out.append(loop)
    return out

def shells(bm):
    seen = set(); out = []
    for f in bm.faces:
        if f in seen: continue
        st = [f]; seen.add(f); c = []
        while st:
            x = st.pop(); c.append(x)
            for e in x.edges:
                for g in e.link_faces:
                    if g not in seen: seen.add(g); st.append(g)
        out.append(c)
    return out

def reconstruct(obj, speck_diag=0.15):
    me = obj.data; bm = bmesh.new(); bm.from_mesh(me); bmesh.ops.remove_doubles(bm, verts=bm.verts[:], dist=1e-5); log = {"specks": 0, "loops": 0, "max_move": 0.0}
    kill = []
    for c in shells(bm):
        vs = [v.co for f in c for v in f.verts]; d = (Vector(map(max, zip(*vs))) - Vector(map(min, zip(*vs)))).length
        if d < speck_diag: kill += c; log["specks"] += 1
    if kill: bmesh.ops.delete(bm, geom=kill, context="FACES"); bmesh.ops.delete(bm, geom=[v for v in bm.verts if not v.link_faces], context="VERTS")
    uvl = bm.loops.layers.uv.verify()
    for L in boundary_loops(bm):
        vs = list({v for e in L for v in e.verts}); P = np.array([list(v.co) for v in vs]); c = P.mean(0); u, s, vt = np.linalg.svd(P - c); n = vt[2]
        nb = [l[uvl].uv.copy() for e in L for f in e.link_faces for l in f.loops if l.vert in e.verts]
        cuv = (sorted(x[0] for x in nb)[len(nb) // 2], sorted(x[1] for x in nb)[len(nb) // 2])
        for v in vs:                                       # flatten the loop onto its best-fit plane = a clean planar mating face
            d = float(np.dot(np.array(v.co) - c, n)); v.co = v.co - Vector(n) * d; log["max_move"] = max(log["max_move"], abs(d))
        new = bmesh.ops.holes_fill(bm, edges=L, sides=len(L) + 2)["faces"]
        for f in new:
            f.smooth = False
            for l in f.loops: l[uvl].uv = cuv
        log["loops"] += 1
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces[:])
    log["boundary"] = sum(1 for e in bm.edges if e.is_boundary); log["shells"] = len(shells(bm)); log["nonmanifold"] = sum(1 for e in bm.edges if len(e.link_faces) > 2); log["faces"] = len(bm.faces)
    bm.to_mesh(me); bm.free(); me.update(); return log

def setup_scene(repo, kdir):
    bpy.ops.wm.read_factory_settings(use_empty=True); bpy.ops.import_scene.gltf(filepath=kdir + "/lion_blockout.glb")
    img = bpy.data.images.load(repo + "/assets/kits/lion/lion_albedo.png")
    for m in bpy.data.materials:
        b = next((n for n in m.node_tree.nodes if n.type == "BSDF_PRINCIPLED"), None) if m.node_tree else None
        if b: t = m.node_tree.nodes.new("ShaderNodeTexImage"); t.image = img; m.node_tree.links.new(t.outputs["Color"], b.inputs["Base Color"])
    sc = bpy.context.scene; sc.render.engine = "BLENDER_WORKBENCH"; sh = sc.display.shading; sh.light = "STUDIO"; sh.show_object_outline = True; sh.single_color = (0.72, 0.72, 0.74)
    sc.world = bpy.data.worlds.new("w"); sc.world.color = (0.93, 0.94, 0.96); cam = bpy.data.objects.new("c", bpy.data.cameras.new("c")); sc.collection.objects.link(cam); cam.data.type = "ORTHO"; sc.camera = cam
    return sc, cam

def shoot(sc, cam, objs, path, view, gray, size=320, zoom=2.3, center=None):
    sh = sc.display.shading; sh.color_type = "SINGLE" if gray else "TEXTURE"
    for o in bpy.data.objects:
        if o.type == "MESH": o.hide_render = o not in objs
    vs = [o.matrix_world @ v.co for o in objs for v in o.data.vertices]; c = center or sum(vs, Vector()) / len(vs); r = max((v - c).length for v in vs); cam.data.ortho_scale = r * zoom
    cam.location = c + Vector(view).normalized() * 40; cam.rotation_euler = (c - cam.location).to_track_quat("-Z", "Y").to_euler()
    sc.render.resolution_x = sc.render.resolution_y = size; sc.render.filepath = path; bpy.ops.render.render(write_still=True)

def run(recon_fn=None, out_suffix=""):
    repo, kdir, out = sys.argv[-3:]; os.makedirs(out, exist_ok=True); sc, cam = setup_scene(repo, kdir); NAMES = ["Hind_Leg_L_Block_01", "Hind_Leg_R_Block_01"]
    cur = {n: bpy.data.objects[n] for n in NAMES}; rec = {}
    for n, o in cur.items():
        r = o.copy(); r.data = o.data.copy(); r.name = n + "_RECON"; sc.collection.objects.link(r); rec[n] = r; print("RECON", n, (recon_fn or reconstruct)(r))
    group = {s: [o for o in bpy.data.objects if o.type == "MESH" and o.name.startswith(f"Hind_Leg_{s}_") and not o.name.endswith("_RECON")] for s in "LR"}
    V = (-0.7, -0.8, 0.45)
    for n in NAMES:
        s = n.split("_")[2]; g = group[s]
        shoot(sc, cam, g, f"{out}/{n}_A_assembled.png", V, False, zoom=2.1)
        shoot(sc, cam, [cur[n]], f"{out}/{n}_B_cur_tex.png", V, False); shoot(sc, cam, [cur[n]], f"{out}/{n}_C_cur_gray.png", V, True)
        shoot(sc, cam, [rec[n]], f"{out}/{n}_D_new_tex.png", V, False); shoot(sc, cam, [rec[n]], f"{out}/{n}_E_new_gray.png", V, True)
        bm = bmesh.new(); bm.from_mesh(rec[n].data); big = max(boundary_loops_ := [], default=None) if False else None; bm.free()
        # underside = look at the biggest cap from outside
        me = rec[n].data; ctr = sum((v.co for v in me.vertices), Vector()) / len(me.vertices); best = None
        for p in me.polygons:
            if p.area > 0 and (best is None or p.area > best.area) and abs(me.vertices[p.vertices[0]].co.length) >= 0: best = p
        # biggest flat cap = the largest-area polygon (caps are single flat polys after holes_fill triangulation, so use the biggest planar fan: average normals of tris coplanar with it)
        nrm = best.normal.copy(); dirv = (rec[n].matrix_world.to_3x3() @ nrm)
        shoot(sc, cam, [cur[n]], f"{out}/{n}_F_cur_under.png", dirv, True); shoot(sc, cam, [rec[n]], f"{out}/{n}_G_new_under.png", dirv, True)
    # swap recon in, exploded + reassembled for both legs
    for n in NAMES: cur[n].hide_render = True
    for s in "LR":
        g = [rec[f"Hind_Leg_{s}_Block_01"] if o.name == f"Hind_Leg_{s}_Block_01" else o for o in group[s]]; vs = [o.matrix_world @ v.co for o in g for v in o.data.vertices]; c = sum(vs, Vector()) / len(vs)
        shoot(sc, cam, g, f"{out}/leg{s}_H_reassembled.png", V, False, size=420, zoom=2.1, center=c)
        base = {o: o.location.copy() for o in g}
        for o in g:
            oc = sum((o.matrix_world @ v.co for v in o.data.vertices), Vector()) / len(o.data.vertices); o.location = base[o] + (oc - c) * 0.9
        bpy.context.view_layer.update(); shoot(sc, cam, g, f"{out}/leg{s}_I_exploded.png", V, False, size=420, zoom=3.6, center=c)
        for o in g: o.location = base[o]
    print("DONE")


if __name__ == "__main__":
    run()
