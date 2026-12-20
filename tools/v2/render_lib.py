"""Neutral product-lighting renders in Blender (EEVEE). Textured or grey clay. JPG output."""
import bpy, math, os
from mathutils import Vector

def setup(res=(900, 700), ground=True, ground_z=None):
    sc = bpy.context.scene
    sc.render.engine = "BLENDER_EEVEE"
    sc.render.resolution_x, sc.render.resolution_y = res
    sc.render.image_settings.file_format = "JPEG"; sc.render.image_settings.quality = 82
    sc.view_settings.view_transform = "Standard"
    sc.world = bpy.data.worlds.new("w"); sc.world.use_nodes = True
    bg = sc.world.node_tree.nodes["Background"]; bg.inputs[0].default_value = (0.86, 0.87, 0.90, 1); bg.inputs[1].default_value = 0.9
    cam = bpy.data.objects.new("cam", bpy.data.cameras.new("cam")); sc.collection.objects.link(cam); sc.camera = cam
    cam.data.lens = 80; cam.data.clip_start = 0.01; cam.data.clip_end = 50
    for n, loc, e in (("key", (1, -1.2, 1.6), 3.2), ("fill", (-1.4, -0.4, 0.8), 1.1), ("rim", (0.2, 1.6, 0.9), 1.4), ("top", (0, 0, 2), 0.9)):
        l = bpy.data.lights.new(n, "SUN"); l.energy = e; l.angle = math.radians(18)
        ob = bpy.data.objects.new(n, l); sc.collection.objects.link(ob)
        ob.rotation_euler = (-Vector(loc)).to_track_quat("-Z", "Y").to_euler()
    return sc, cam

def clay_material():
    m = bpy.data.materials.get("clay") or bpy.data.materials.new("clay"); m.use_nodes = True
    b = m.node_tree.nodes["Principled BSDF"]; b.inputs["Base Color"].default_value = (0.70, 0.70, 0.72, 1); b.inputs["Roughness"].default_value = 0.75
    return m

def add_ground(z, size=3.0):
    bpy.ops.mesh.primitive_plane_add(size=size, location=(0, 0, z))
    g = bpy.context.object; g.name = "bench"
    m = bpy.data.materials.new("benchmat"); m.use_nodes = True
    b = m.node_tree.nodes["Principled BSDF"]; b.inputs["Base Color"].default_value = (0.62, 0.64, 0.68, 1); b.inputs["Roughness"].default_value = 0.9
    g.data.materials.append(m); return g

def view(sc, cam, target, dist, az, el, path):
    a = math.radians(az); e = math.radians(el)
    d = Vector((math.cos(a)*math.cos(e), math.sin(a)*math.cos(e), math.sin(e)))
    cam.location = Vector(target) + d*dist
    cam.rotation_euler = (Vector(target) - cam.location).to_track_quat("-Z", "Y").to_euler()
    sc.render.filepath = path; bpy.ops.render.render(write_still=True)

def set_clay(objs, on):
    cm = clay_material()
    for ob in objs:
        if on:
            ob["_orig"] = [m.name if m else "" for m in ob.data.materials]
            for i in range(len(ob.data.materials)): ob.data.materials[i] = cm
        else:
            for i, n in enumerate(ob.get("_orig", [])): ob.data.materials[i] = bpy.data.materials.get(n)

def bounds(objs):
    vs = [ob.matrix_world @ v.co for ob in objs for v in ob.data.vertices]
    mn = Vector((min(v.x for v in vs), min(v.y for v in vs), min(v.z for v in vs))); mx = Vector((max(v.x for v in vs), max(v.y for v in vs), max(v.z for v in vs)))
    return mn, mx, (mn+mx)/2, (mx-mn).length/2

def to_kit_scale(objs, k=10.0):
    """master units -> kit/game units (x10). EEVEE shadow bias misbehaves on tiny geometry (thin walls look see-through otherwise)."""
    from mathutils import Matrix
    for ob in objs:
        ob.data.transform(Matrix.Scale(k, 4)); ob.location = ob.location * k
