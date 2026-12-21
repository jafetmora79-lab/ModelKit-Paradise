extends SceneTree
## Relaxed Mode: more forgiving snapping and hints, same kit. Isolated save folder only.
##   godot --headless --path . -s tests/relaxed_test.gd
var ok := true


func _initialize() -> void:
	_run()


func check(cond: bool, what: String) -> void:
	print(("ok   " if cond else "FAIL ") + what)
	ok = ok and cond


func _run() -> void:
	await process_frame
	root.set_meta("title_seen", true)
	Economy.new().reset_all()
	var was := Relaxed.on()
	for relaxed in [false, true]:
		Relaxed.set_on(relaxed)
		var def := KitDefs.get_def("wolf")
		var kit := Kit.new()
		kit.def = def
		root.add_child(kit)
		kit.setup(load(def["assembled"]), load(def["flat"]), Vector3(9, 0.2, 4))
		var name_: String = (kit.modules.filter(func(m): return m.name != "Body")[0] as Kit.Mod).part_names[0]
		var mi := kit.parts[name_] as MeshInstance3D
		mi.global_position += kit.target_center(name_) - kit.part_center(mi) + Vector3(Kit.SNAP_DISTANCE * 1.3, 0, 0)
		check(kit.try_snap(mi) == relaxed, "%s: a drop 30%% outside the normal reach %s" % ["relaxed" if relaxed else "standard", "snaps" if relaxed else "does not snap"])
		kit.free()
	KitDefs.selected = "wolf"
	var m: Node = load("res://scenes/main.tscn").instantiate()
	root.add_child(m)
	for i in 4000:
		if m.get("wf") != null and m.wf.box != null and m.hub != null and not FrameBudget.loading:
			break
		await process_frame
	check(m.wf._ghosts, "relaxed: hints start on")
	m._pause.open_menu()
	await process_frame
	var btn := m._pause.find_child("Relaxed", true, false) as Button
	check(btn != null and btn.text == "Relaxed Mode: ON", "toggle in the pause menu")
	btn.pressed.emit()
	check(not Relaxed.on() and btn.text == "Relaxed Mode: OFF", "and it switches off")
	Relaxed.set_on(was)
	print("RELAXED " + ("PASS" if ok else "FAIL"))
	quit(0 if ok else 1)
