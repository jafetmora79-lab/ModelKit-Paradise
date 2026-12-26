extends SceneTree
## Close-ups of pins pulled out of their holes, with the game's own kit materials (needs a window):
##   godot --path . --rendering-method gl_compatibility --resolution 640x480 -s tests/joint_shots.gd -- <out dir> <kit> [every nth joint]


func _initialize() -> void:
	await process_frame
	var a := OS.get_cmdline_user_args()
	var nth := int(a[2]) if a.size() > 2 else 6
	var def := KitDefs.get_def(a[1])
	var kit := Kit.new()
	kit.def = def
	kit.marker_data = JSON.parse_string(def["markers"])
	root.add_child(kit)
	kit.setup(load(def["assembled"]), load(def["flat"]), Vector3(9, 0.2, 4))
	var env := WorldEnvironment.new()
	env.environment = Environment.new()
	env.environment.background_mode = Environment.BG_COLOR
	env.environment.background_color = Color(0.62, 0.68, 0.72)
	env.environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.environment.ambient_light_color = Color.WHITE
	env.environment.ambient_light_energy = 0.7
	root.add_child(env)
	var cam := Camera3D.new()
	cam.fov = 35
	root.add_child(cam)
	cam.current = true
	var sun := DirectionalLight3D.new()
	cam.add_child(sun)
	sun.rotation = Vector3(-0.5, 0.5, 0)
	for n in root.find_children("*", "VisualInstance3D", true, false):
		n.visible = n is Light3D
	var i := -1
	for d in kit.marker_data:
		if not d.get("geometry", false):
			continue
		i += 1
		if i % nth != 0:
			continue
		var pa := kit.parts[String(d["a"])] as MeshInstance3D
		var pb := kit.parts[String(d["b"])] as MeshInstance3D
		var dir := Vector3(d["d"][0], d["d"][2], -d["d"][1]).normalized()
		var p := Vector3(d["p"][0], d["p"][2], -d["p"][1])
		var side := dir.cross(Vector3.UP if absf(dir.y) < 0.9 else Vector3.RIGHT).normalized()
		for half in 2:
			var shown := pa if half == 0 else pb
			pa.visible = shown == pa
			pb.visible = shown == pb
			shown.global_transform = kit.targets[String(d["a"] if half == 0 else d["b"])]
			var look := (dir if half == 0 else -dir)
			var reach := 2.6
			cam.global_position = p + (look + side * 0.55 + Vector3.UP * 0.3).normalized() * reach
			cam.look_at(p, Vector3.UP if absf(look.y) < 0.85 else side)
			cam.near = 0.02
			for f in 3:
				await process_frame
			root.get_viewport().get_texture().get_image().save_png("%s/%s_%02d_%d.png" % [a[0], a[1], i, half])
		pa.visible = false
		pb.visible = false
	print("DONE")
	quit()
