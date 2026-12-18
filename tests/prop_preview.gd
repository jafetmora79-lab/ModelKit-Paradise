extends SceneTree
## Renders the nippers (open and closed) and the photo props to user://preview_*.png. Windowed run in an isolated copy:
##   godot --path <copy> --resolution 1000x600 -s tests/prop_preview.gd
func wait(s: float) -> void:
	await create_timer(s).timeout


func _initialize() -> void:
	_run()


func _scene(bg: Color) -> Array:
	var holder := Node3D.new()
	root.add_child(holder)
	var env := Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = bg
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color(0.75, 0.77, 0.8)
	env.ambient_light_energy = 0.55
	env.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	var we := WorldEnvironment.new()
	we.environment = env
	holder.add_child(we)
	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-50, 30, 0)
	sun.light_energy = 1.1
	sun.shadow_enabled = true
	holder.add_child(sun)
	var cam := Camera3D.new()
	holder.add_child(cam)
	cam.current = true
	return [holder, cam]


func _shot(path: String) -> void:
	await process_frame
	await process_frame
	await RenderingServer.frame_post_draw
	root.get_viewport().get_texture().get_image().save_png(path)


func _run() -> void:
	var kill := create_timer(60.0)
	kill.timeout.connect(func(): quit(1))
	var a := _scene(Color(0.16, 0.17, 0.2))
	var holder: Node3D = a[0]
	var cam: Camera3D = a[1]
	var kits := []
	for i in 3:
		var n := Nippers.new(String(Nippers.VARIANTS[i]))
		n.position = Vector3(float(i) * 2.2 - 2.2, 0, 1.7)
		holder.add_child(n)
		kits.append(n)
	var worst := 0.0
	for o in [0.0, 0.3, 0.62, 1.0]:
		for n in kits:
			n.opening = o
			for i in 2:
				var tip: Vector3 = n._halves[i].transform * (n._legs[i].transform * Vector3(0, 0, n._len0[i]))
				worst = maxf(worst, tip.distance_to(n._apex))
	print("NIPPER spring hinge mismatch (worst, game units): ", worst)
	for n in kits:
		n.opening = 1.0
	cam.position = Vector3(0, 7.5, 5.0)
	cam.look_at_from_position(Vector3(0, 6.5, 1.4), Vector3(0, 0, 0.1))
	await _shot("user://preview_nippers_open.png")
	for n in kits:
		n.opening = 0.0
	await _shot("user://preview_nippers.png")
	holder.queue_free()
	await process_frame
	var b := _scene(Color(0.72, 0.74, 0.78))
	holder = b[0]
	cam = b[1]
	var floor_mi := MeshInstance3D.new()
	var q := QuadMesh.new()
	q.size = Vector2(200, 80)
	floor_mi.mesh = q
	floor_mi.rotation_degrees.x = -90
	var fm := StandardMaterial3D.new()
	fm.albedo_color = Color(0.85, 0.85, 0.84)
	floor_mi.material_override = fm
	holder.add_child(floor_mi)
	var x := -36.0
	var z := 5.0
	var k := 0
	for name in PhotoSet.PROPS:
		var p := PhotoSet.build_prop(String(name))
		p.position = Vector3(x + float(k % 6) * 13.0, 0, z - float(k / 6) * 16.0)
		holder.add_child(p)
		k += 1
	cam.look_at_from_position(Vector3(0, 44, 38), Vector3(0, 3, -2))
	await _shot("user://preview_props.png")
	quit()
