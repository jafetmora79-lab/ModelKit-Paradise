"""Shared Blender helpers for the 7B pilot: load a kit GLB with the real albedo, isolate one part, render exterior / clay / interior / grazing / section views."""
import bpy, bmesh, math, os
from mathutils import Vector

def load(glb, albedo):
    before = set(bpy.data.objects)
    bpy.ops.import_scene.gltf(filepath=glb)
    objs = [o for o in bpy.data.objects if o not in before and o.type == 'MESH']
    img = bpy.data.images.load(os.path.abspath(albedo)); img.colorspace_settings.name = 'sRGB'
    for m in bpy.data.materials:
        if m.use_nodes and "INT" not in m.name.upper():
            for n in m.node_tree.nodes:
                if n.type == 'TEX_IMAGE': n.image = img
    return objs

def bbox(objs):
    pts = [o.matrix_world @ Vector(c) for o in objs for c in o.bound_box]
    lo = Vector(map(min, zip(*pts))); hi = Vector(map(max, zip(*pts))); return lo, hi

def setup(size_px, color_type):
    sc = bpy.context.scene; sc.render.engine = 'BLENDER_WORKBENCH'; sc.render.resolution_x = sc.render.resolution_y = size_px
    sh = sc.display.shading; sh.light = 'STUDIO'; sh.color_type = color_type; sh.single_color = (0.78, 0.78, 0.76)
    sh.show_backface_culling = False; sh.show_cavity = False
    sc.world = bpy.data.worlds.new("w"); sc.world.color = (0.9, 0.9, 0.92); sc.render.film_transparent = False
    if not sc.camera:
        cam = bpy.data.objects.new("cam", bpy.data.cameras.new("cam")); sc.collection.objects.link(cam); sc.camera = cam
        cam.data.type = 'ORTHO'
    return sc

def render(obj, direction, out, clay=False, size_px=520, margin=1.25, color_type=None):
    """direction: unit-ish Vector from the part toward the camera (world)."""
    sc = setup(size_px, color_type or ('SINGLE' if clay else 'TEXTURE'))
    lo, hi = bbox([obj]); c = (lo + hi) / 2; r = (hi - lo).length
    cam = sc.camera; d = direction.normalized(); cam.location = c + d * r * 3
    cam.rotation_euler = (-d).to_track_quat('-Z', 'Z' if abs(d.z) < 0.95 else 'Y').to_euler(); cam.data.ortho_scale = r * margin
    for o in bpy.data.objects:
        if o.type == 'MESH': o.hide_render = (o is not obj and not getattr(o, "_keep", False)); 
    sc.render.filepath = os.path.abspath(out); bpy.ops.render.render(write_still=True)

def outward(obj, all_objs):
    lo, hi = bbox(all_objs); mc = (lo + hi) / 2; a, b = bbox([obj]); pc = (a + b) / 2
    v = pc - mc; v.z *= 0.3
    return v.normalized() if v.length > 1e-6 else Vector((0, -1, 0))

def section_copy(obj, normal, name="sect"):
    """cut a copy of the part with a plane through its bbox centre (keeps the half behind the plane); shows wall thickness / interior."""
    me = obj.data.copy(); o2 = bpy.data.objects.new(name, me); o2.matrix_world = obj.matrix_world; bpy.context.scene.collection.objects.link(o2)
    bm = bmesh.new(); bm.from_mesh(me); lo, hi = bbox([obj]); c = (lo + hi) / 2
    geom = bm.verts[:] + bm.edges[:] + bm.faces[:]
    bmesh.ops.bisect_plane(bm, geom=geom, plane_co=c, plane_no=normal, clear_outer=True, clear_inner=False)
    bm.to_mesh(me); bm.free(); return o2
