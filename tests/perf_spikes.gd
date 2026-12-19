extends SceneTree
## Lists frame hitches (> 22 ms) at the idle bench, with the CPU/GPU render time of that frame. Window needed, run on a COPY.
func _initialize() -> void:
	_run()


func _run() -> void:
	KitDefs.selected = "wolf"
	DirAccess.remove_absolute(ProjectSettings.globalize_path("user://build_wolf.json"))
	var main: Node = load("res://scenes/main.tscn").instantiate()
	root.add_child(main)
	await create_timer(3.0).timeout
	var vp := root.get_viewport_rid()
	RenderingServer.viewport_set_measure_render_time(vp, true)
	var wb: Workbench = main.wf
	wb.choose_finish("prepainted")
	await create_timer(2.0).timeout
	var t0 := Time.get_ticks_msec()
	var last := Time.get_ticks_usec()
	var n := 0
	var spikes := 0
	while Time.get_ticks_msec() - t0 < 12000:
		await process_frame
		var now := Time.get_ticks_usec()
		var ms := float(now - last) / 1000.0
		last = now
		n += 1
		if ms > 22.0:
			spikes += 1
			print("SPIKE t=%5.2fs %.1f ms gpu %.1f cpu %.1f process %.1f physics %.1f" % [(Time.get_ticks_msec() - t0) / 1000.0, ms, RenderingServer.viewport_get_measured_render_time_gpu(vp), RenderingServer.viewport_get_measured_render_time_cpu(vp), Performance.get_monitor(Performance.TIME_PROCESS) * 1000.0, Performance.get_monitor(Performance.TIME_PHYSICS_PROCESS) * 1000.0])
	print("SPIKES %d of %d frames" % [spikes, n])
	quit()
