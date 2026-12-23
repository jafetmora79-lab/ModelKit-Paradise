extends SceneTree
## Free paint at the booth, driven through the real mouse handling (needs a window: the paint lives on the graphics card):
##   godot --path . --rendering-method gl_compatibility --resolution 1280x720 -s tests/free_paint_test.gd [-- picture_folder]
var fails := 0
var m: Node
var fp
var shots := ""


func check(c: bool, what: String) -> void:
	print(("PASS  " if c else "FAIL  ") + what)
	fails += 0 if c else 1


func wait(s: float) -> void:
	await create_timer(s).timeout


func shot(name: String) -> void:
	if shots == "":
		return
	await process_frame
	await RenderingServer.frame_post_draw
	root.get_texture().get_image().save_png(shots.path_join(name + ".png"))


func button(pos: Vector2, down: bool, shift := false) -> void:
	var e := InputEventMouseButton.new()
	e.button_index = MOUSE_BUTTON_LEFT
	e.pressed = down
	e.position = pos
	e.shift_pressed = shift
	fp.handle(e)


func drag(points: Array, steps := 8) -> void:
	button(points[0], true)
	for i in range(1, points.size()):
		for s in steps:
			var e := InputEventMouseMotion.new()
			e.position = (points[i - 1] as Vector2).lerp(points[i], (s + 1.0) / steps)
			e.button_mask = MOUSE_BUTTON_MASK_LEFT
			fp.handle(e)
			await process_frame
	button(points[-1], false)
	await settle()


func settle() -> void:
	for i in 5:
		await process_frame


## A screen spot well inside the visible area of a part.
func spot(part: String) -> Vector2:
	var sum := Vector2.ZERO
	var hits := []
	for y in range(80, 700, 20):
		for x in range(20, 900, 20):
			if String(fp.ray(Vector2(x, y)).get("part", "")) == part:
				hits.append(Vector2(x, y))
				sum += Vector2(x, y)
	if hits.is_empty():
		return Vector2.INF
	var mid := sum / hits.size()
	hits.sort_custom(func(a, b): return a.distance_to(mid) < b.distance_to(mid))
	return hits[0]


func covered(part: String) -> int:
	fp.canvas.images()
	var d: PackedByteArray = (fp.canvas._mirror[fp.canvas.info[part]["page"]] as Image).get_data()
	var n := 0
	for i in range(3, d.size(), 16):
		if d[i] > 100:
			n += 1
	return n


