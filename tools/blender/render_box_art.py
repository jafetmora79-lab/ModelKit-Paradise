"""Renders the box pictures of every kit from its original textured model (Eevee):
assets/kits/<kit>/<kit>_cover.jpg (hero 3/4 view) and <kit>_side.jpg (side profile). Lettering is added in Godot.
    blender -b -P tools/blender/render_box_art.py [-- wolf lion ...]
The source GLB is only read; nothing about the kit meshes is changed."""
import math
import os
import sys

import bpy
from mathutils import Vector

ROOT = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "..")
KITS = ["wolf", "rhino", "lion", "scorpion", "cheetah", "hyena", "panther", "bull", "lobster", "ironjaw", "rex", "ironcrest", "riftspine", "shatterback", "hellhorn"]
# direction the model's nose points in Blender after import
FORWARD = {"lobster": (0, -1, 0), "wolf": (0, -1, 0), "ironjaw": (0, -1, 0), "rex": (0, -1, 0), "ironcrest": (0, -1, 0), "riftspine": (0, -1, 0), "shatterback": (0, -1, 0), "hellhorn": (0, -1, 0)}
ACCENT = {"wolf": (0.95, 0.45, 0.08), "rhino": (0.55, 0.62, 0.72), "lion": (0.95, 0.66, 0.10),
          "scorpion": (0.45, 0.75, 0.20), "cheetah": (0.98, 0.56, 0.10), "hyena": (0.82, 0.22, 0.14),
          "panther": (0.48, 0.30, 0.85), "bull": (0.80, 0.14, 0.16), "lobster": (0.90, 0.30, 0.12),
          "ironjaw": (0.20, 0.62, 0.66),
          "rex": (0.10, 0.62, 0.50), "ironcrest": (0.20, 0.45, 0.85), "riftspine": (0.95, 0.62, 0.10),
          "shatterback": (0.92, 0.42, 0.08), "hellhorn": (0.55, 0.25, 0.75)}
NAVY = (0.06, 0.08, 0.14)


def lin(c):
    return tuple(v / 12.92 if v <= 0.04045 else ((v + 0.055) / 1.055) ** 2.4 for v in c)


def light(kind, energy, color, loc, target, size=4.0):
    l = bpy.data.lights.new(kind, kind)
    l.energy, l.color = energy, color
    if kind == "AREA":
        l.size = size
    o = bpy.data.objects.new(kind, l)
    bpy.context.scene.collection.objects.link(o)
    o.location = loc
    o.rotation_euler = (target - loc).to_track_quat("-Z", "Y").to_euler()


def backdrop(accent, rays):
    """World seen by the camera only: navy, with a glow (and sun rays) in the kit's colour behind the model."""
    w = bpy.data.worlds.new("w")
    bpy.context.scene.world = w
    w.use_nodes = True
    nt = w.node_tree
    nt.nodes.clear()
    N = nt.nodes.new
    tc = N("ShaderNodeTexCoord")
    sep = N("ShaderNodeSeparateXYZ")
    nt.links.new(tc.outputs["Window"], sep.inputs[0])

    def math_(op, a, b=None):
        n = N("ShaderNodeMath")
        n.operation = op
        for i, v in enumerate((a, b)):
            if v is None:
                continue
            if isinstance(v, (int, float)):
                n.inputs[i].default_value = v
            else:
                nt.links.new(v, n.inputs[i])
        return n.outputs[0]

    x = math_("MULTIPLY", math_("SUBTRACT", sep.outputs[0], 0.5), 1.43)
    y = math_("SUBTRACT", sep.outputs[1], 0.55)
    r = math_("SQRT", math_("ADD", math_("MULTIPLY", x, x), math_("MULTIPLY", y, y)))
    glow = math_("POWER", math_("MAXIMUM", math_("SUBTRACT", 1.0, math_("MULTIPLY", r, 1.35)), 0.0), 1.5)
    if rays:
        a = math_("ARCTAN2", y, x)
        s = math_("ADD", 0.7, math_("MULTIPLY", 0.3, math_("SINE", math_("MULTIPLY", a, 16.0))))
        glow = math_("MULTIPLY", glow, s)
    else:
        glow = math_("MULTIPLY", glow, 0.0)
    mix = N("ShaderNodeMix")
    mix.data_type = "RGBA"
    nt.links.new(glow, mix.inputs["Factor"])
    mix.inputs["A"].default_value = (*lin(NAVY), 1)
    mix.inputs["B"].default_value = (*lin(accent), 1)
    seen = N("ShaderNodeBackground")
    nt.links.new(mix.outputs["Result"], seen.inputs["Color"])
    amb = N("ShaderNodeBackground")
    amb.inputs["Color"].default_value = (0.20, 0.23, 0.32, 1)
    lp = N("ShaderNodeLightPath")
    ms = N("ShaderNodeMixShader")
    nt.links.new(lp.outputs["Is Camera Ray"], ms.inputs[0])
    nt.links.new(amb.outputs[0], ms.inputs[1])
    nt.links.new(seen.outputs[0], ms.inputs[2])
    out = N("ShaderNodeOutputWorld")
    nt.links.new(ms.outputs[0], out.inputs["Surface"])


