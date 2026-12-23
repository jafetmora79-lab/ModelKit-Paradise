extends SceneTree
## Shop pictures (assets/ui/kit_stage/<kit>.jpg, 768x384) for kits that came without one: the finished model on a neon stage.
## With "cut" also a see-through picture of the model alone, 1320x900, for the big card on the computer's desktop.
##   godot --path . --rendering-method gl_compatibility --resolution 640x480 -s tools/kit_stage/render_kit_stage.gd -- <out dir> [id,id] [cut]
const STAGES := {                    # neon colour, turn of the model in degrees, share of the height it fills
	"chibi_eclipse": [Color(0.70, 0.36, 1.0), 205.0, 0.80], "chibi_phantom": [Color(1.0, 0.68, 0.22), 205.0, 0.80],
	"azure_emperor": [Color(0.22, 0.60, 1.0), -32.0, 0.74], "seraph": [Color(1.0, 0.80, 0.40), 202.0, 0.86],
	"ronin": [Color(0.30, 0.48, 1.0), 205.0, 0.86], "reaper": [Color(0.62, 0.30, 1.0), 202.0, 0.86], "eclipse": [Color(0.70, 0.36, 1.0), 205.0, 0.86]}


func _initialize() -> void:
	await process_frame
	var args := OS.get_cmdline_user_args()
	var ids: Array = Array(args[1].split(",")) if args.size() > 1 else STAGES.keys()
	for id in ids:
		var s: Array = STAGES[id]
		var model := await _model(id, s[1], Vector2i(1536, 768), s[2])
		var vp := SubViewport.new()
		vp.size = Vector2i(1536, 768)
		vp.render_target_update_mode = SubViewport.UPDATE_ALWAYS
		vp.msaa_2d = Viewport.MSAA_4X
		root.add_child(vp)
		var back := Control.new()
		back.size = vp.size
		vp.add_child(back)
		back.draw.connect(_stage.bind(back, s[0]))
		var pic := Sprite2D.new()
		pic.centered = false
		pic.texture = ImageTexture.create_from_image(model)
		vp.add_child(pic)
		for i in 4:
			await process_frame
		await RenderingServer.frame_post_draw
		var img := vp.get_texture().get_image()
		img.resize(768, 384, Image.INTERPOLATE_LANCZOS)
		img.convert(Image.FORMAT_RGB8)
		img.save_jpg("%s/%s.jpg" % [args[0], id], 0.92)
		vp.queue_free()
		if args.has("cut"):
			(await _model(id, s[1], Vector2i(1320, 900), 0.86)).save_webp("%s/%s_cut.webp" % [args[0], id], true, 0.92)
		print("DONE ", id)
	quit()


func _stage(c: Control, col: Color) -> void:
	var w := c.size.x
	var h := c.size.y
	var floor_y := h * 0.745
	var mid := Vector2(w * 0.5, h * 0.5)
	c.draw_rect(Rect2(0, 0, w, h), Color(col.r * 0.10, col.g * 0.10, col.b * 0.12))
	for i in 60:                                                   # haze behind the ring
		c.draw_circle(mid, h * 0.95 * (1.0 - i / 60.0), Color(col, 0.011))
	for r in [[0.430, 3.0, 0.9], [0.430, 12.0, 0.28], [0.430, 26.0, 0.12]]:
		c.draw_arc(mid, h * r[0], 0, TAU, 160, Color(col.lightened(0.6), r[2]), r[1], true)
	for i in 120:
		var d := Vector2.from_angle(TAU * i / 120.0)
		c.draw_line(mid + d * h * 0.450, mid + d * h * 0.468, Color(col, 0.55), 3.0, true)
	for side in [-1.0, 1.0]:                                       # leaning light tubes
		for t in [[0.445, 0.325, 9.0], [0.485, 0.375, 3.0]]:
			var a := Vector2(w * (0.5 + side * t[0]), -10)
			var b := Vector2(w * (0.5 + side * t[1]), floor_y)
			c.draw_line(a, b, Color(col, 0.16), t[2] * 5.0, true)
			c.draw_line(a, b, Color(col, 0.35), t[2] * 2.2, true)
			c.draw_line(a, b, col.lightened(0.7), t[2], true)
	c.draw_rect(Rect2(0, floor_y, w, h - floor_y), Color(0.012, 0.012, 0.022))
	c.draw_rect(Rect2(0, floor_y, w, 3), Color(col, 0.35))
	for e in [[0.41, 0.115, 7.0], [0.385, 0.100, 3.0], [0.34, 0.085, 2.0]]:       # rings on the floor
		var pts := PackedVector2Array()
		for i in 161:
			var k := TAU * i / 160.0
			pts.append(Vector2(w * 0.5 + cos(k) * w * e[0], h * 0.835 + sin(k) * h * e[1]))
		c.draw_polyline(pts, Color(col, 0.25), e[2] * 3.0, true)
		c.draw_polyline(pts, col.lightened(0.45), e[2], true)


func _model(id: String, turn: float, size: Vector2i, fill: float) -> Image:
	var vp := SubViewport.new()
	vp.size = size
	vp.own_world_3d = true
	vp.transparent_bg = true
	vp.msaa_3d = Viewport.MSAA_4X
	vp.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	root.add_child(vp)
	var env := Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = Color(0, 0, 0, 0)
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color(0.75, 0.78, 0.9)
	env.ambient_light_energy = 0.75
	for l in [[Vector3(-38, 35, 0), 1.25, Color.WHITE], [Vector3(-15, -145, 0), 0.9, (STAGES[id][0] as Color).lightened(0.4)]]:
		var sun := DirectionalLight3D.new()
		sun.rotation_degrees = l[0]
		sun.light_energy = l[1]
		sun.light_color = l[2]
		vp.add_child(sun)
	var spin := Node3D.new()
	spin.rotation_degrees.y = turn
	vp.add_child(spin)
	var m := ModelView.build({"kit": id, "colors": {}})
	spin.add_child(m)
	var cam := Camera3D.new()
	cam.projection = Camera3D.PROJECTION_PERSPECTIVE
	cam.environment = env
	cam.fov = 24.0
	vp.add_child(cam)
	var box := AABB()
	var first := true
	for mi in m.find_children("*", "MeshInstance3D", true, false):
		var a: AABB = mi.global_transform * mi.get_aabb()
		box = a if first else box.merge(a)
		first = false
	var aspect := float(size.x) / size.y
	var need := maxf(box.size.y / fill, maxf(box.size.x, box.size.z * 0.6) / (aspect * fill))
	var dist := need * 0.5 / tan(deg_to_rad(12.0)) + box.size.z * 0.5
	# the feet stand a little above the lower edge
	var aim := box.get_center() - Vector3.UP * (need * (0.5 - 0.075) - box.size.y * 0.5) * -1.0 if size.x > 1400 else box.get_center()
	cam.look_at_from_position(aim + Vector3(0, dist * 0.10, dist), aim)
	for i in 8:
		await process_frame
	await RenderingServer.frame_post_draw
	var img := vp.get_texture().get_image()
	vp.queue_free()
	return img
