extends SceneTree
## Bench toolbar (Relaxed on, a stream running), pause menu and title mode picker must stay on screen at the common sizes.
## Screenshots when run with a window and a folder argument. Throwaway saves only.
##   godot --headless --path . -s tests/ui_fit_test.gd          (also checks 2560x1440 on a smaller monitor)
var ok := true
var shots := ""


func check(c: bool, what: String) -> void:
	print(("ok   " if c else "FAIL ") + what)
	ok = ok and c


func wait(s: float) -> void:
	await create_timer(s).timeout


func shot(name_: String) -> void:
	if shots == "" or DisplayServer.get_name() == "headless":
		return
	await RenderingServer.frame_post_draw
	root.get_texture().get_image().save_png("%s/%s_%dx%d.png" % [shots, name_, root.size.x, root.size.y])


## Every visible button (outside scroll lists) is wholly on screen and no two of them overlap.
func fits(under: Node, what: String) -> void:
	var screen := root.get_visible_rect()
	var list: Array = []
	for n in under.find_children("*", "BaseButton", true, false):
		var b := n as Control
		if not b.is_visible_in_tree():
			continue
		var p: Node = b.get_parent()
		while p != null and not p is ScrollContainer:
			p = p.get_parent()
		if p == null:
			list.append(b)
	var out: Array = list.filter(func(b): return not screen.grow(1.0).encloses(b.get_global_rect()))
	var over: Array = []
	for i in list.size():
		for j in range(i + 1, list.size()):
			var r: Rect2 = list[i].get_global_rect().intersection(list[j].get_global_rect())
			if r.size.x > 3.0 and r.size.y > 3.0 and not list[i].is_ancestor_of(list[j]) and not list[j].is_ancestor_of(list[i]):
				over.append([list[i].get("text"), list[j].get("text")])
	check(out.is_empty(), "%s: %d buttons on screen %s" % [what, list.size(), str(out.map(func(b): return [b.get("text"), b.get_global_rect()]).slice(0, 3))])
	check(over.is_empty(), "%s: no buttons overlap %s" % [what, str(over.slice(0, 3))])


func _initialize() -> void:
	_run()


func _run() -> void:
	await process_frame
	var args := OS.get_cmdline_user_args()
	shots = args[0] if args.size() > 0 else ""
	var was := Relaxed.on()
	Economy.new().reset_all()
	var headless := DisplayServer.get_name() == "headless"
	var sizes: Array = [Vector2i(1280, 720), Vector2i(1366, 768), Vector2i(1600, 900), Vector2i(1920, 1080), Vector2i(2560, 1440)]
	if not headless:
		var area := DisplayServer.screen_get_size()
		sizes = sizes.filter(func(s): return s.x <= area.x and s.y <= area.y)

	# title and mode picker
	var m: Node = load("res://scenes/main.tscn").instantiate()
	root.add_child(m)
	await wait(2.0)
	var title: TitleScreen = null
	for c in m.get_children():
		if c is TitleScreen:
			title = c
	for s in sizes:
		root.size = s
		await wait(0.4)
		fits(title, "%s title" % str(s))
		await shot("title")
		title._pick(true)
		await wait(0.4)
		fits(title._picker, "%s mode picker" % str(s))     # a modal card over the menu
		await shot("picker")
		title._close_picker()
	m.free()

	root.set_meta("title_seen", true)
	Relaxed.set_on(false)
	KitDefs.selected = "wolf"
	m = load("res://scenes/main.tscn").instantiate()
	root.add_child(m)
	for i in 6000:
		if m.get("wf") != null and m.wf.box != null and m.hub != null and not FrameBudget.loading:
			break
		await process_frame
	await wait(1.0)
	m.wf.choose_finish("prepainted")
	for relaxed in [false, true]:
		Relaxed.set_on(relaxed)
		m.wf.stream_start()
		for s in sizes:
			root.size = s
			await wait(0.5)
			var tag := "%s bench%s" % [str(s), " relaxed" if relaxed else ""]
			fits(m.wf._hud, tag + " toolbar")
			if not relaxed:
				fits(m._stream_hud, tag + " stream panel")
			await shot("bench_relaxed" if relaxed else "bench")
			m._pause.open_menu()
			await wait(0.4)
			fits(m._pause, tag + " pause menu")
			await shot("pause_relaxed" if relaxed else "pause")
			m._pause.close()
			await wait(0.2)
		m.stream.end()
		var summary: Node = m._stream_hud.get_node_or_null("StreamSummary")
		if summary != null:
			summary.queue_free()
	Relaxed.set_on(was)
	paused = false
	print("UI FIT " + ("PASS" if ok else "FAIL"))
	quit(0 if ok else 1)