func _initialize() -> void:
	create_timer(150.0, true, false, true).timeout.connect(func():
		print("FAIL  timeout")
		quit(1))
	var a := OS.get_cmdline_user_args()
	shots = a[0] if a.size() > 0 else ""
	await process_frame
	KitDefs.selected = "wolf"
	Profile.mode = Profile.CAREER
	root.set_meta("title_seen", true)
	m = load("res://scenes/main.tscn").instantiate()
	root.add_child(m)
	current_scene = m
	while m.get("wf") == null or m.hub == null or FrameBudget.loading:
		await process_frame
	await wait(1.0)
	var hub: StationHub = m.hub
	var rec := hub.col.add_model("wolf", "prepainted", "storage")
	hub.go("paint", rec["uid"])
	await wait(1.5)
	var st: StationPaint = hub._stations["paint"]
	fp = st.free
	st.start_free()
	fp.driven = true
	var t := Time.get_ticks_msec()
	while not fp.canvas.ready_to_paint:
		await process_frame
	print("opened in ", Time.get_ticks_msec() - t, " ms")
	await wait(0.8)
	await shot("1_open")
	# choose, then only that piece takes paint
	var part := "Pod_L" if spot("Pod_L") != Vector2.INF else "Pod_R"
	var p := spot(part)
	button(p, true)
	button(p, false)
	check(fp.part == part, "a click chooses the piece (%s)" % fp.part)
	fp.focus()
	await wait(0.8)
	p = spot(part)
	fp.tool_id = "brush"
	fp.size = 0.35
	t = Time.get_ticks_msec()
	await drag([p + Vector2(-160, 0), p + Vector2(160, 10)])
	var line := covered(part)
	check(line > 20, "the brush leaves paint (%d)" % line)
	check(fp.canvas.history.size() == 1, "one stroke is one step")
	fp.ink = Color("f6c01c")
	fp.tool_id = "air"
	fp.size = 0.6
	await drag([p + Vector2(-90, 28), p + Vector2(60, 30), p + Vector2(-90, 30)], 20)
	var with_air := covered(part)
	check(with_air > line, "the airbrush adds paint (%d)" % with_air)
	fp.ink = Color("1c4fc0")
	fp.tool_id = "brush"
	fp.size = 0.02
	for i in 5:
		await drag([p + Vector2(-50, -30 - i * 9), p + Vector2(50, -30 - i * 9)])
	await shot("2_strokes")
	fp.tool_id = "erase"
	fp.size = 0.25
	var before := covered(part)
	await drag([p + Vector2(0, -40), p + Vector2(0, 70)])
	check(covered(part) < before, "the eraser takes paint off (%d -> %d)" % [before, covered(part)])
	await shot("3_erased")
	fp.undo()
	await settle()
	check(covered(part) == before, "undo brings it back")
	fp.redo()
	await settle()
	check(covered(part) < before, "redo erases it again")
	# the live layer on the card is the same as the copy after undo / redo
	var live: Image = fp.canvas.textures()[0].get_image()
	live.convert(Image.FORMAT_RGBA8)
	check(live.get_data() == (fp.canvas._mirror[0] as Image).get_data(), "the picture and its copy agree")
	var leg := spot("Leg_Hind_R_Hip")
	await drag([leg, p, leg])
	check(fp.part == part, "a drag that starts on another piece keeps the chosen one")
	fp.home_view()
	await wait(0.8)
	fp.ink = Color("c8201c")
	var other := "Pod_R" if part == "Pod_L" else "Pod_L"
	var bare := covered(other)
	fp.fill([part])
	await settle()
	check(covered(part) > 1000 and covered(other) == bare, "painting one pod leaves the other bare")
	fp.fill(fp.names())
	await settle()
	await shot("4_all_red")
	hub._folded = true
	hub.refresh_panel()
	for v in [["5_side", 0.9, 0.0], ["6_under", 0.0, 1.2]]:
		fp.turn(v[1], v[2])
		await wait(0.3)
		await shot(v[0])
	hub._folded = false
	fp.home_view()
	await wait(0.7)
	# pick the colour back
	fp.tool_id = "pick"
	button(spot("Body_Chest"), true)
	fp.choose("Leg_Front_L_Shoulder" if spot("Leg_Front_L_Shoulder") != Vector2.INF else "Leg_Front_R_Shoulder")
	fp.focus()
	await wait(0.8)
	check(fp.ink.is_equal_approx(Color("c8201c")), "the colour picker reads the paint (%s)" % fp.ink.to_html(false))
	await shot("8_close")
	var full := covered(part)
	fp.strip([part])
	await settle()
	check(covered(part) < full, "a piece can be stripped")
	fp.undo()
	await settle()
	t = Time.get_ticks_msec()
	st.leave_free()
	print("saved and shown in ", Time.get_ticks_msec() - t, " ms")
	check(int(rec["art"]["rev"]) >= 1 and not fp.on, "saved on leaving")
	var size := FileAccess.get_file_as_bytes(ModelView.PaintArt._path(rec["art"]["file"], int(rec["art"]["rev"]))).size()
	check(size > 1000, "paint file %d KB" % (size / 1024))
	# all red but one piece in bare factory colours: orders and sponsors see it, as they see the shop's own paint
	var tones: Dictionary = ModelView.PaintArt.part_colours(rec)
	check(tones.values().count("red") >= 26, "%d of %d parts count as red" % [tones.values().count("red"), 27])
	var order := {"kit": "wolf", "grade": 0, "colour": "red", "topcoat": "", "photo": false, "base": false}
	check(Commissions.meets(hub.col, order, rec), "a red order is met by free paint")
	order["colour"] = "blue"
	check(not Commissions.meets(hub.col, order, rec), "a blue order is not")
	for pair in [["f2f2ee", "white"], ["15161a", "black"], ["9aa0a8", "grey"], ["1c4fc0", "blue"], ["f6c01c", "yellow"], ["e05a94", ""]]:
		check(PaintShop.nearest(Color(pair[0])) == pair[1], "colour %s counts as '%s'" % pair)
	await wait(0.5)
	await shot("7_saved")
	for c in hub._box.get_children():
		if (c as Control).get_combined_minimum_size().x > 290.0:
			print("wide: ", c, " ", (c as Control).get_combined_minimum_size().x, " ", c.get("text"))
	check(hub._side.get_global_rect().end.x <= 1280.0, "the booth panel fits (%s)" % hub._side.get_global_rect())
	st.start_free()
	while not fp.canvas.ready_to_paint:
		await process_frame
	await settle()
	check(covered("Pod_R") > 1000, "the paint is there when the booth opens again")
	hub.show_room()
	check(not fp.on and hub.rig.enabled, "leaving the booth closes free paint")
	await wait(0.5)
	print("RESULT ", "PASS" if fails == 0 else "FAIL %d" % fails)
	quit(0 if fails == 0 else 1)
