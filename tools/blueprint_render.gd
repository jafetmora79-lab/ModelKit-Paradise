extends SceneTree
## Batch renderer for kit review sheets (textured GLB, per-node offsets, orthographic or perspective).
##   xvfb-run -a godot --rendering-driver opengl3 --path . -s tools/blueprint_render.gd -- shots.json
## shots.json = [{"glb": path, "out": png, "target":[x,y,z], "dir":[x,y,z], "size": float, "ortho": true, "offsets": {node: [x,y,z]}, "hide": [node], "tint": false, "w": 900, "h": 680}]
func _initialize() -> void:
	_run()


func _run() -> void:
	await process_frame
	var shots: Array = JSON.parse_string(FileAccess.get_file_as_string(OS.get_cmdline_user_args()[0]))
	for s in shots:
		await _shot(s)
	quit()


func _shot(s: Dictionary) -> void:
	var doc := GLTFDocument.new()
	var st := GLTFState.new()
	if doc.append_from_file(String(s["glb"]), st) != OK:
		push_error("cannot load " + String(s["glb"]))
		return
	var scene := doc.generate_scene(st)
	var w := int(s.get("w", 900))
	var h := int(s.get("h", 680))
	var vp := SubViewport.new()
	vp.size = Vector2i(w, h)
	vp.own_world_3d = true
	vp.msaa_3d = Viewport.MSAA_4X
	vp.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	root.add_child(vp)
	vp.add_child(scene)
	var env := WorldEnvironment.new()
	env.environment = Environment.new()
	env.environment.background_mode = Environment.BG_COLOR
	env.environment.background_color = Color(0.93, 0.94, 0.96)
	env.environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.environment.ambient_light_color = Color(1, 1, 1)
	env.environment.ambient_light_energy = 0.6
	vp.add_child(env)
	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-45, 35, 0)
	sun.light_energy = 0.9
	vp.add_child(sun)
	var fill := DirectionalLight3D.new()
	fill.rotation_degrees = Vector3(-20, 215, 0)
	fill.light_energy = 0.35
	vp.add_child(fill)
	var offs: Dictionary = s.get("offsets", {})
	var hide: Array = s.get("hide", [])
	var i := 0
	var stack := [scene]
	while not stack.is_empty():
		var n: Node = stack.pop_back()
		for c in n.get_children():
			stack.append(c)
		if n is MeshInstance3D:
			var mi := n as MeshInstance3D
			var nm := String(mi.name)
			var key := nm if offs.has(nm) or hide.has(nm) else String(mi.get_parent().name)
			if hide.has(key):
				mi.visible = false
			if offs.has(key):
				var o: Array = offs[key]
				mi.position += Vector3(o[0], o[1], o[2])
			if bool(s.get("tint", false)):
				var m := StandardMaterial3D.new()
				m.albedo_color = Color.from_hsv(fmod(float(i) * 0.137, 1.0), 0.5, 0.95)
				m.roughness = 0.8
				mi.material_override = m
			i += 1
	var cam := Camera3D.new()
	vp.add_child(cam)
	var t: Array = s["target"]
	var d: Array = s["dir"]
	var tv := Vector3(t[0], t[1], t[2])
	var dv := Vector3(d[0], d[1], d[2]).normalized()
	if bool(s.get("ortho", true)):
		cam.projection = Camera3D.PROJECTION_ORTHOGONAL
		cam.size = float(s["size"])
	else:
		cam.fov = 35
	cam.near = 0.01
	cam.far = 50.0
	cam.position = tv + dv * 3.0
	cam.look_at(tv, Vector3.UP if absf(dv.y) < 0.95 else Vector3(0, 0, -1))
	await create_timer(0.25).timeout
	await process_frame
	await process_frame
	vp.get_texture().get_image().save_png(String(s["out"]))
	vp.queue_free()
