"""Builds the interactive poly bag (assets/props/bag_film.glb): two thin sheets with ribbed heat seals and a tear strip
that is already cut into segments, plus one shape key per bag state. Width is 1 (the game scales x to fit the runners),
length is BAG_L, the mouth is at +z (Godot coordinates).
    blender -b -P tools/blender/bag_film.py
Shape keys: grab_l, grab_r (lifted by a mouth corner), stretch, partial_l, partial_r (torn open from one side), open,
empty (collapsed). The resting sealed bag is the basis."""
import math
import os

import bpy
from mathutils import Vector, noise

OUT = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "..", "assets", "props")
BAG_L = 9.4
END = BAG_L / 2
STRIP = 0.6            # depth of the tear-off strip at the mouth
SEGMENTS = 8
HEIGHT = 0.95
NX = 32                # must be a multiple of SEGMENTS
KEYS = ["grab_l", "grab_r", "stretch", "partial_l", "partial_r", "open", "empty"]


def smooth(a, b, x):
    t = min(max((x - a) / (b - a), 0.0), 1.0)
    return t * t * (3 - 2 * t)


def rest(u, z, side):
    """Resting position of one sheet at width fraction u (0..1) and length position z."""
    x = u - 0.5
    ex = min(u, 1 - u)
    ez = END - abs(z)
    dome = math.sin(min(ex / 0.22, 1.0) * math.pi / 2) * math.sin(min(max(ez - 0.5, 0) / 1.8, 1.0) * math.pi / 2)
    y = side * HEIGHT * 0.5 * dome
    near = math.exp(-((ez - 0.85) / 0.7) ** 2)                     # creases fanning out of the heat seals
    y += near * 0.09 * math.sin(u * 31.0 + side * 1.7 + math.sin(u * 9.0) * 2.0) * smooth(0.45, 0.8, ez)
    y += noise.noise(Vector((u * 4.0, z * 0.8, side * 3.0))) * 0.11 * dome
    y += noise.noise(Vector((u * 13.0 + 5.0, z * 2.3, side * 5.0))) * 0.035 * smooth(0.0, 0.08, ex) * smooth(0.45, 0.9, ez)
    if ez < 0.45:                                                  # ribbed heat seal: ridges running across the bag
        y += side * 0.008 + 0.022 * math.cos(ez / 0.45 * math.pi * 4.0)
    return [x * (1.0 - 0.05 * dome), y, z]


def mouth(z):
    return smooth(1.6, END - STRIP, z)


def deform(key, u, z, side):
    p = rest(u, z, side)
    x = u - 0.5
    if key.startswith("grab"):
        c = -1.0 if key.endswith("_l") else 1.0
        w = math.exp(-((x - c * 0.5) / 0.42) ** 2) * math.exp(-((z - END) / 2.8) ** 2)
        p[0] -= c * 0.07 * w
        p[1] += 2.7 * w + 0.10 * w * math.sin(z * 5.0 + u * 8.0)
        p[2] += 0.15 * w
    elif key == "stretch":
        s = smooth(-0.5, END, z)
        p[0] *= 1.0 - 0.10 * math.sin(math.pi * s * 0.8)
        p[1] = p[1] * (1.0 - 0.3 * s) + 0.11 * math.sin(x * 46.0 + z * 0.7) * s * (1.0 - 0.5 * s)
        p[2] += 0.6 * s * s
    elif key.startswith("partial") or key == "open":
        ex = min(u, 1 - u)
        if key == "open":
            a = math.sin(min(ex / 0.16, 1.0) * math.pi / 2)
        else:
            c = -1.0 if key.endswith("_l") else 1.0
            a = smooth(-0.15, 0.3, c * x) * math.sin(min(ex / 0.08, 1.0) * math.pi / 2)
        m = mouth(z) * a
        if side > 0:
            p[1] += 1.9 * m
            p[2] -= 0.7 * m
        else:
            p[1] -= 0.08 * m
    elif key == "empty":
        n = noise.noise(Vector((u * 5.0, z * 0.9, side * 3.0 + 7.0)))
        n2 = noise.noise(Vector((u * 11.0, z * 2.1, 2.0)))
        p[0] *= 1.0 - 0.08 * abs(math.sin(z * 1.4))
        p[1] = -0.05 + side * 0.02 + 0.22 * n * smooth(0.0, 0.1, min(u, 1 - u)) + 0.08 * n2
        p[2] += n * 0.28
    return p


def rows(a, b, fine_at):
    """Length positions from a to b, dense inside the heat seals."""
    out = [a]
    while out[-1] < b - 1e-6:
        z = out[-1]
        step = 0.075 if (END - abs(z) < 0.5) else 0.22
        out.append(min(z + step, b))
    return out


def sheet_data(x0, x1, zs):
    """Vertices (u, z, side) and faces for both sheets over columns x0..x1; bottom sheet first so it draws first."""
    params, faces, alphas = [], [], []
    for side in (-1, 1):
        base = len(params)
        for z in zs:
            for ix in range(x0, x1 + 1):
                params.append((ix / NX, z, side))
        w = x1 - x0 + 1
        for iz in range(len(zs) - 1):
            for ix in range(x1 - x0):
                a = base + iz * w + ix
                q = [a, a + w, a + w + 1, a + 1]
                if side < 0:
                    q.reverse()
                faces.append(q)
    for u, z, side in params:
        ez = END - abs(z)
        if ez < 0.46:
            al = 0.95 if int(ez / 0.075) % 2 == 0 else 0.62          # ribs read as stripes
        elif min(u, 1 - u) < 0.012:
            al = 0.8
        else:
            al = 0.30
        alphas.append(al)
    return params, faces, alphas


def make(name, x0, x1, zs, material):
    params, faces, alphas = sheet_data(x0, x1, zs)

    def bl(p):
        return (p[0], -p[2], p[1])                                   # Godot -> Blender

    me = bpy.data.meshes.new(name)
    me.from_pydata([bl(rest(*p)) for p in params], [], faces)
    for f in me.polygons:
        f.use_smooth = True
    me.materials.append(material)
    col = me.color_attributes.new("Color", "FLOAT_COLOR", "CORNER")
    for poly in me.polygons:
        for li in poly.loop_indices:
            col.data[li].color = (1, 1, 1, alphas[me.loops[li].vertex_index])
    me.color_attributes.active_color_index = 0
    o = bpy.data.objects.new(name, me)
    bpy.context.collection.objects.link(o)
    o.shape_key_add(name="Basis", from_mix=False)
    for key in KEYS:
        sk = o.shape_key_add(name=key, from_mix=False)
        for i, p in enumerate(params):
            sk.data[i].co = bl(deform(key, *p))
    return len(faces) * 2


def main():
    bpy.ops.wm.read_factory_settings(use_empty=True)
    film = bpy.data.materials.new("film")
    tris = make("film", 0, NX, rows(-END, END - STRIP, True), film)
    per = NX // SEGMENTS
    for i in range(SEGMENTS):
        tris += make("tear_%d" % i, i * per, (i + 1) * per, rows(END - STRIP, END, True), film)
    os.makedirs(OUT, exist_ok=True)
    path = os.path.join(OUT, "bag_film.glb")
    bpy.ops.export_scene.gltf(filepath=path, export_format="GLB", export_yup=True, export_morph=True,
                              export_morph_normal=True, export_animations=False, export_vertex_color="ACTIVE")
    print("bag_film: %d triangles, %d bytes" % (tris, os.path.getsize(path)))


main()
