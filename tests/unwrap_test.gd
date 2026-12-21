extends SceneTree
## Shrink-wrap unboxing through the game's own input path. Needs a window and an isolated save folder (it deletes builds):
##   godot --path . --rendering-method gl_compatibility --resolution 1280x720 -s tests/unwrap_test.gd -- wolf,rex [quick] [shots=<dir>]
## Default: flip, both cuts and the peel by dragging, with a reload half way through each. "quick": Quick unwrap only.
var ok := true
var main: Node
var shots := ""


func _initialize() -> void:
	_run()


func check(cond: bool, what: String) -> void:
	if not cond:
		ok = false
		printerr("FAIL: " + what)


func wait(s: float) -> void:
	await create_timer(s).timeout


func boot(id: String) -> void:
	if main != null:
		main.free()
		await process_frame
	KitDefs.selected = id
	main = load("res://scenes/main.tscn").instantiate()
	root.add_child(main)
	for i in 3000:
		if main.get("wf") != null and main.wf.box != null and main.hub != null and not FrameBudget.loading:
			break
		await process_frame
	await wait(0.6)


func button(pos: Vector2, down: bool) -> void:
	var e := InputEventMouseButton.new()
	e.button_index = MOUSE_BUTTON_LEFT
	e.pressed = down
	e.position = pos
	root.push_input(e, true)


func drag(from_t: float, to_t: float) -> void:
	var seal: Node3D = main.wf.unwrap.seal
	button(seal.project(from_t), true)
	var steps := int((to_t - from_t) * 20.0)
	for n in range(1, steps + 1):
		if main.wf.unwrap == null:
			break
		var e := InputEventMouseMotion.new()
		e.position = seal.project(from_t + (to_t - from_t) * n / steps)
		root.push_input(e, true)
		await process_frame
	button(Vector2.ZERO, false)
	await process_frame


func shot(name: String) -> void:
	if shots == "":
		return
	await RenderingServer.frame_post_draw
	root.get_texture().get_image().save_png(shots.path_join(name + ".png"))


func until(phase: int) -> void:
	for i in 1200:
		if main.wf.unwrap == null or main.wf.unwrap.seal.phase >= phase:
			return
		await process_frame


func _run() -> void:
	await process_frame
	var args := OS.get_cmdline_user_args()
	var ids := (args[0] as String).split(",")
	var quick := args.has("quick")
	for a in args:
		if a.begins_with("shots="):
			shots = a.trim_prefix("shots=")
	Unwrap.enabled = true
	FrameBudget.spread = false
	root.set_meta("title_seen", true)
	for id in ids:
		var was := ok
		ok = true
		var p := "user://build_%s.json" % id
		if FileAccess.file_exists(p):
			DirAccess.remove_absolute(ProjectSettings.globalize_path(p))
		var eco := Economy.new()
		eco.load_save()
		var c := Collection.open(eco)
		c.opened.erase(id)
		c.builds.erase(id)
		c.stock[id] = 2
		c.save()
		await boot(id)
		var wf: Workbench = main.wf
		check(wf.unwrap != null, "new box is wrapped")
		if wf.unwrap == null:
			ok = false
			continue
		check(not wf.box.visible, "real box hidden under the wrap")
		if wf.finish == "":
			wf.choose_finish("prepainted")
		var home: Vector3 = wf.rig.camera.global_position
		var stock: int = main.col.stock.get(id, 0)
		var body: Node3D = wf._objs["box"]
		var rest := body.global_transform
		var centre: Vector2 = wf.rig.camera.unproject_position(body.global_position + Vector3(0, wf.box.lid_size().y, 0))
		button(centre, true)
		button(centre, false)
		await wait(0.2)
		check(wf.lid_on and body.global_transform.is_equal_approx(rest), "the wrapped box cannot be picked up")
		await shot(id + "_1_sealed")
		if quick:
			wf.unwrap.seal.quick()
			await until(Unwrap.Seal.CUT_B)
			await shot(id + "_2_cutting")
		else:
			wf.unwrap.seal.turn()
			await until(Unwrap.Seal.CUT_A)
			main.hub.go("computer")
			check(not main.hub.away(), "stations locked while unwrapping")
			await wait(0.2)
			for phase in [Unwrap.Seal.CUT_A, Unwrap.Seal.CUT_B, Unwrap.Seal.PEEL]:
				await shot("%s_2_stage%d" % [id, phase])
				await drag(0.0, 0.5)
				var saved: float = wf.unwrap.seal.value()
				check(absf(saved - 0.5) < 0.06, "half way at stage %d (%.2f)" % [phase, saved])
				await shot("%s_3_half%d" % [id, phase])
				await boot(id)               # quit half way and come back
				wf = main.wf
				check(wf.unwrap != null and wf.unwrap.seal.phase == phase and absf(wf.unwrap.seal.value() - saved) < 0.001, "stage %d restored" % phase)
				await drag(saved, 1.0)
				check(wf.unwrap == null or wf.unwrap.seal.phase > phase, "stage %d completed" % phase)
		for i in 1200:
			if wf.unwrap == null:
				break
			await process_frame
		await wait(0.4)
		check(wf.unwrap == null and wf.box.visible and wf.lid_on, "unwrapped, box upright and still closed")
		check((wf._objs["box"] as Node3D).global_position.distance_to(rest.origin) < 0.01, "box where it was")
		check(int(wf.wrap_state.get("stage", 0)) == Unwrap.Seal.DONE, "saved as unwrapped")
		check(int(main.col.stock.get(id, 0)) == stock and not main.col.opened.get(id, false), "inventory untouched")
		check(quick or wf.rig.camera.global_position.distance_to(home) < 0.6, "camera back %.2f" % wf.rig.camera.global_position.distance_to(home))
		await shot(id + "_4_done")
		await boot(id)
		check(main.wf.unwrap == null and main.wf.box.visible, "never wrapped again")
		main.wf.take_lid()
		check(not main.wf.lid_on, "cover lifts as before")
		# a second copy: the first build is finished and another sealed box goes to the bench
		main.wf.save()
		var st := Collection.build_state(id)
		st["done"] = true
		st["celebrated"] = true
		var f := FileAccess.open(p, FileAccess.WRITE)
		f.store_string(JSON.stringify(st))
		f.close()
		check(main.col.start(id) == "", "second copy goes to the bench")
		await boot(id)
		check(main.wf.unwrap != null and int(main.wf.wrap_state.get("stage", -1)) == Unwrap.Seal.SEALED, "second copy arrives wrapped")
		print("%s %s %s" % ["PASS" if ok else "FAILED", id, main.wf.box.lid_size().snapped(Vector3.ONE * 0.01)])
		ok = ok and was
	print("UNWRAP " + ("PASS" if ok else "FAIL"))
	quit(0 if ok else 1)
