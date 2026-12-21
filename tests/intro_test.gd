extends SceneTree
## The new game introduction, through the title screen as a player reaches it: plays once for a new Career and Sandbox,
## never on Continue, can be skipped at any stage, and leaves camera, HUD, lighting, sound and room as they were.
## Throwaway saves only (give the run its own APPDATA).
##   godot --headless --path . -s tests/intro_test.gd
var ok := true
var m: Node


func check(c: bool, what: String) -> void:
	print(("ok   " if c else "FAIL ") + what)
	ok = ok and c


func wait(s: float) -> void:
	await create_timer(s).timeout


func intro() -> CinematicIntro:
	return m.get_node_or_null("CinematicIntro") as CinematicIntro


## A fresh main scene at the title screen, then New game (or Continue) in `mode` with the title's own buttons.
func start(mode: String, fresh: bool) -> void:
	if m != null:
		m.free()
	paused = false
	KitDefs.selected = ""
	if root.has_meta("title_seen"):
		root.remove_meta("title_seen")
	m = load("res://scenes/main.tscn").instantiate()
	root.add_child(m)
	current_scene = m
	await wait(1.0)
	var title: TitleScreen = null
	for c in m.get_children():
		if c is TitleScreen:
			title = c
	title._pick(fresh)
	await process_frame
	var had := Profile.has_save(mode)
	(title.find_child("Mode_" + mode, true, false) as Button).pressed.emit()
	if fresh and had:
		title._confirm.find_children("*", "Button", true, false)[-1].pressed.emit()
	for i in 6000:
		if m.get("wf") != null and m.wf.box != null and m.get("hub") != null and not FrameBudget.loading:
			break
		await process_frame
	await process_frame
	await process_frame


func key(code: Key, pressed: bool) -> void:
	var e := InputEventKey.new()
	e.keycode = code
	e.physical_keycode = code
	e.pressed = pressed
	Input.parse_input_event(e)


func snapshot() -> Dictionary:
	var room: HobbyRoom = (m.bench_node as Workshop).room
	return {"money": m.economy.money, "followers": m.economy.followers, "owned": m.economy.owned.duplicate(),
		"models": m.col.models.size(), "wall": (room.get_node("RightWall") as Node3D).visible,
		"door": (room.placed["interior_door"] as Node3D).visible, "meshes": room.find_children("*", "MeshInstance3D", true, false).size()}


## Everything the introduction touched is back: checked after a completion and after every skip.
func restored(tag: String, before: Dictionary, lamp: float) -> void:
	for i in 4:
		await process_frame
	var room: HobbyRoom = (m.bench_node as Workshop).room
	var am := AudioManager.get_or_create(self)
	var music_db := AudioServer.get_bus_volume_db(AudioServer.get_bus_index("Music"))
	check(intro() == null and room.get_node_or_null("IntroHallway") == null and m.get_node_or_null("CinematicCamera") == null, tag + ": nothing temporary is left")
	check(m.rig.camera.current, tag + ": the gameplay camera is back")
	var view: Array = m.wf.home_view()
	await wait(0.2)
	check(m.hub.current == "" and m.rig.target.is_equal_approx(view[0]) and is_equal_approx(m.rig.distance, view[1]) and is_equal_approx(m.rig.pitch, Workbench.HOME[2]), tag + ": at the workbench in the default view")
	check(m._hud.visible and m.wf.process_mode != Node.PROCESS_MODE_DISABLED and m.hub.process_mode != Node.PROCESS_MODE_DISABLED, tag + ": controls and HUD returned")
	check(is_equal_approx((m.bench_node as Workshop).lamp_spot.light_energy, lamp) and lamp > 0.0, tag + ": desk lamp as before (%.2f)" % lamp)
	check(absf(music_db - linear_to_db(maxf(float(am.settings["music"]), 0.0001))) < 0.1, tag + ": music volume as set")
	var now := snapshot()
	check(now == before, tag + ": room, money and unlocks unchanged %s" % ("" if now == before else str(now)))


