extends SceneTree
## Cover render for the manual (needs a window / GPU, so not --headless):
##   godot --rendering-method gl_compatibility --path . -s tools/manuals/render_hero.gd -- <kit id> <out.png>
## The finished kit with its real texture, 3/4 view from its own left, transparent background, cropped to the model.


func _initialize() -> void:
	await process_frame
	_run()


func _run() -> void:
	var args := OS.get_cmdline_user_args()
	var id: String = args[0] if args.size() > 0 else "wolf"
	var out: String = args[1] if args.size() > 1 else "user://hero.png"
	var def := KitDefs.get_def(id)
	if def.get("workflow", false):
		KitPlan.make(def)
	var sv := SubViewport.new()
	sv.size = Vector2i(2400, 1100)
	sv.transparent_bg = true
	sv.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	sv.msaa_3d = Viewport.MSAA_4X
	root.add_child(sv)
	var kit := Kit.new()
	kit.def = def
	kit.marker_data = JSON.parse_string(def["markers"])
	sv.add_child(kit)
	kit.setup(load(def["assembled"]), load(def["flat"]), Vector3(9, 0.2, 4))
	for n in kit.get_children():
		if n is Node3D and not (n is MeshInstance3D and kit.parts.values().has(n)):
			(n as Node3D).visible = false          # reference blueprint, runners, tray, pads and their labels
	var bb := AABB()
	var first := true
	for k in kit.parts:
		var mi := kit.parts[k] as MeshInstance3D
		mi.visible = true
		mi.global_transform = kit.targets[k]
		mi.material_overlay = null
		for ch in mi.get_children():
			if ch is Node3D:
				(ch as Node3D).visible = false   # connector guide markers
		var b: AABB = (kit.targets[k] as Transform3D) * mi.get_aabb()
		bb = b if first else bb.merge(b)
		first = false
	var fwd := Vector3(1, 0, 0)
	var fs := String(KitDefs.pipeline_data(id).get("forward_in_game", "+x")) if id != "wolf" else "+x"
	match fs:
		"-z": fwd = Vector3(0, 0, -1)
		"+z": fwd = Vector3(0, 0, 1)
		"-x": fwd = Vector3(-1, 0, 0)
	var left := -fwd.cross(Vector3.UP)
	var a := deg_to_rad(float(args[2]) if args.size() > 2 else 58.0)
	var dir := (fwd * cos(a) + left * sin(a) + Vector3.UP * 0.30).normalized()
	var center := bb.get_center()
	var env := Environment.new()
	env.background_mode = Environment.BG_CLEAR_COLOR
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color(0.82, 0.86, 0.95)
	env.ambient_light_energy = 0.7
	var we := WorldEnvironment.new()
	we.environment = env
	sv.add_child(we)
	var sun := DirectionalLight3D.new()
	sun.light_energy = 1.15
	sun.look_at_from_position(center + Vector3(-3, 6, 4), center)
	sv.add_child(sun)
	var cam := Camera3D.new()
	cam.fov = 24.0
	cam.near = 0.5
	cam.far = 400.0
	sv.add_child(cam)
	var r := bb.size.length() * 0.5
	cam.look_at_from_position(center + dir * (r / sin(deg_to_rad(cam.fov) * 0.5) * 0.92), center)
	for i in 6:
		await RenderingServer.frame_post_draw
	var img := sv.get_texture().get_image()
	img.convert(Image.FORMAT_RGBA8)
	var used := img.get_used_rect()
	if used.size.x > 0:
		img = img.get_region(used.grow(12).intersection(Rect2i(Vector2i.ZERO, img.get_size())))
	img.save_png(out)
	print("HERO ", id, " ", img.get_size())
	quit()
