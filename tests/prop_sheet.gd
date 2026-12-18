extends SceneTree
## Windowed, isolated copy only: all photo props in a row, one screenshot to user://props_sheet.png.
func _initialize() -> void:
	var world := Node3D.new()
	root.add_child(world)
	var env := Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = Color(0.78, 0.8, 0.84)
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color(0.9, 0.92, 1.0)
	env.ambient_light_energy = 0.55
	var we := WorldEnvironment.new()
	we.environment = env
	world.add_child(we)
	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-50, -35, 0)
	sun.shadow_enabled = true
	world.add_child(sun)
	var x := 0.0
	for n in PhotoSet.PROPS:
		var p := PhotoSet.build_prop(n)
		p.scale *= float(PhotoSet.PROP_BASE.get(n, 1.0))
		world.add_child(p)
		p.position = Vector3(x, 0, 0)
		x += 9.0 if (n != "Barrier" and n != "Sandbags") else 11.0
	var cam := Camera3D.new()
	world.add_child(cam)
	cam.look_at_from_position(Vector3(x * 0.5 - 3, 22, 38), Vector3(x * 0.5 - 3, 2, 0))
	cam.fov = 38
	root.size = Vector2i(1600, 560)
	for i in 8:
		await process_frame
	root.get_texture().get_image().save_png("user://props_sheet.png")
	quit()
