extends SceneTree
## Stations keep their models while nothing changed and rebuild them when something did; bagged parts wear the factory paint.
##   godot --headless --path . -s tests/station_cache_test.gd      (isolated user dir)

var fails := 0


func check(ok: bool, what: String) -> void:
	print(("PASS " if ok else "FAIL ") + what)
	if not ok:
		fails += 1


func wait(s: float) -> void:
	await create_timer(s).timeout


func _initialize() -> void:
	_run()


func _run() -> void:
	await process_frame
	root.set_meta("title_seen", true)
	KitDefs.selected = "wolf"
	var main = load("res://scenes/main.tscn").instantiate()
	root.add_child(main)
	current_scene = main
	await wait(3.0)
	var wf = main.wf
	if wf.finish == "":
		wf.choose_finish("prepainted")
		await wait(0.5)
	var bare := 0
	var parts := 0
	for pair in wf.box._proxy_parts:
		var copy := pair[0] as MeshInstance3D
		var src := main.kit.parts[pair[1]] as MeshInstance3D
		parts += 1
		for i in copy.mesh.get_surface_count():
			if copy.get_surface_override_material(i) != src.get_surface_override_material(i) or copy.material_override != src.material_override:
				bare += 1
	check(parts > 0 and bare == 0, "bagged parts wear what the real parts wear (%d parts, %d differ)" % [parts, bare])
	var hub = main.hub
	var col = hub.col
	var rec: Dictionary = col.register_build("wolf", "prepainted", false)
	var uid := String(rec["uid"])
	var slot_children := func() -> Array:
		var out := []
		for s in hub.room.display_slots():
			for c in (s as Node3D).get_children():
				out.append(c.get_instance_id())
		return out
	col.move(uid, "cabinet", "A1")
	await hub.refresh_world()
	var first: Array = slot_children.call()
	check(first.size() == 1, "the model stands in the cabinet")
	await hub.refresh_world()
	check(slot_children.call() == first, "unchanged cabinet is not rebuilt")
	col.model(uid)["yaw"] = 1.0
	await hub.refresh_world()
	check(slot_children.call() != first and slot_children.call().size() == 1, "a turned model is stood again")
	for place in ["photo", "paint"]:
		col.move(uid, place)
		await hub.refresh_world()
		var st = hub._stations[place]
		check(slot_children.call().is_empty(), "moved to %s: gone from the cabinet" % place)
		check(is_instance_valid(st._model), "%s: the model is there" % place)
		var node = st._model
		await hub.refresh_world()
		check(st._model == node, "%s: unchanged model is kept" % place)
	hub.go("paint")
	await wait(0.5)
	check(hub._stations["paint"]._model.find_children("*", "StaticBody3D", true, false).size() > 0, "booth parts are clickable after entering")
	hub.show_room()
	await wait(0.3)
	col.move(uid, "storage")
	await hub.refresh_world()
	check(not is_instance_valid(hub._stations["paint"]._model), "taken out of the booth: nothing left behind")
	print("FAILS %d" % fails)
	quit(1 if fails > 0 else 0)
