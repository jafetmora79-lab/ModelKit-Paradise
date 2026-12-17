extends SceneTree
## Hobby room: every manifest slot is placed (placeholder or supplied GLB), the desk is still the playable plane, presets apply.
##   godot --headless --path . -s tests/room_test.gd -- wolf
var ok := true


func check(c: bool, what: String) -> void:
	print(("ok   " if c else "FAIL ") + what)
	if not c:
		ok = false


func _initialize() -> void:
	_run()


func _run() -> void:
	var id: String = OS.get_cmdline_user_args()[0] if OS.get_cmdline_user_args().size() > 0 else "wolf"
	DirAccess.remove_absolute(ProjectSettings.globalize_path("user://build_%s.json" % id))
	await process_frame
	KitDefs.selected = id
	var t0 := Time.get_ticks_msec()
	var main: Node = load("res://scenes/main.tscn").instantiate()
	root.add_child(main)
	await create_timer(1.0).timeout
	print("scene ready in %d ms" % (Time.get_ticks_msec() - t0))
	var bench: Workshop = main.bench_node
	check(bench != null and bench.room != null, "the workshop has a hobby room")
	var room: HobbyRoom = bench.room
	var missing := []
	for sid in room.manifest:
		if bool(room.manifest[sid].get("enabled", true)) and bool(room.manifest[sid].get("wired", true)) and not room.placed.has(sid):
			missing.append(sid)
	check(missing.is_empty(), "all %d manifest slots are placed (missing %s)" % [room.manifest.size(), str(missing)])
	check(room.display_slots().size() >= 8, "display cabinet has model slots (%d)" % room.display_slots().size())
	var meshes := room.find_children("*", "MeshInstance3D", true, false).size()
	check(meshes < 400, "room mesh count stays web-friendly (%d)" % meshes)
	for p in ["day", "evening", "rain"]:
		room.apply_preset(p, main._env, bench.fill_light, bench.lamp_spot)
		check(room.preset == p and bench.fill_light.light_energy > 0.1, "preset %s applies" % p)
	room.apply_preset("day", main._env, bench.fill_light, bench.lamp_spot)
	var pm := main._floor_mesh.mesh as PlaneMesh
	check(is_equal_approx(pm.size.x, HobbyRoom.DESK_HX * 2.0), "desk plane is desk sized (%s)" % str(pm.size))
	bench.visible = false
	check(pm.size.x >= 120.0, "studio gets the big plane back while the room is hidden")
	bench.visible = true
	print("PASS" if ok else "FAILED")
	quit()
