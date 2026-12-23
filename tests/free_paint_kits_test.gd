extends SceneTree
## Free paint opens, fills, takes the brush and saves on the kits named (needs a window; a dozen kits a minute):
##   godot --path . --rendering-method gl_compatibility --resolution 1280x720 -s tests/free_paint_kits_test.gd -- picture_folder kit [kit ...]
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
	create_timer(100.0, true, false, true).timeout.connect(func():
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
	var st: StationPaint = hub._stations["paint"]
	fp = st.free
	fp.driven = true
	for kit in OS.get_cmdline_user_args().slice(1):
		var rec := hub.col.add_model(kit, "prepainted", "storage")
		hub.go("paint", rec["uid"])
		await wait(0.9)
		var t := Time.get_ticks_msec()
		st.start_free()
		var t1 := Time.get_ticks_msec() - t
		while not fp.canvas.ready_to_paint:
			await process_frame
		var t2 := Time.get_ticks_msec() - t
		await wait(0.7)
		var all: Array = fp.names()
		fp.ink = Color("c8201c"); fp.fill(all); await settle()
		fp.ink = Color("f2f2ee"); fp.fill(all.filter(func(n): return n.hash() % 3 == 0)); await settle()
		fp.ink = Color("15161a"); fp.fill(all.filter(func(n): return n.hash() % 3 == 1)); await settle()
		# the piece nearest the middle gets a fade and stripes
		var part := String(fp.ray(Vector2(500, 330)).get("part", ""))
		for y in range(200, 460, 20):
			for x in range(420, 600, 20):
				if part == "": part = String(fp.ray(Vector2(x, y)).get("part", ""))
		fp.choose(part)
		var p := spot(part)
		var was := covered(part)
		fp.strip([part]); await settle()
		fp.tool_id = "brush"; fp.size = 0.3; fp.ink = Color("f6c01c")
		var steps: int = fp.canvas.history.size()
		await drag([p + Vector2(-60, 0), p + Vector2(60, 4)], 5)
		check(fp.canvas.history.size() == steps + 1, "%s: opened %d / %d ms, %d parts, %s takes the brush" % [kit, t1, t2, all.size(), part])
		fp._mouse = Vector2(3, 3)
		await shot("k_" + kit)
		t = Time.get_ticks_msec()
		st.leave_free()
		check(int(rec["art"].get("rev", 0)) > 0, "%s: saved in %d ms, %d KB, memory %d MB" % [kit, Time.get_ticks_msec() - t, FileAccess.get_file_as_bytes(ModelView.PaintArt._path(rec["art"]["file"], 1)).size() / 1024, OS.get_static_memory_usage() / 1048576])
	print("RESULT ", "PASS" if fails == 0 else "FAIL %d" % fails)
	quit(0 if fails == 0 else 1)
