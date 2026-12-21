extends SceneTree
## Frame times, draw calls, memory and nodes for the game's main situations, with vsync off. Needs a window and a
## throwaway save folder (it writes saves). Use the renderer the build uses (no --rendering-method flag):
##   godot --resolution 1920x1080 --path . -s tests/perf_test.gd -- [report.json]
var main: Node
var report := {}
var _worst := 0.0
var _last := 0


func wait(s: float) -> void:
	await create_timer(s).timeout


func boot(kit: String) -> void:
	KitDefs.selected = kit
	main = load("res://scenes/main.tscn").instantiate()
	root.add_child(main)


func settle() -> void:
	for i in 6000:
		if main.get("wf") != null and main.wf != null and main.wf.box != null and main.hub != null and not FrameBudget.loading:
			break
		await process_frame
	await wait(1.5)


## Longest gap between two frames while something is happening (loading freezes show here).
func _tick() -> void:
	var now := Time.get_ticks_usec()
	if _last > 0:
		_worst = maxf(_worst, (now - _last) / 1000.0)
	_last = now


func measure(name_: String, seconds := 5.0) -> void:
	await wait(1.0)
	var times: Array[float] = []
	var draws := 0.0
	var last := Time.get_ticks_usec()
	var end := last + int(seconds * 1e6)
	while Time.get_ticks_usec() < end:
		await process_frame
		var now := Time.get_ticks_usec()
		times.append((now - last) / 1000.0)
		last = now
		draws = maxf(draws, Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME))
	times.sort()
	var sum := 0.0
	for t in times:
		sum += t
	var avg := sum / times.size()
	report[name_] = {"fps": snappedf(1000.0 / avg, 0.1), "avg_ms": snappedf(avg, 0.1), "p95_ms": snappedf(times[int(times.size() * 0.95)], 0.1),
		"p99_ms": snappedf(times[int(times.size() * 0.99)], 0.1), "max_ms": snappedf(times[-1], 0.1), "draws": int(draws),
		"mem_mb": int(Performance.get_monitor(Performance.MEMORY_STATIC) / 1048576.0),
		"vram_mb": int(Performance.get_monitor(Performance.RENDER_VIDEO_MEM_USED) / 1048576.0),
		"nodes": int(Performance.get_monitor(Performance.OBJECT_NODE_COUNT)), "orphans": int(Performance.get_monitor(Performance.OBJECT_ORPHAN_NODE_COUNT))}
	print("PERF %-28s %s" % [name_, JSON.stringify(report[name_])])


func load_gap(name_: String, start: Callable) -> void:
	_worst = 0.0
	_last = 0
	process_frame.connect(_tick)
	var from := Time.get_ticks_msec()
	start.call()
	await settle()
	process_frame.disconnect(_tick)
	report[name_] = {"seconds": snappedf((Time.get_ticks_msec() - from) / 1000.0 - 1.5, 0.1), "longest_freeze_ms": int(_worst)}
	print("PERF %-28s %s" % [name_, JSON.stringify(report[name_])])


func _initialize() -> void:
	_run()


