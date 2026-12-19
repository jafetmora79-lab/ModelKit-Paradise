extends SceneTree
## Frame cost while carrying bags and tearing one open (windowed, run on a COPY): godot --path <copy> --resolution 1280x720 -s tests/bag_probe.gd
func _initialize() -> void:
	_run()


func _sample(name: String, secs: float, each: Callable) -> void:
	var ts := []
	var end := Time.get_ticks_msec() + int(secs * 1000.0)
	var last := Time.get_ticks_usec()
	var proc := 0.0
	var phys := 0.0
	var gpu := 0.0
	while Time.get_ticks_msec() < end:
		await process_frame
		var now := Time.get_ticks_usec()
		ts.append((now - last) / 1000.0)
		last = now
		proc += Performance.get_monitor(Performance.TIME_PROCESS) * 1000.0
		phys += Performance.get_monitor(Performance.TIME_PHYSICS_PROCESS) * 1000.0
		gpu += RenderingServer.viewport_get_measured_render_time_gpu(root.get_viewport_rid())
		each.call(ts.size())
	ts = ts.slice(3)
	ts.sort()
	var n := ts.size()
	print("BAG %-10s p50 %5.1f p95 %5.1f max %6.1f ms | process %.2f physics %.2f gpu %.2f ms | draws %d" % [name, ts[n / 2], ts[int(n * 0.95)], ts[n - 1], proc / n, phys / n, gpu / n, int(Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME))])


func _run() -> void:
	KitDefs.selected = "wolf"
	DirAccess.remove_absolute(ProjectSettings.globalize_path("user://build_wolf.json"))
	var main: Node = load("res://scenes/main.tscn").instantiate()
	root.add_child(main)
	await create_timer(3.0).timeout
	var wb: Workbench = main.wf
	await create_timer(2.0).timeout
	await _sample("idle", 2.0, func(_i): pass)
	var bags := []
	for i in 3:
		var nb := wb.take_bag(i)
		nb.global_position = Vector3(-14.0 + i * 12.0, 1.0, 2.0)
		bags.append(nb)
	await create_timer(1.5).timeout
	print("BAG count ", bags.size(), " states ", wb.box.bag_state)
	if bags.is_empty():
		quit()
		return
	var b: PhysObj = bags[0]
	b.set_held(true)
	var p0 := b.global_position
	await _sample("carry", 3.0, func(i): b.global_position = p0 + Vector3(sin(i * 0.1) * 8.0, 2.0, cos(i * 0.1) * 4.0))
	b.set_held(false)
	await _sample("settle", 2.0, func(_i): pass)
	var pk: BagPack = wb.box.pack(0)
	if pk != null:
		await _sample("tear", 2.0, func(i):
			pk.side = -1
			pk.grab = 0.6
			pk.tear = minf(float(i) / 100.0, 1.0)
			pk.pull = Vector3(2, 1, 1)
			pk.refresh())
	else:
		print("BAG no pack for 0")
	quit()
