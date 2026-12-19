"""Decorative interior door for the hobby room: frame, slab with raised panels, lever handle and three hinges.
Centimetres, origin bottom centre, the room side faces +z. Plain geometry, no textures.
    blender -b -P tools/blender/door.py"""
import os

src = open(os.path.join(os.path.dirname(os.path.abspath(__file__)), "props.py"), encoding="utf-8").read()
exec(src[:src.index("def box_base")])
OUT = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "..", "assets", "room")

reset()
paint = mat("door_paint", (0.88, 0.86, 0.82), 0.55, 0.0)
frame = mat("door_frame", (0.92, 0.91, 0.88), 0.5, 0.0)
steel = mat("door_steel", (0.72, 0.74, 0.78), 0.3, 0.9)
W, H, D = 98.0, 208.0, 8.0
# casing: two sides and a head, standing proud of the wall; the opening behind the slab is dark
box("casing_l", (-W / 2 + 3.5, H / 2, 0.0), (7.0, H, D), frame, 0.3)
box("casing_r", (W / 2 - 3.5, H / 2, 0.0), (7.0, H, D), frame, 0.3)
box("casing_top", (0.0, H - 3.5, 0.0), (W, 7.0, D), frame, 0.3)
# slab, slightly recessed, with four raised panels on the room side
sw, sh = 84.0, 201.0
box("slab", (0.0, sh / 2, -0.5), (sw, sh, 3.6), paint, 0.4)
for i, (cy, ph) in enumerate(((150.0, 58.0), (68.0, 74.0))):
    for j, cx in enumerate((-19.0, 19.0)):
        box("panel_%d_%d" % (i, j), (cx, cy, 1.5), (32.0, ph, 0.9), paint, 0.25)
# lever handle on the right, with its rose
rod("rose", (30.0, 100.0, 1.4), (30.0, 100.0, 2.2), 2.6, steel, 20)
rod("lever_stem", (30.0, 100.0, 2.2), (30.0, 100.0, 5.5), 0.9, steel, 12)
rod("lever", (30.0, 100.0, 5.5), (18.0, 100.0, 5.5), 0.9, steel, 12)
# hinges on the left edge (knuckles seen from the room side)
for k, hy in enumerate((22.0, 100.0, 178.0)):
    rod("hinge_%d" % k, (-41.5, hy - 6.0, 1.9), (-41.5, hy + 6.0, 1.9), 1.15, steel, 14)
    box("leaf_%d" % k, (-39.5, hy, 1.4), (4.0, 11.0, 0.5), steel)
# threshold
box("threshold", (0.0, 0.8, 0.0), (W - 14.0, 1.6, D), steel, 0.2)
os.makedirs(OUT, exist_ok=True)
bpy.ops.export_scene.gltf(filepath=os.path.join(OUT, "interior_door.glb"), export_format="GLB", export_apply=True, export_yup=True,
                          export_materials="EXPORT", export_animations=False)
print("PROP door", os.path.getsize(os.path.join(OUT, "interior_door.glb")))
