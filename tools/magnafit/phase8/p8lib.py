"""shared helpers: bm -> object with kit texture (material 0) and neutral plastic materials (1 = light grey armour interior, 2 = graphite), Workbench renders around the arm axis."""
import sys, os
import bpy, bmesh, numpy as np
from mathutils import Vector, Matrix
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__))); import limb as LB
AX = LB.AX
_K = os.environ.get("MODEL", "eclipse"); ALB = os.path.abspath(f"assets/kits/{_K}/{_K}_albedo.png")
def mats(me):
    img = bpy.data.images.get("alb") or bpy.data.images.load(ALB); img.name = "alb"
    m0 = bpy.data.materials.get("kit")
    if not m0:
        m0 = bpy.data.materials.new("kit"); m0.use_nodes = True
        tn = m0.node_tree.nodes.new("ShaderNodeTexImage"); tn.image = img; m0.node_tree.links.new(tn.outputs[0], m0.node_tree.nodes["Principled BSDF"].inputs[0])
        m0.node_tree.nodes["Principled BSDF"].inputs["Roughness"].default_value = 0.55
    def flat(name, rgb, rough):
        m = bpy.data.materials.get(name)
        if not m:
            m = bpy.data.materials.new(name); m.use_nodes = True; b = m.node_tree.nodes["Principled BSDF"]; b.inputs[0].default_value = (*rgb, 1); b.inputs["Roughness"].default_value = rough
            m.diffuse_color = (*rgb, 1)
        return m
    gm = flat("INT_gunmetal", (0.10, 0.105, 0.125), 0.35)
    for m in (m0, flat("INT_plastic", (0.78, 0.78, 0.76), 0.55), flat("INT_graphite", (0.035, 0.035, 0.045), 0.45), gm): me.materials.append(m)
def make_obj(bm, name, smooth=True):
    me = bpy.data.meshes.new(name); bm.to_mesh(me); mats(me)
    for p in me.polygons: p.use_smooth = smooth
    ob = bpy.data.objects.new(name, me); bpy.context.scene.collection.objects.link(ob); return ob
def setup(res=800):
    sc = bpy.context.scene; sc.render.engine = 'BLENDER_WORKBENCH'; sc.render.resolution_x = sc.render.resolution_y = res
    sh = sc.display.shading; sh.light = 'STUDIO'; sh.color_type = 'TEXTURE'; sh.show_backface_culling = False; sh.show_cavity = False
    sc.world = bpy.data.worlds.new("w"); sc.world.color = (0.92, 0.92, 0.94)
    if not sc.camera:
        cam = bpy.data.objects.new("c", bpy.data.cameras.new("c")); sc.collection.objects.link(cam); sc.camera = cam; cam.data.type = 'ORTHO'
    return sc
def bbox(objs):
    pts = np.array([(o.matrix_world @ Vector(c))[:] for o in objs for c in o.bound_box]); return pts.min(0), pts.max(0)
def shoot(objs, path, direction, centre=None, extent=None, hide_others=(), up=None, clay=False):
    sc = bpy.context.scene; cam = sc.camera
    for o in bpy.data.objects:
        if o.type == 'MESH': o.hide_render = o not in objs
    lo, hi = bbox(objs); c = Vector((lo + hi) / 2) if centre is None else Vector(centre)
    d = Vector(direction).normalized(); ax = Vector(-AX) if up is None else Vector(up).normalized()
    u = (ax - d * ax.dot(d)); u = u.normalized() if u.length > 1e-4 else Vector((0, 0, 1)); xc = u.cross(d).normalized()
    cam.matrix_world = Matrix(((xc.x, u.x, d.x, 0), (xc.y, u.y, d.y, 0), (xc.z, u.z, d.z, 0), (0, 0, 0, 1)))
    P = [(Vector(p) - c) for p in (np.array([(o.matrix_world @ Vector(v))[:] for o in objs for v in o.bound_box]))]
    ext = extent or max(max(abs(q.dot(xc)) for q in P), max(abs(q.dot(u)) for q in P)) * 2.2
    cam.location = c + d * 6; cam.data.ortho_scale = ext; cam.data.clip_end = 50
    sc.display.shading.color_type = 'MATERIAL' if clay else 'TEXTURE'
    sc.render.filepath = os.path.abspath(path); bpy.ops.render.render(write_still=True)
VIEWS = {"front": (0, -1, 0), "back": (0, 1, 0), "outer": (-1, 0, 0), "inner": (1, 0, 0)}
