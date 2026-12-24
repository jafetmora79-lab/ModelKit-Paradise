"""Text-free landscape for a retail box: one of the game's photo dioramas (assets/photo_env, project assets), to be painted over.
TRANSP=1 blender -b --factory-startup -P tools/boxes/box_scene.py -- DIORAMA OUT.png [CAM_X CAM_Y CAM_Z TARGET_X TARGET_Y TARGET_Z LENS]"""
import bpy, os, math, sys
from mathutils import Vector
args = sys.argv[sys.argv.index("--") + 1:]; env = args.pop(0); out = args[0]
v = [float(x) for x in args[1:8]] if len(args) >= 8 else [0.10, -0.34, 0.075, -0.02, 0.25, 0.13, 30]
bpy.ops.wm.read_factory_settings(use_empty=True); SC = bpy.context.scene
bpy.ops.import_scene.gltf(filepath=os.path.abspath("assets/photo_env/%s.glb" % env))
SC.render.engine = "BLENDER_EEVEE"; SC.eevee.taa_render_samples = 64
SC.render.film_transparent = bool(os.environ.get("TRANSP")); SC.render.image_settings.color_mode = "RGBA"
SC.render.resolution_x = 2800; SC.render.resolution_y = 1632
SC.view_settings.view_transform = "AgX"; SC.view_settings.look = "AgX - Medium High Contrast"; SC.view_settings.exposure = -0.9
w = bpy.data.worlds.new("w"); SC.world = w; w.use_nodes = True; nt = w.node_tree
sky = nt.nodes.new("ShaderNodeTexSky"); sky.sky_type = "MULTIPLE_SCATTERING"; sky.sun_elevation = math.radians(6); sky.sun_rotation = math.radians(150); sky.air_density = 2.2
nt.links.new(sky.outputs[0], nt.nodes["Background"].inputs[0]); nt.nodes["Background"].inputs[1].default_value = 0.8
sun = bpy.data.lights.new("sun", "SUN"); sun.energy = 3.2; sun.color = (1.0, 0.74, 0.5); so = bpy.data.objects.new("sun", sun); SC.collection.objects.link(so)
so.rotation_euler = (math.radians(80), 0, math.radians(-150))
fill = bpy.data.lights.new("fill", "AREA"); fill.energy = 90; fill.size = 0.8; fill.color = (0.55, 0.7, 1.0)
fo = bpy.data.objects.new("fill", fill); SC.collection.objects.link(fo); fo.location = (-0.3, -0.3, 0.3); fo.rotation_euler = (math.radians(60), 0, math.radians(-30))
cam = bpy.data.objects.new("cam", bpy.data.cameras.new("cam")); SC.collection.objects.link(cam); SC.camera = cam; cam.data.lens = v[6]
cam.location = v[0:3]; cam.rotation_euler = (Vector(v[3:6]) - Vector(v[0:3])).to_track_quat("-Z", "Y").to_euler()
SC.render.filepath = out; bpy.ops.render.render(write_still=True); print("RENDERED")
