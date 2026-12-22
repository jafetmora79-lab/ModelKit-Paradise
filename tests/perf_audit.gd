extends SceneTree
## One performance run of the real game (needs a window and an ISOLATED save folder, it rewrites the save):
##   godot --path . --resolution 1600x900 -s tests/perf_audit.gd -- [Low|Medium|High|Ultra] [empty] [shots=<dir>]
## Measures loading (time, worst frame, stalls), memory, and frame cost at the bench, in the room, at the full cabinet and in the
## stations, then switches kits back and forth. Every result is a line starting with AUDIT.
var main: Node
var shots := ""


func wait(s: float) -> void:
	await create_timer(s).timeout


func _initialize() -> void:
	_run()


func mem() -> String:
	return "ram %d MB  vram %d MB  tex %d MB  buf %d MB  objects %d  nodes %d  orphans %d" % [
		int(Performance.get_monitor(Performance.MEMORY_STATIC) / 1048576.0), int(Performance.get_monitor(Performance.RENDER_VIDEO_MEM_USED) / 1048576.0),
		int(Performance.get_monitor(Performance.RENDER_TEXTURE_MEM_USED) / 1048576.0), int(Performance.get_monitor(Performance.RENDER_BUFFER_MEM_USED) / 1048576.0),
		int(Performance.get_monitor(Performance.OBJECT_COUNT)), int(Performance.get_monitor(Performance.OBJECT_NODE_COUNT)),
		int(Performance.get_monitor(Performance.OBJECT_ORPHAN_NODE_COUNT))]


## Waits until the game is ready; prints how long it took and how the window behaved meanwhile.
func load_wait(label: String) -> void:
	var t0 := Time.get_ticks_usec()
	var last := t0
	var worst := 0.0
	var stalls := 0
	var frames := 0
	var from: int = FrameBudget.long_slices.size()
	while true:
		await process_frame
		var now := Time.get_ticks_usec()
		var d := float(now - last) / 1000.0
		last = now
		frames += 1
		worst = maxf(worst, d)
		if d > 100.0:
			stalls += 1
		var m := current_scene
		if m != null and m.get("wf") != null and m.wf.box != null and m.get("hub") != null and not FrameBudget.loading \
				and m.get_children().all(func(c): return not (c is CanvasLayer and c.layer == 90 and not c.is_queued_for_deletion())):
			break
		if now - t0 > 120000000:
			print("AUDIT %s TIMEOUT" % label)
			break
	main = current_scene
	print("AUDIT load %-14s %6.2f s  frames %4d  worst %6.0f ms  over100ms %2d" % [label, float(last - t0) / 1e6, frames, worst, stalls])
	var slices: Array = FrameBudget.long_slices.slice(from)
	slices.sort_custom(func(a, b): return a[0] > b[0])
	print("AUDIT slices %s %s" % [label, str(slices.slice(0, 6))])


func sample(name: String, secs := 4.0) -> void:
	for i in 10:
		await process_frame
	var times := []
	var t_end := Time.get_ticks_msec() + int(secs * 1000.0)
	var last := Time.get_ticks_usec()
	var gpu := 0.0
	var cpu := 0.0
	var vp := root.get_viewport_rid()
	while Time.get_ticks_msec() < t_end:
		await process_frame
		var now := Time.get_ticks_usec()
		times.append(float(now - last) / 1000.0)
		last = now
		gpu += RenderingServer.viewport_get_measured_render_time_gpu(vp)
		cpu += RenderingServer.viewport_get_measured_render_time_cpu(vp)
	times.sort()
	var n := times.size()
	var sum := 0.0
	for t in times:
		sum += t
	print("AUDIT frame %-14s avg %6.2f ms (%5.1f fps)  p95 %6.2f  gpu %6.2f  cpu %5.2f  draws %4d  prims %8d  vram %d MB" % [name, sum / n, 1000.0 * n / sum,
		times[int(n * 0.95)], gpu / n, cpu / n, int(Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME)),
		int(Performance.get_monitor(Performance.RENDER_TOTAL_PRIMITIVES_IN_FRAME)), int(Performance.get_monitor(Performance.RENDER_VIDEO_MEM_USED) / 1048576.0)])
	if shots != "":
		await RenderingServer.frame_post_draw
		root.get_texture().get_image().save_png(shots.path_join(name + ".png"))


