extends SceneTree
## Diagnostic, windowed, isolated copy: each diorama alone (lit), from front, top and side, to user://envview/.
func _initialize() -> void:
	_run()


func _run() -> void:
	DirAccess.make_dir_recursive_absolute("user://envview")
	root.size = Vector2i(640, 400)
	var world := Node3D.new()
	root.add_child(world)
	var env := Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = Color(0.3, 0.3, 0.35)
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color(1, 1, 1)
	env.ambient_light_energy = 0.7
	var we := WorldEnvironment.new()
	we.environment = env
	world.add_child(we)
	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-55, 30, 0)
	world.add_child(sun)
	var cam := Camera3D.new()
	cam.fov = 40
	world.add_child(cam)
	for f in ["industrial_hangar", "desert_wasteland", "jurassic_valley", "frozen_frontier"]:
		var inst := (load("res://assets/photo_env/%s.glb" % f) as PackedScene).instantiate() as Node3D
		inst.scale = Vector3.ONE * 100.0
		world.add_child(inst)
		var bb := AABB()
		var first := true
		for mi in inst.find_children("*", "MeshInstance3D", true, false):
			var m := mi as MeshInstance3D
			var a: AABB = inst.transform * m.global_transform * m.get_aabb() if false else m.global_transform * m.get_aabb()
			bb = a if first else bb.merge(a)
			first = false
		print("VIEW ", f, " aabb ", bb)
		for v in [["front", Vector3(0, 40, -70), Vector3(0, 4, 0)], ["back", Vector3(0, 40, 70), Vector3(0, 4, 0)], ["low", Vector3(0, 14, 70), Vector3(0, 6, 0)]]:
			cam.look_at_from_position(v[1], v[2])
			for i in 4:
				await process_frame
			root.get_texture().get_image().save_png("user://envview/%s_%s.png" % [f, v[0]])
		inst.queue_free()
		await process_frame
	quit()
