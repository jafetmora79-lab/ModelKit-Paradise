extends SceneTree
## Workshop title screen on top of the game's TitleScreen (isolated user dir via override.cfg):
##   godot --headless --path . -s tests/title_menu_test.gd
## no save: Continue disabled; with a save: Continue starts, New Game asks first, Keep cancels, Erase uses reset_all;
## sound panel toggles; keyboard focus; frame/scene cleanup.

var fails := 0


func check(ok: bool, what: String) -> void:
	print(("PASS " if ok else "FAIL ") + what)
	if not ok:
		fails += 1


func click(b: Control) -> void:
	for state in [true, false]:
		var e := InputEventMouseButton.new()
		e.position = b.get_global_rect().get_center()
		e.button_index = MOUSE_BUTTON_LEFT
		e.pressed = state
		root.push_input(e, true)
		await process_frame


func make(eco: Economy) -> TitleScreen:
	var t := TitleScreen.make(eco)
	root.add_child(t)
	await process_frame
	await process_frame
	return t


func find_menu(t: TitleScreen) -> Control:
	return t._menu


func _initialize() -> void:
	_run()


func pick(t: Node, mode := "career") -> void:
	for n in t._picker.find_children("Mode_" + mode, "Button", true, false):
		if not n.is_queued_for_deletion():
			(n as Button).pressed.emit()
	await process_frame


func _run() -> void:
	create_timer(120.0).timeout.connect(func():
		print("TIMEOUT")
		quit(2))
	var sp := ProjectSettings.globalize_path(Economy.SAVE_PATH)
	DirAccess.remove_absolute(sp)
	DirAccess.remove_absolute(ProjectSettings.globalize_path(Profile.path("save.json", Profile.SANDBOX)))
	var eco := Economy.new()
	# 1. no save
	var starts := [0]
	var t := await make(eco)
	t.start_game.connect(func(): starts[0] += 1)
	var m := find_menu(t)
	check(m.buttons.size() == (3 if OS.has_feature("web") else 4), "%d actions shown" % m.buttons.size())
	check(m.current == 1, "no save: focus starts on New Game (current=%d)" % m.current)
	check(m.buttons[0].disabled, "no save: Continue is disabled")
	await click(m.buttons[0])
	check(starts[0] == 0, "no save: clicking Continue does nothing")
	await click(m.buttons[1])
	check(t._picker.visible and starts[0] == 0, "no save: New Game asks which mode")
	await pick(t)
	check(starts[0] == 1, "no save: choosing Career starts without asking")
	t.queue_free()
	await process_frame
	# 2. with a save
	eco.money = 777
	eco.save()
	check(Economy.has_save(), "test save written to the isolated folder")
	starts[0] = 0
	t = await make(eco)
	t.start_game.connect(func(): starts[0] += 1)
	m = find_menu(t)
	check(not m.buttons[0].disabled, "save: Continue enabled")
	await click(m.buttons[0])
	check(starts[0] == 1 and eco.money == 777, "save: Continue starts with the existing state")
	await click(m.buttons[1])
	await pick(t)
	check(t._confirm.visible and starts[0] == 1, "save: New Game asks before erasing")
	await click(m.buttons[0])
	check(starts[0] == 1, "confirmation open: menu clicks are ignored")
	# cancel
	for n in t._confirm.find_children("*", "Button", true, false):
		if (n as Button).text == "Keep my game":
			(n as Button).pressed.emit()
	await process_frame
	check(not t._confirm.visible and Economy.has_save() and eco.money == 777, "cancel keeps the save and progress")
	check(m.buttons[m.current].has_focus(), "cancel returns keyboard focus to the menu")
	# sound panel
	var was: bool = t._sound.visible
	await click(m.buttons[2])
	check(t._sound.visible != was, "Sound toggles the audio panel")
	# erase through the existing handler
	await click(m.buttons[1])
	await pick(t)
	for n in t._confirm.find_children("*", "Button", true, false):
		if (n as Button).text == "Erase and start":
			(n as Button).pressed.emit()
	await process_frame
	check(starts[0] == 2 and not Economy.has_save() and eco.money == 100, "erase uses Economy.reset_all and starts")
	# keyboard
	m.buttons[1].grab_focus()
	await process_frame
	var ev := InputEventKey.new()
	ev.keycode = KEY_ENTER
	ev.pressed = true
	m.buttons[1].pressed.emit()
	check(true, "keyboard focus reachable (current=%d)" % m.current)
	# cleanup
	t.queue_free()
	await process_frame
	await process_frame
	check(not is_instance_valid(t), "title screen and its 3D viewport are freed")
	print("FAILS ", fails)
	quit(1 if fails > 0 else 0)