def fit(cam, points, center, direction, aspect, fill_w, fill_h, shift_up):
    """Place a perspective camera along `direction` so the points fill the given share of the frame."""
    cam.rotation_euler = (-direction).to_track_quat("-Z", "Y").to_euler()
    q = cam.rotation_euler.to_quaternion()
    right, up = q @ Vector((1, 0, 0)), q @ Vector((0, 1, 0))
    th = math.tan(cam.data.angle_x / 2)
    tv = th / aspect
    xs = [(p - center).dot(right) for p in points]
    ys = [(p - center).dot(up) for p in points]
    mid = right * (max(xs) + min(xs)) / 2 + up * (max(ys) + min(ys)) / 2
    c = center + mid
    dist = 0.0
    for p in points:
        rel = p - c
        depth = rel.dot(direction)
        dist = max(dist, depth + abs(rel.dot(right)) / (th * fill_w), depth + abs(rel.dot(up)) / (tv * fill_h))
    cam.location = c + direction * dist - up * (tv * dist * shift_up * 2)


def render(path, w, h):
    sc = bpy.context.scene
    sc.render.resolution_x, sc.render.resolution_y = w, h
    sc.render.image_settings.file_format = "JPEG"
    sc.render.image_settings.quality = 86
    sc.render.filepath = os.path.abspath(path)
    bpy.ops.render.render(write_still=True)


def kit_art(kit):
    bpy.ops.wm.read_factory_settings(use_empty=True)
    bpy.ops.import_scene.gltf(filepath=os.path.abspath(os.path.join(ROOT, "source", "meshy", kit + ".glb")))
    sc = bpy.context.scene
    meshes = [o for o in sc.objects if o.type == "MESH"]
    points = [o.matrix_world @ v.co for o in meshes for v in o.data.vertices]
    lo = Vector([min(p[i] for p in points) for i in range(3)])
    hi = Vector([max(p[i] for p in points) for i in range(3)])
    c, size = (lo + hi) / 2, max(hi - lo)
    pts = points[::max(1, len(points) // 4000)]
    fwd = Vector(FORWARD.get(kit, (-1, 0, 0)))
    side = fwd.cross(Vector((0, 0, 1)))        # the model's right-hand side
    sc.render.engine = "BLENDER_EEVEE"
    sc.view_settings.view_transform = "Standard"
    cam = bpy.data.objects.new("cam", bpy.data.cameras.new("cam"))
    sc.collection.objects.link(cam)
    sc.camera = cam
    cam.data.clip_start = size * 0.01
    cam.data.clip_end = size * 40
    k = size * size                            # light power scales with the square of distance
    accent = ACCENT[kit]
    light("AREA", 42 * k, (1.0, 0.95, 0.88), c + (fwd * 0.8 + side * 0.9 + Vector((0, 0, 1.3))) * size, c, size * 0.9)
    light("AREA", 12 * k, (0.75, 0.83, 1.0), c + (fwd * 0.6 - side * 1.4 + Vector((0, 0, 0.3))) * size, c, size * 1.4)
    light("AREA", 40 * k, lin(accent), c + (-fwd * 1.0 - side * 0.6 + Vector((0, 0, 0.9))) * size, c, size * 0.5)
    out = os.path.join(ROOT, "assets", "kits", kit, kit)

    # hero: three-quarter view from the model's front right, a little above
    backdrop(accent, True)
    cam.data.lens = 70
    d = (fwd * 0.72 + side * 0.69).normalized() * math.cos(0.20) + Vector((0, 0, math.sin(0.20)))
    fit(cam, pts, c, d.normalized(), 1100 / 770, 0.93, 0.66, 0.035)
    render(out + "_cover.jpg", 1100, 770)

    backdrop(accent, False)
    cam.data.lens = 110
    fit(cam, pts, c, side.normalized(), 236 / 92, 0.96, 0.90, 0.0)
    render(out + "_side.jpg", 944, 368)
    print("ART", kit, "size %.2f" % size)


for name in (sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else KITS):
    kit_art(name)
