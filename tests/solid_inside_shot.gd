extends SceneTree
## Before/after of SolidInside on lion parts: left = old material, right = new. Saves user://solid_inside.png
const PART := 12
const YAW := 0.9
func _init() -> void:
	var tex: Texture2D = load("res://assets/kits/lion/lion_albedo.png")
	var inst: Node = (load("res://assets/kits/lion/lion_parts_flat.glb") as PackedScene).instantiate()
	var meshes: Array = []
	var st: Array = [inst]
	while not st.is_empty():
		var n: Node = st.pop_back()
		if n is MeshInstance3D: meshes.append(n)
		st.append_array(n.get_children())
	# parts with the most boundary edges
	var scored: Array = []
	for mi in meshes:
		var capped := SolidInside.cap_mesh(mi.mesh)
		var cap_tris := 0
		for s in capped.get_surface_count():
			var c: PackedColorArray = capped.surface_get_arrays(s)[Mesh.ARRAY_COLOR]
			for col in c:
				if col.a < 0.5: cap_tris += 1
		scored.append([cap_tris, mi])
	scored.sort_custom(func(a, b): return a[0] > b[0])
	print("SHOT parts ", meshes.size(), " top caps ", scored[0][0], " ", scored[1][0])
	var vps: Array = []
	for side in 2:
		var w := SubViewportContainer.new()
		w.position = Vector2(side * 700, 0)
		root.add_child(w)
		var vp := SubViewport.new()
		vp.size = Vector2i(700, 700)
		vps.append(vp)
		vp.own_world_3d = true
		w.add_child(vp)
		var env := WorldEnvironment.new()
		var e := Environment.new()
		e.background_mode = Environment.BG_COLOR
		e.background_color = Color(0.2, 0.22, 0.26)
		e.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
		e.ambient_light_color = Color(0.8, 0.8, 0.85)
		env.environment = e
		vp.add_child(env)
		var sun := DirectionalLight3D.new()
		sun.rotation_degrees = Vector3(-45, 30, 0)
		vp.add_child(sun)
		var mat: Material
		if side == 0:
			var sm := StandardMaterial3D.new()
			sm.albedo_texture = tex
			sm.cull_mode = BaseMaterial3D.CULL_DISABLED
			mat = sm
		else:
			mat = SolidInside.make_material(tex)
		var src: MeshInstance3D = scored[PART][1]
		var mi := MeshInstance3D.new()
		mi.mesh = SolidInside.cap_mesh(src.mesh) if side == 1 else src.mesh
		mi.material_override = mat
		vp.add_child(mi)
		var b: AABB = src.mesh.get_aabb()
		mi.position = -b.get_center()
		var cam := Camera3D.new()
		vp.add_child(cam)
		var d: float = b.size.length() * 0.9
		cam.near = d * 0.01
		cam.look_at_from_position(Vector3(d * sin(YAW), d * 0.4, d * cos(YAW)), Vector3.ZERO)
	for i in 6:
		await process_frame
	vps[0].get_texture().get_image().save_png("C:/Users/Themo/AppData/Local/Temp/claude/s/240214060259/scratchpad/si_a.png")
	vps[1].get_texture().get_image().save_png("C:/Users/Themo/AppData/Local/Temp/claude/s/240214060259/scratchpad/si_b.png")
	quit()
