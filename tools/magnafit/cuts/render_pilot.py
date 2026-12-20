"""blender -b build/cuts/pilot/eclipse_cuts_conn.blend -P render_pilot.py -- <outdir> : normals from master, then connector pilot views, assembled-vs-master diff, GLB export."""
import sys, os, json
HERE = os.path.dirname(os.path.abspath(__file__)); sys.path.insert(0, HERE); sys.path.insert(0, os.path.join(HERE, "..")); sys.path.insert(0, os.path.join(HERE, "..", "phase8"))
import bpy, bmesh, numpy as np
import model as MD, mlib as M, p8lib as L
from mathutils import Vector
out = sys.argv[sys.argv.index("--") + 1]; os.makedirs(out, exist_ok=True)
d = os.path.dirname(os.path.abspath(bpy.data.filepath)); order = json.load(open(os.path.join(d, "report.json")))["order"]; conn = json.load(open(os.path.join(d, "connectors.json"))); pil = json.load(open(os.path.join(d, "pilot.json")))
pieces = [bpy.data.objects[n] for n in order]
_b = set(bpy.data.objects); bpy.ops.import_scene.gltf(filepath=os.path.join(M.REPO, "source", "meshy", MD.GLB + ".glb"))
mm = [x for x in bpy.data.objects if x.type == 'MESH' and x not in _b]; master = mm[0]
if len(mm) > 1:
    bpy.ops.object.select_all(action='DESELECT')
    for x in mm: x.select_set(True)
    bpy.context.view_layer.objects.active = master; bpy.ops.object.join()
master.data.transform(master.matrix_world); master.matrix_world.identity(); master.name = "ORIGINAL"
for p in master.data.polygons: p.use_smooth = True
for o in pieces:
    for p in o.data.polygons:
        if p.material_index == 1: p.material_index = 2; p.use_smooth = False
    ext = {v for p in o.data.polygons if p.material_index == 0 for v in p.vertices}
    g = o.vertex_groups.new(name="ext"); g.add(list(ext), 1.0, 'REPLACE')
    m = o.modifiers.new("dt", 'DATA_TRANSFER'); m.object = master; m.use_loop_data = True; m.data_types_loops = {'CUSTOM_NORMAL'}; m.loop_mapping = 'POLYINTERP_NEAREST'; m.vertex_group = "ext"
    bpy.context.view_layer.objects.active = o; bpy.ops.object.modifier_apply(modifier="dt")
sc = L.setup(900); UP = (0, 0, 1)
lo, hi = L.bbox(pieces); C = (lo + hi) / 2; EXT = float(hi[2] - lo[2]) * 1.1
def shot(objs, name, dr, **k): L.shoot(objs, f"{out}/{name}.png", dr, up=UP, **k)
for v, dr in (("front", (0, -1, 0)), ("back", (0, 1, 0))):
    shot([master], f"o_{v}", dr, centre=C, extent=EXT); shot(pieces, f"a_{v}", dr, centre=C, extent=EXT)
def section(o, name, co, nrm):
    """cutaway copy of o, keeping the side of the plane (co, nrm) opposite to nrm."""
    bm = bmesh.new(); bm.from_mesh(o.data); bmesh.ops.bisect_plane(bm, geom=list(bm.verts) + list(bm.edges) + list(bm.faces), plane_co=co - o.location * 0, plane_no=nrm, clear_outer=True)
    # cut faces from clear_outer stay open: close with a graphite cap so the cross-section reads solid
    be = [e for e in bm.edges if e.is_boundary]
    if be:
        r = bmesh.ops.triangle_fill(bm, use_beauty=True, edges=be)
        for f in r["geom"]:
            if isinstance(f, bmesh.types.BMFace): f.material_index = 3
    me = bpy.data.meshes.new(name); bm.to_mesh(me); bm.free(); L.mats(me); ob = bpy.data.objects.new(name, me); bpy.context.scene.collection.objects.link(ob); ob.location = o.location.copy(); return ob
sc.render.resolution_x = sc.render.resolution_y = 520
tiles = []
for e in pil:
    a, b = e["pair"]; A, B = bpy.data.objects[a], bpy.data.objects[b]; rec = [c for c in conn if c["pieces"] == [a, b]][0]
    no = Vector(rec["plane_normal"]).normalized(); mp = Vector(rec["mount_point"]); u = no.cross(Vector((0, 0, 1)) if abs(no.z) < 0.9 else Vector((1, 0, 0))).normalized()
    ext = max(e["clearance"] * 7, 0.34); key = a.rsplit("_", 1)[0]
    # section plane contains no and u... normal v
    v = no.cross(u).normalized()
    def cut_view(off, name):
        A.location = no * off; B.location = Vector()
        sa, sb = section(A, "sa", mp + no * off, v), section(B, "sb", mp, v)
        for ob in (A, B): ob.hide_render = True
        L.shoot([sa, sb], f"{out}/{name}.png", tuple(v), up=tuple(no) if False else UP, centre=mp + no * (off * 0.5) - no * 0.0, extent=ext, clay=False)
        for ob in (sa, sb): bpy.data.objects.remove(ob)
        A.location = Vector()
    tiles.append((f"{key}_1_separated", None)); 
    A.location = no * 0.09; shot([A, B], f"{key}_1_separated", tuple(u * 0.9 + no * 0.35), centre=mp, extent=0.34 + 0.0); A.location = Vector()
    shot([B], f"{key}_2_socket", tuple(no * 0.6 + u * 0.8), centre=mp, extent=ext); shot([A], f"{key}_3_peg", tuple(-no * 0.6 + u * 0.8), centre=mp, extent=ext)
    cut_view(e["peg_length"] * 0.55 + 0.0, f"{key}_4_partial_section"); cut_view(0.0, f"{key}_5_assembled_section")
    shot([A, B], f"{key}_6_assembled_exterior", tuple(u + no * 0.2), centre=mp, extent=ext * 2.4)
bpy.ops.object.select_all(action='DESELECT')
for o in pieces: o.select_set(True)
bpy.ops.export_scene.gltf(filepath=os.path.abspath(f"{out}/eclipse_cuts_conn.glb"), use_selection=True, export_normals=True, export_texcoords=True, export_materials='EXPORT', export_yup=True)
print("RENDERPILOT done")