func _run() -> void:
	var preset := "Medium"
	var empty := false
	for a in OS.get_cmdline_user_args():
		if Graphics.PRESETS.has(a):
			preset = a
		elif a == "empty":
			empty = true
		elif a.begins_with("shots="):
			shots = a.substr(6)
			DirAccess.make_dir_recursive_absolute(shots)
	await process_frame
	var kill := create_timer(420.0)
	kill.timeout.connect(func():
		print("AUDIT TIMEOUT")
		quit(1))
	# the save: every kit in stock, twenty different finished models in the cabinet, a chosen preset
	var eco := Economy.new()
	eco.money = 50000
	eco.followers = 100000
	eco.owned = KitDefs.IDS.duplicate()
	eco.kits_built = 30
	eco.save()
	var col := Collection.open(eco)
	col.models.clear()
	col.builds.clear()
	col.opened.clear()
	for id in KitDefs.IDS:
		DirAccess.remove_absolute(ProjectSettings.globalize_path("user://build_%s.json" % id))
		col.stock[id] = 3
	var slot := 0
	for id in KitDefs.IDS:
		var in_cab := not empty and slot < 20
		col.add_model(id, "prepainted", "storage")
		if in_cab:
			col.move(col.models.back()["uid"], "cabinet", Collection.slot_id(slot))
			slot += 1
	col.active_kit = "seraph"
	col.bench_empty = false
	col.save()
	Graphics.load_settings()
	Graphics.preset(preset)
	Graphics.s["vsync"] = false
	Graphics.s["fps"] = 0
	Graphics.s["weak_checked"] = true
	Graphics.s["rx550_pacing_checked"] = true
	Graphics.save()
	print("AUDIT run preset %s cabinet %d renderer %s adapter %s" % [preset, slot, RenderingServer.get_current_rendering_method(), RenderingServer.get_video_adapter_name()])
	RenderingServer.viewport_set_measure_render_time(root.get_viewport_rid(), true)
	FrameBudget.spread = true
	root.set_meta("title_seen", true)
	KitDefs.selected = "seraph"
	var m: Node = load("res://scenes/main.tscn").instantiate()
	root.add_child(m)
	current_scene = m
	await load_wait("startup-seraph")
	print("AUDIT since process start %.2f s" % (Time.get_ticks_msec() / 1000.0))
	print("AUDIT mem after-startup  ", mem())
	var wb: Workbench = main.wf
	var hub: StationHub = main.hub
	await sample("bench_boxed")
	wb.choose_finish("prepainted")
	wb.take_lid()
	wb.take_manual()
	for i in wb.box.bag_state.size():
		wb.take_bag(i)
		wb.box.finish_tear(i)
		for j in wb.box._bag_proxies[i].size():
			wb.box.take_runner(i, j, true)
		await wait(0.6)
	await wait(1.0)
	await sample("bench_runners")
	hub.show_room()
	await wait(2.0)
	await sample("room")
	hub.go("cabinet")
	await wait(2.0)
	await sample("cabinet")
	var uid := String(main.col.models[0]["uid"])
	hub.go("photo", uid)
	await wait(2.0)
	await sample("photo")
	hub.go("paint", uid)
	await wait(2.0)
	await sample("paint")
	hub.go("computer")
	await wait(1.5)
	await sample("computer", 2.0)
	print("AUDIT mem after-stations ", mem())
	var n := 0
	for id in ["ronin", "wolf", "seraph", "wolf", "ronin", "wolf"]:
		var why: String = main.hub.start_kit(id)
		if why != "":
			print("AUDIT switch %s refused: %s" % [id, why])
			continue
		await process_frame
		n += 1
		await load_wait("switch%d-%s" % [n, id])
		await wait(1.0)
		print("AUDIT mem switch%d-%-6s " % [n, id], mem())
	print("AUDIT done")
	quit()
