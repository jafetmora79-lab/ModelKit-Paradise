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
	# the cabinet is a fixed 3 x 6 wall (approved art); with more kits than that, the player chooses what stands in it
	check(room.display_slots().size() == Collection.SLOT_ROWS.length() * Collection.SLOT_COLS, "the display cabinet has every compartment (%d)" % room.display_slots().size())
	var col: Collection = Collection.new()
	col.path = "user://cabinet_full_test.json"
	for i in room.display_slots().size() + 1:
		var m: Dictionary = col.add_model(KitDefs.IDS[i % KitDefs.IDS.size()], "prepainted", "storage")
		var placed := col.move(m["uid"], "cabinet", Collection.slot_id(mini(i, room.display_slots().size() - 1)))
		if i == room.display_slots().size():
			check(not placed and col.model(m["uid"])["loc"] == "storage", "a full cabinet refuses one more and keeps it in storage")
	SafeSave.remove(col.path)
	check(room.kit_slots().size() >= 10, "kit shelf has kit slots (%d)" % room.kit_slots().size())
	var meshes := room.find_children("*", "MeshInstance3D", true, false).size()
	check(meshes < 400, "room mesh count stays web-friendly (%d)" % meshes)
	for p in ["day", "evening", "night", "rain"]:
		room.apply_preset(p, main._env, bench.fill_light, bench.lamp_spot)
		check(room.preset == p and bench.fill_light.light_energy > 0.1, "preset %s applies" % p)
	room.apply_preset("day", main._env, bench.fill_light, bench.lamp_spot)
	var pm := main._floor_mesh.mesh as PlaneMesh
	check(is_equal_approx(pm.size.x * Workbench.KIT_SCALE, 240.0) and is_equal_approx(pm.size.y * Workbench.KIT_SCALE, 110.0), "desk top is 240 x 110 cm (%s units)" % str(pm.size))
	check(Workbench.HALF_X * Workbench.KIT_SCALE >= 117.0 and Workbench.HALF_Z * Workbench.KIT_SCALE >= 52.0, "play area matches the desk")
	# the whole central surface is free: nothing built into the room stands on the desktop except the lamp and the tool roll
	var wb: Workbench = main.wf
	var worst := 0.0
	for k in wb._objs:
		var o: PhysObj = wb._objs[k]
		worst = maxf(worst, maxf(absf(o.global_position.x) / Workbench.HALF_X, absf(o.global_position.z) / Workbench.HALF_Z))
	check(worst < 1.0, "every bench object starts inside the desk (%.2f of the half extents)" % worst)
	var blockers := []
	for k in room.placed:
		var n: Node3D = room.placed[k]
		if absf(n.global_position.x) < Workbench.HALF_X and absf(n.global_position.z) < Workbench.HALF_Z and n.global_position.y > -1.0 and n.global_position.y < 60.0 and not String(k).begins_with("workbench_body") and k != "tool_organizer":
			blockers.append(k)
	check(blockers.is_empty(), "only the tool organizer stands on the desktop (%s)" % str(blockers))
	for k in room.placed:                                 # a supplied model must stand on its own slot
		if not room.from_asset[k]:
			continue
		var slot: Node3D = room.placed[k]
		var bb := AABB()
		var any := false
		for mi in slot.find_children("*", "MeshInstance3D", true, false):
			var box: AABB = (mi as MeshInstance3D).global_transform * (mi as MeshInstance3D).get_aabb()
			bb = box if not any else bb.merge(box)
			any = true
		var off := Vector2(bb.get_center().x - slot.global_position.x, bb.get_center().z - slot.global_position.z).length()
		check(off < 2.0 and absf(bb.position.y - slot.global_position.y) < 0.5, "%s stands on its slot (off %.1f cm, base %.1f, size %s)" % [k, off, bb.position.y - slot.global_position.y, str(bb.size.round())])
	bench.visible = false
	check(pm.size.x >= 120.0, "studio gets the big plane back while the room is hidden")
	bench.visible = true
	print("PASS" if ok else "FAILED")
	quit()
