extends SceneTree
## The three loading scenarios in the real game: sealed box from storage, a purchase receipt, resuming a project.
## Needs a window and an isolated save folder (it deletes the Wolf and Ironcrest builds).
##   godot --path . --rendering-method gl_compatibility --resolution 1280x720 -s tests/bench_loading_test.gd
var ok := true


func _initialize() -> void:
	_run()


func check(cond: bool, what: String) -> void:
	print(("ok   " if cond else "FAIL ") + what)
	ok = ok and cond


func wait(s: float) -> void:
	await create_timer(s).timeout


func screens() -> Array:            # loading / receipt screens currently up
	var out := []
	for c in current_scene.get_children():
		if c is CanvasLayer and (c as CanvasLayer).layer == 90 and not c.is_queued_for_deletion():
			out.append(c.get_child(0))
	return out


func kind(s: Control) -> String:
	return (s.get_script() as Script).resource_path.get_file()


## Waits for the game to be ready; returns the loading screen that was shown on the way.
func loaded() -> Dictionary:
	var seen := {}
	for i in 3000:
		if current_scene != null and current_scene.get("wf") != null:
			for s in screens():
				seen = {"kind": kind(s), "resume": s.resume, "title": s.title, "progress": s.progress}
			var m = current_scene
			if m.wf.box != null and m.hub != null and not FrameBudget.loading and screens().is_empty():
				return seen
		await process_frame
	return seen


func _run() -> void:
	await process_frame
	FrameBudget.spread = true
	root.set_meta("title_seen", true)
	var eco := Economy.new()
	eco.load_save()
	eco.money = 5000
	eco.followers = 100000
	eco.save()
	var col := Collection.open(eco)
	for id in ["wolf", "ironcrest"]:
		var p := "user://build_%s.json" % id
		if FileAccess.file_exists(p):
			DirAccess.remove_absolute(ProjectSettings.globalize_path(p))
		col.opened.erase(id)
		col.builds.erase(id)
		col.stock[id] = 2
	# an unfinished Wolf project: cover off, saved as opened
	var f := FileAccess.open("user://build_wolf.json", FileAccess.WRITE)
	f.store_string(JSON.stringify({"v": 3, "kit_id": "wolf", "kit_scale": Workbench.KIT_SCALE, "finish": "prepainted", "lid_on": false}))
	f.close()
	col.opened["wolf"] = true
	col.active_kit = "ironcrest"
	col.bench_empty = false
	col.save()

	# 1. a sealed box from storage
	KitDefs.selected = "ironcrest"
	var main: Node = load("res://scenes/main.tscn").instantiate()
	root.add_child(main)
	current_scene = main
	var seen := await loaded()
	check(seen.get("kind") == "bench.gd" and not seen.get("resume", true), "sealed box shows Preparing your bench (%s)" % seen.get("title"))
	await wait(0.8)

	# 2. purchases: a rejected one shows nothing, a successful one shows the receipt once, stock already added
	var hub: StationHub = main.hub
	hub.go("computer")
	await wait(1.2)
	var pc = hub._stations["computer"]
	hub.eco.money = 0
	var why: String = pc.buy_kit("rex")
	check(why != "" and screens().is_empty(), "rejected purchase: no receipt (%s)" % why)
	hub.eco.money = 5000
	var stock: int = hub.col.stock.get("rex", 0)
	check(pc.buy_kit("rex") == "", "purchase succeeds")
	check(int(hub.col.stock.get("rex", 0)) == stock + 1, "stock added at once")
	await process_frame
	var up := screens()
	check(up.size() == 1 and kind(up[0]) == "delivery.gd", "receipt is the Express view")
	await wait(2.4)
	check(screens().is_empty(), "receipt closes by itself")
	pc.buy_kit("rex")
	await wait(0.4)
	var e := InputEventMouseButton.new()
	e.button_index = MOUSE_BUTTON_LEFT
	e.pressed = true
	e.position = Vector2(640, 360)
	root.push_input(e, true)
	await wait(0.2)
	check(screens().is_empty() and int(hub.col.stock.get("rex", 0)) == stock + 2, "a click dismisses the receipt")
	await wait(0.4)

	# 3. resume the unfinished project
	var before := FileAccess.get_file_as_string("user://build_wolf.json")
	check(hub.start_kit("wolf") == "", "switch to the Wolf project")
	await process_frame
	seen = await loaded()
	check(seen.get("kind") == "bench.gd" and seen.get("resume", false), "unfinished project shows Welcome back")
	check(not current_scene.wf.lid_on and current_scene.wf.unwrap == null, "project resumed as saved, not rewrapped")
	check(int(current_scene.col.stock.get("rex", 0)) == stock + 2 and before != "", "inventory kept")
	await wait(1.5)
	print("BENCH LOADING " + ("PASS" if ok else "FAIL"))
	quit(0 if ok else 1)
