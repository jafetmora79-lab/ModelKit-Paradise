extends SceneTree
## Renders a GLB to PNG(s) with the original texture. Dev tool for the kit pipeline previews.
##   xvfb-run -a -s "-screen 0 1280x720x24" godot --rendering-driver opengl3 --resolution 1280x720 --path . -s tools/glb_shot.gd -- file.glb out.png [yaw] [pitch] [tint]
## tint = 1: every mesh node gets its own flat colour (shows how the model is split). Missing textures fall back to albedo PNG next to it.
func _initialize() -> void:
	_run()


func _run() -> void:
	await process_frame
	var a := OS.get_cmdline_user_args()
	var path: String = a[0]
	var out: String = a[1]
	var yaw: float = float(a[2]) if a.size() > 2 else 0.6
	var pitch: float = float(a[3]) if a.size() > 3 else 0.5
	var tint: bool = a.size() > 4 and a[4] == "1"
	var doc := GLTFDocument.new()
	var st := GLTFState.new()
	var err := doc.append_from_file(path, st)
	if err != OK:
		push_error("cannot load " + path)
		quit(1)
		return
	var scene := doc.generate_scene(st)
	var vp := SubViewport.new()
	vp.size = Vector2i(1280, 720)
	vp.own_world_3d = true
	vp.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	vp.transparent_bg = false
	root.add_child(vp)
	vp.add_child(scene)
	var env := WorldEnvironment.new()
	env.environment = Environment.new()
	env.environment.background_mode = Environment.BG_COLOR
	env.environment.background_color = Color(0.93, 0.94, 0.96)
	env.environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.environment.ambient_light_color = Color(1, 1, 1)
	env.environment.ambient_light_energy = 0.55
	vp.add_child(env)
	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-50, 30, 0)
	sun.light_energy = 0.9
	vp.add_child(sun)
	var bb := AABB()
	var first := true
	var i := 0
	var stack := [scene]
	while not stack.is_empty():
		var n: Node = stack.pop_back()
		for c in n.get_children():
			stack.append(c)
		if n is MeshInstance3D:
			var mi := n as MeshInstance3D
			var b: AABB = mi.global_transform * mi.get_aabb()
			bb = b if first else bb.merge(b)
			first = false
			if tint:
				var m := StandardMaterial3D.new()
				m.albedo_color = Color.from_hsv(fmod(float(i) * 0.137, 1.0), 0.55, 0.95)
				m.roughness = 0.8
				mi.material_override = m
			i += 1
	var cam := Camera3D.new()
	vp.add_child(cam)
	var c := bb.get_center()
	var dist := bb.size.length() * 1.35
	cam.fov = 35
	cam.position = c + Vector3(sin(yaw) * cos(pitch), sin(pitch), cos(yaw) * cos(pitch)) * dist
	cam.look_at(c)
	await create_timer(0.3).timeout
	await process_frame
	await process_frame
	vp.get_texture().get_image().save_png(out)
	print("saved ", out, " meshes ", i)
	quit()
