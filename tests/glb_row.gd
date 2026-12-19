extends SceneTree
## Diagnostic (windowed, isolated copy): loads GLBs from absolute paths given after -- and shows them in a row, front and back, to user://glb_row.png.
func _initialize() -> void:
	_run()


func _run() -> void:
	var paths := OS.get_cmdline_user_args()
	var world := Node3D.new()
	root.add_child(world)
	var env := Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = Color(0.82, 0.84, 0.88)
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color(1, 1, 1)
	env.ambient_light_energy = 0.7
	var we := WorldEnvironment.new()
	we.environment = env
	world.add_child(we)
	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-35, -25, 0)
	world.add_child(sun)
	var x := 0.0
	for p in paths:
		var doc := GLTFDocument.new()
		var st := GLTFState.new()
		if doc.append_from_file(p, st) != OK:
			print("GLB fail ", p)
			continue
		var n := doc.generate_scene(st) as Node3D
		world.add_child(n)
		n.position = Vector3(x, 0, 0)
		print("GLB ", p.get_file().substr(0, 30))
		for mi in n.find_children("*", "MeshInstance3D", true, false):
			var m := mi as MeshInstance3D
			var mat := m.get_active_material(0) as BaseMaterial3D
			if mat != null:
				print("  tex albedo ", mat.albedo_texture.get_size() if mat.albedo_texture else "none", " normal ", mat.normal_texture.get_size() if mat.normal_texture else "none", " orm ", mat.orm_texture.get_size() if mat.orm_texture else "none", " metal ", mat.metallic, " rough ", mat.roughness)
		x += 1.6
	var cam := Camera3D.new()
	world.add_child(cam)
	cam.fov = 30
	cam.look_at_from_position(Vector3(x * 0.5 - 0.8, 1.0, 9.5), Vector3(x * 0.5 - 0.8, 0.95, 0))
	root.size = Vector2i(1500, 520)
	for i in 10:
		await process_frame
	root.get_texture().get_image().save_png("user://glb_row.png")
	quit()
