extends SceneTree
## Renders one production kit (real Kit, real materials) fully assembled, 2 angles side by side, on a neutral background.
##   godot --path . --rendering-method gl_compatibility --resolution 1100x600 -s tests/magnafit_prod_shot.gd -- <kit_id> <out.png> [legacy]
func _initialize() -> void:
	await process_frame
	_run()


func _run() -> void:
	var a := OS.get_cmdline_user_args()
	var def := KitDefs.get_def(a[0])
	var kit := Kit.new()
	kit.def = def
	root.add_child(kit)
	kit.setup(load(def["assembled"]), load(def["flat"]), Vector3(40, 0.2, 40))
	kit.auto_place_all()
	await process_frame
	var worst := 0.0
	var worst_k := ""
	for k in kit.parts:
		var d: float = ((kit.parts[k] as MeshInstance3D).global_transform.origin - (kit.targets[k] as Transform3D).origin).length()
		if d > worst:
			worst = d
			worst_k = k
	print("auto_place_all: worst part offset from target %.4f (%s), attached modules %d/%d" % [worst, worst_k, kit.attached_count(), kit.modules.size()])
	if OS.get_cmdline_user_args().size() < 3:
		kit.finish_assembly()
	var env := WorldEnvironment.new()
	env.environment = Environment.new()
	env.environment.background_mode = Environment.BG_COLOR
	env.environment.background_color = Color(0.82, 0.84, 0.88)
	env.environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.environment.ambient_light_color = Color(0.75, 0.75, 0.8)
	root.add_child(env)
	var sun := DirectionalLight3D.new()
	sun.rotation = Vector3(-0.8, 0.6, 0)
	root.add_child(sun)
	var cam := Camera3D.new()
	root.add_child(cam)
	await create_timer(4.0).timeout
	var box := AABB()
	var first := true
	for k in kit.parts:
		var mi := kit.parts[k] as MeshInstance3D
		var bb := mi.global_transform * mi.get_aabb()
		box = bb if first else box.merge(bb)
		first = false
	var c := box.get_center()
	var dist := box.size.length() * 1.05
	var imgs: Array[Image] = []
	for yaw in [0.7, PI + 0.7]:
		cam.global_position = c + Vector3(sin(yaw), 0.3, cos(yaw)) * dist
		cam.look_at(c, Vector3.UP)
		for i in 8:
			await process_frame
		imgs.append(root.get_texture().get_image())
	var w := imgs[0].get_width()
	var out := Image.create(w * 2, imgs[0].get_height(), false, imgs[0].get_format())
	out.blit_rect(imgs[0], Rect2i(0, 0, w, imgs[0].get_height()), Vector2i(0, 0))
	out.blit_rect(imgs[1], Rect2i(0, 0, w, imgs[1].get_height()), Vector2i(w, 0))
	out.save_png(a[1])
	print("parts ", kit.total(), " placed ", kit.placed_count())
	quit()
