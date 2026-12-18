extends SceneTree
## Windowed screenshots of one kit (isolated project copy only): the bench with the kit opened, then the finished model in the
## Factory pose and every preset pose, front and three-quarter.
## With an original GLB (res:// path, placed like the export: turned to face -z, scale, feet on the floor, centred) it also renders
## the original with the same camera, for a pixel comparison against the kit.
##   xvfb-run godot --path <copy> -s tests/bench_shot.gd -- <kit> <out dir> [<res://original.glb> <scale>]
func _wait(t: float) -> void:
	await create_timer(t, true).timeout


func _shot(out: String, name: String) -> void:
	await _wait(0.8)
	root.get_viewport().get_texture().get_image().save_png("%s/%s.png" % [out, name])
	print("shot ", name)


func _initialize() -> void:
	_run()


func _run() -> void:
	var args := OS.get_cmdline_user_args()
	var kit: String = args[0]
	var out: String = args[1]
	root.set_meta("title_seen", true)
	KitDefs.selected = kit
	DirAccess.remove_absolute(ProjectSettings.globalize_path("user://build_%s.json" % kit))
	var main: Node = load("res://scenes/main.tscn").instantiate()
	root.add_child(main)
	await _wait(3.0)
	await _shot(out, "%s_bench" % kit)
	main.queue_free()
	await _wait(0.3)
	# the finished model, posed
	var stage := Node3D.new()
	root.add_child(stage)
	var env := WorldEnvironment.new()
	env.environment = Environment.new()
	env.environment.background_mode = Environment.BG_COLOR
	env.environment.background_color = Color(0.3, 0.31, 0.33)
	env.environment.ambient_light_color = Color(0.55, 0.55, 0.6)
	env.environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	stage.add_child(env)
	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-40, 150, 0)
	stage.add_child(sun)
	var model := ModelView.build({"kit": kit, "colors": {}, "stickers": false})
	stage.add_child(model)
	var cam := Camera3D.new()
	stage.add_child(cam)
	cam.current = true
	var h: float = (model.get_meta("box") as AABB).size.y
	for pre in Articulation.PRESETS:
		ModelView.set_pose(model, Articulation.preset(kit, pre))
		for v in [["front", Vector3(0, 0.55, -1.0)], ["34", Vector3(0.8, 0.55, -0.8)]]:
			cam.position = Vector3(0, h * 0.5, 0) + (v[1] as Vector3).normalized() * h * 1.6
			cam.look_at(Vector3(0, h * 0.5, 0))
			await _shot(out, "%s_pose_%s_%s" % [kit, String(pre).to_lower(), v[0]])
	if args.size() > 3:
		ModelView.set_pose(model, {})
		var orig := (load(args[2]) as PackedScene).instantiate() as Node3D
		orig.rotation.y = PI
		orig.scale = Vector3.ONE * float(args[3])
		stage.add_child(orig)
		var bb := AABB()
		var first := true
		for n in orig.find_children("*", "MeshInstance3D", true, false):
			var a: AABB = (n as MeshInstance3D).global_transform * (n as MeshInstance3D).get_aabb()
			bb = a if first else bb.merge(a)
			first = false
		orig.position = Vector3(-bb.get_center().x, -bb.position.y, -bb.get_center().z)
		for v in [["front", Vector3(0, 0.55, -1.0)], ["34", Vector3(0.8, 0.55, -0.8)], ["back", Vector3(0, 0.3, 1.0)]]:
			cam.position = Vector3(0, h * 0.5, 0) + (v[1] as Vector3).normalized() * h * 0.9
			cam.look_at(Vector3(0, h * 0.5, 0))
			orig.visible = false
			model.visible = true
			await _shot(out, "%s_cmp_kit_%s" % [kit, v[0]])
			orig.visible = true
			model.visible = false
			await _shot(out, "%s_cmp_orig_%s" % [kit, v[0]])
	quit()
