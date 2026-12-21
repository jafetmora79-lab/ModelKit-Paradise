extends SceneTree
## The spread-out loader as a player gets it: frames keep coming, the delivery screen goes away, the game is ready.
##   godot --path . --rendering-method gl_compatibility --resolution 1280x720 -s tests/loading_test.gd [-- wolf]
## Prints the load time, the longest gap between drawn frames and the share of frames slower than 30 FPS.
var ok := true


func _initialize() -> void:
	_run()


func check(cond: bool, what: String) -> void:
	if not cond:
		ok = false
		printerr("FAIL: " + what)


func _run() -> void:
	await process_frame
	var args := OS.get_cmdline_user_args()
	var id: String = args[0] if args.size() > 0 else "wolf"
	FrameBudget.spread = not args.has("sync")
	KitDefs.selected = id
	root.set_meta("title_seen", true)
	var main: Node = load("res://scenes/main.tscn").instantiate()
	var t0 := Time.get_ticks_usec()
	root.add_child(main)                       # _ready starts the load
	var gaps: Array = []
	var last := t0
	for i in 20000:
		await RenderingServer.frame_post_draw
		var now := Time.get_ticks_usec()
		gaps.append((now - last) / 1000.0)
		last = now
		var up := false
		for c in main.get_children():
			if c is CanvasLayer and (c as CanvasLayer).layer == 90 and not c.is_queued_for_deletion():
				up = true
		if not up and i > 1:
			break
	var total := (last - t0) / 1000.0
	var slow := 0
	var longest := 0.0
	for g in gaps:
		longest = maxf(longest, g)
		if g > 33.4:
			slow += 1
	check(not FrameBudget.loading and not FrameBudget.active, "loader finished")
	check(main.wf != null and main.wf.box != null, "workbench ready")
	check(main.hub != null, "room hub ready")
	print("LOAD %s %s total %.0f ms, frames %d, longest %.0f ms, over 33 ms: %d, average %.0f fps" % [
		id, "spread" if FrameBudget.spread else "one-go", total, gaps.size(), longest, slow, 1000.0 * gaps.size() / total])
	print("pieces %d, numbers %d, opened %s, cam %s" % [main.kit.total(), (main.def.get("numbers", {}) as Dictionary).size(),
		main.col.opened.get(id, false), main.rig.camera.global_position.snapped(Vector3.ONE * 0.01)])
	var blocks: Array = FrameBudget.long_slices.duplicate()
	blocks.sort_custom(func(a, b): return a[0] > b[0])
	print("longest unbroken stretches [ms, where]: ", blocks.slice(0, 5))
	print("PASS" if ok else "FAILED")
	quit(0 if ok else 1)
