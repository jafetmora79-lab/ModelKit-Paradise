"""Temporary HobbyLive streaming gear: desktop tripod with a compact camera (red REC light) and a small adjustable LED panel.
Centimetres, origin on the desk at the tripod's centre, the lens looks toward -z. Quick placeholder: Meshy replaces it later.
    blender -b -P tools/blender/stream_gear.py"""
import math
import os

src = open(os.path.join(os.path.dirname(os.path.abspath(__file__)), "props.py"), encoding="utf-8").read()
exec(src[:src.index("def box_base")])          # reuse the helpers (P, mat, obj, bevel, box, rod, reset, export) without baking the other props

reset()
graphite = mat("gear_graphite", (0.11, 0.12, 0.14), 0.48, 0.55)
silver = mat("gear_silver", (0.70, 0.72, 0.76), 0.30, 0.9)
cyan = mat("gear_cyan", (0.10, 0.80, 0.95), 0.4, 0.0, 1.4)
glass = mat("gear_glass", (0.03, 0.05, 0.09), 0.05, 0.3)
red = mat("gear_rec", (0.9, 0.05, 0.05), 0.4, 0.0)
led = mat("gear_led", (0.92, 0.96, 1.0), 0.5, 0.0, 0.6)

# tripod: three splayed legs, hub, centre column, ball head
hub = (0.0, 14.0, 0.0)
for k in range(3):
    a = math.radians(90 + k * 120)
    foot = (math.cos(a) * 8.0, 0.35, math.sin(a) * 8.0)
    rod("leg%d" % k, hub, foot, 0.45, graphite, 10, 0.35)
    rod("foot%d" % k, (foot[0], 0.0, foot[2]), (foot[0], 0.5, foot[2]), 0.6, silver, 10)
rod("hub", (0, 13.4, 0), (0, 14.8, 0), 1.4, silver, 16)
rod("column", (0, 14.8, 0), (0, 18.0, 0), 0.5, graphite, 10)
bpy.ops.mesh.primitive_uv_sphere_add(segments=16, ring_count=10, radius=1.1, location=P(0, 18.4, 0))
bpy.context.object.name = "ball"
bpy.context.object.data.materials.append(silver)
bpy.ops.object.shade_smooth()
# compact camera: body, grip band, lens with dark glass, REC light and a cyan accent line
box("cam_body", (0, 21.2, 0), (9.0, 5.6, 4.2), graphite, 0.35, 0.0, 3)
box("cam_top", (0, 24.1, 0.2), (4.2, 0.5, 2.4), silver, 0.15)
box("cam_band", (0, 21.2, -2.12), (9.05, 0.35, 0.2), cyan)
rod("lens", (0, 21.2, -2.0), (0, 21.2, -4.6), 1.9, graphite, 24)
rod("lens_ring", (0, 21.2, -4.3), (0, 21.2, -4.7), 2.05, silver, 24)
rod("lens_glass", (0, 21.2, -4.6), (0, 21.2, -4.75), 1.45, glass, 24)
bpy.ops.mesh.primitive_uv_sphere_add(segments=12, ring_count=8, radius=0.42, location=P(3.3, 23.0, -2.15))
bpy.context.object.name = "RecLight"
bpy.context.object.data.materials.append(red)
bpy.ops.object.shade_smooth()

# adjustable LED light: round base, stem, hinge, panel with a diffuser face and a cyan edge
lx = 17.0
rod("led_base", (lx, 0.0, 0.0), (lx, 0.9, 0.0), 3.4, graphite, 28)
rod("led_stem", (lx, 0.9, 0.0), (lx, 14.0, 0.0), 0.4, silver, 10)
rod("led_hinge", (lx - 1.0, 14.2, 0.0), (lx + 1.0, 14.2, 0.0), 0.7, silver, 12)
panel = box("led_panel", (lx, 17.0, 0.0), (10.0, 7.0, 1.1), graphite, 0.25, 0.0, 3)
face = box("LedPanel", (lx, 17.0, -0.57), (9.0, 6.0, 0.15), led, 0.1)
edge = box("led_edge", (lx, 17.0, -0.45), (10.1, 7.1, 0.12), cyan)
export("stream_gear")