func _run() -> void:
	await process_frame
	FrameBudget.spread = true                    # load in slices, as a player's game does (test scripts default to one go)
	DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
	Engine.max_fps = 0
	print("PERF renderer %s, %s, window %s" % [RenderingServer.get_current_rendering_method(), RenderingServer.get_video_adapter_name(), str(DisplayServer.window_get_size())])
	Profile.mode = Profile.SANDBOX
	Economy.new().reset_all()

	boot("")                                              # title screen
	await wait(4.0)
	await measure("title")
	main.free()
	root.set_meta("title_seen", true)

	# the kit with the most pieces
	var big := "wolf"
	for id in KitDefs.IDS:
		if StationComputer.pieces(id) > StationComputer.pieces(big):
			big = id
	print("PERF largest kit: %s (%d pieces)" % [big, StationComputer.pieces(big)])
	await load_gap("load_large_kit_cold", func(): boot(big))
	await measure("bench_boxed")
	var wb: Workbench = main.wf
	wb.choose_finish("prepainted")
	wb.take_lid().global_position = Vector3(30, 6, 12)
	wb.take_manual()
	for i in wb.box._bag_proxies.size():
		wb.take_bag(i)
		wb.box.finish_tear(i)
		for j in wb.box._bag_proxies[i].size():
			wb.box.take_runner(i, j, true)
			await wait(0.2)
	await wait(2.0)
	wb.leave_mode(false)
	await wait(1.0)
	for part in wb.kit.parts:
		for gi in (wb.kit._gates.get(part, []) as Array).size():
			if not wb.kit.cut[part]:
				wb.kit.clip_gate(part, gi)
	await wait(4.0)
	await measure("bench_all_parts_loose")
	wb.toggle_manual()
	await measure("bench_manual_open", 4.0)
	wb.toggle_manual()
	wb.stream_start()
	await measure("streaming_while_building", 8.0)
	main.stream.end()

	# a full cabinet
	for i in main.hub.room.display_slots().size():
		var m: Dictionary = main.col.add_model(KitDefs.IDS[i % KitDefs.IDS.size()], "prepainted", "storage")
		main.col.move(m["uid"], "cabinet", Collection.slot_id(i))
	main.hub.show_room()
	var gap_from := Time.get_ticks_msec()
	_worst = 0.0
	_last = 0
	process_frame.connect(_tick)
	main.hub.refresh_world()
	await wait(3.0)
	process_frame.disconnect(_tick)
	report["fill_cabinet_18"] = {"longest_freeze_ms": int(_worst)}
	print("PERF %-28s %s (%d ms)" % ["fill_cabinet_18", JSON.stringify(report["fill_cabinet_18"]), Time.get_ticks_msec() - gap_from])
	await measure("room_overview_full_cabinet")
	main.hub.go("cabinet")
	await wait(2.0)
	await measure("cabinet_full")
	var first: Dictionary = main.col.models[0]
	main.hub.go("paint", first["uid"])
	await wait(1.0)
	main.hub.claim(first["uid"], "paint")
	await wait(2.0)
	await measure("painting_booth")
	main.hub.go("photo", first["uid"])
	await wait(3.0)
	await measure("photo_station")
	main.hub.go("computer", "market")
	await wait(2.0)
	await measure("computer_market")

	# saving stalls
	var worst_save := 0.0
	var total := 0.0
	for i in 20:
		var t := Time.get_ticks_usec()
		main.save_all()
		var ms := (Time.get_ticks_usec() - t) / 1000.0
		worst_save = maxf(worst_save, ms)
		total += ms
	report["save_all"] = {"avg_ms": snappedf(total / 20.0, 0.1), "max_ms": snappedf(worst_save, 0.1)}
	print("PERF %-28s %s" % ["save_all", JSON.stringify(report["save_all"])])

	# kit changes: memory after going back and forth
	main.hub.show_room()
	await wait(1.0)
	var mem0 := Performance.get_monitor(Performance.MEMORY_STATIC) / 1048576.0
	var nodes0 := Performance.get_monitor(Performance.OBJECT_NODE_COUNT)
	for round_ in 3:
		for id in ["wolf", big]:
			main.free()
			await wait(0.3)
			await load_gap("load_%s_%d" % [id, round_], func(): boot(id))
	print("PERF after 6 kit loads: memory %d -> %d MB, nodes %d -> %d" % [mem0, Performance.get_monitor(Performance.MEMORY_STATIC) / 1048576.0, nodes0, Performance.get_monitor(Performance.OBJECT_NODE_COUNT)])
	var args := OS.get_cmdline_user_args()
	if not args.is_empty():
		var f := FileAccess.open(args[0], FileAccess.WRITE)
		f.store_string(JSON.stringify(report, "\t"))
		f.close()
	quit()