func _initialize() -> void:
	_run()


func _run() -> void:
	await process_frame
	Profile.mode = Profile.CAREER
	for mode in [Profile.CAREER, Profile.SANDBOX]:
		await start(mode, true)
		var c := intro()
		check(c != null and c.playing, mode + ": a new game plays the introduction")
		if c == null:
			continue
		check(m.get_children().filter(func(n): return n is CinematicIntro).size() == 1, mode + ": only one")
		check(not m._hud.visible and m.wf.process_mode == Node.PROCESS_MODE_DISABLED and c.camera.current, mode + ": HUD hidden, play paused, own camera")
		var sub := c.find_child("Subtitle", true, false) as Label
		check(sub.text == ("Your workshop. Your rules." if mode == Profile.SANDBOX else "Every masterpiece starts with a single piece."), mode + ": subtitle '%s'" % sub.text)
		var lamp: float = c._lamp_energy
		# the state underneath, seen with the temporary swaps reversed by finish()
		var t0 := Time.get_ticks_msec()
		var finished := [0]
		c.finished.connect(func(): finished[0] += 1)
		var last := Vector3.ZERO
		var jump := 0.0
		while intro() != null and Time.get_ticks_msec() - t0 < 30000:
			var at := c.camera.global_position * Workbench.KIT_SCALE
			if last != Vector3.ZERO:
				jump = maxf(jump, at.distance_to(last))
			last = at
			await process_frame
		var secs := (Time.get_ticks_msec() - t0) / 1000.0
		check(finished[0] == 1 and secs > 10.0 and secs < 16.0, mode + ": plays to the end (%.1f s)" % secs)
		check(jump < 30.0, mode + ": no jumps in the walk (largest step %.1f cm)" % jump)
		var before := snapshot()
		await restored(mode + " completed", before, lamp)

		# replay from the pause menu, skipped at each stage: walk up, door, entering, title, approach, sitting down
		for stage in [0.5, 2.8, 4.9, 6.8, 9.0, 11.2]:
			m._pause.open_menu()
			await process_frame
			var b: Button = null
			for n in m._pause.find_children("*", "Button", true, false):
				if (n as Button).text == "Replay introduction":
					b = n
			b.pressed.emit()
			await process_frame
			c = intro()
			if c == null:
				check(false, "replay at %.1f" % stage)
				continue
			c.t = stage
			await process_frame
			key(KEY_ESCAPE, true)
			await process_frame
			key(KEY_ESCAPE, false)
			await process_frame
			check(not m._pause.open and not paused, "%s skip at %.1f s: no pause menu opened by the Escape" % [mode, stage])
			await restored("%s skip at %.1f s" % [mode, stage], before, lamp)

		m.play_intro()
		await process_frame
		key(KEY_SPACE, true)
		await wait(0.35)
		check(intro() != null, mode + ": a short Space press does not skip")
		await wait(0.9)
		check(intro() == null, mode + ": holding Space skips")
		key(KEY_SPACE, false)
		await restored(mode + " held Space", before, lamp)

		m.economy.save()
		await start(mode, false)
		check(intro() == null and m.hub.current == "room", mode + ": Continue goes straight to the room")
		KitDefs.selected = "rhino" if mode == Profile.SANDBOX else "wolf"
		m.queue_free()
		await process_frame
		m = load("res://scenes/main.tscn").instantiate()
		root.add_child(m)
		current_scene = m
		await wait(3.0)
		check(intro() == null, mode + ": opening a kit does not replay it")

	await start(Profile.CAREER, true)
	check(intro() != null, "a second New Game plays it again")
	if intro() != null:
		intro().finish()
	Profile.mode = Profile.CAREER
	print("INTRO " + ("PASS" if ok else "FAIL"))
	quit(0 if ok else 1)
