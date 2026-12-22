extends SceneTree
## Windowed: a flat 512 x 512 card drawn with the pick shader must read back as exactly its own texel on every pixel.
## (The booth finds what the brush touches this way; a wrong value leaves dots that can never be sprayed.)

func _initialize() -> void:
	_run()


func _run() -> void:
	var vp := SubViewport.new()
	vp.size = Vector2i(512, 512)
	vp.own_world_3d = true
	vp.world_3d = World3D.new()
	var env := Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = Color.BLACK
	vp.world_3d.environment = env
	vp.msaa_3d = Viewport.MSAA_DISABLED
	var cam := Camera3D.new()
	cam.projection = Camera3D.PROJECTION_ORTHOGONAL
	cam.size = 2.0
	cam.position = Vector3(0, 0, 2)
	vp.add_child(cam)
	var card := MeshInstance3D.new()
	var quad := QuadMesh.new()
	quad.size = Vector2(2, 2)
	card.mesh = quad
	var mat := ShaderMaterial.new()
	mat.shader = load("res://assets/shaders/paint_pick.gdshader")
	card.material_override = mat
	vp.add_child(card)
	root.add_child(vp)
	vp.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	for i in 4:
		await process_frame
	await RenderingServer.frame_post_draw
	var img := vp.get_texture().get_image()
	img.convert(Image.FORMAT_RGB8)
	var raw := img.get_data()
	var wrong := 0
	for y in 512:
		for x in 512:
			var i := (y * 512 + x) * 3
			var t := roundi((raw[i + 2] - 40) / 45.0)
			var u := raw[i] + 256 * (t & 1)
			var v := raw[i + 1] + 256 * ((t >> 1) & 1)
			if u != x or v != y:
				wrong += 1
	print("pick texels wrong: %d of %d" % [wrong, 512 * 512])
	print("FAILS %d" % (0 if wrong == 0 else 1))
	quit(0 if wrong == 0 else 1)
