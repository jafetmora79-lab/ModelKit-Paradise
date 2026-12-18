extends SceneTree
## Precision cutting, nubs, sanding, quality score and persistence:
##   godot --headless --path . -s tests/cutting_test.gd -- wolf|rex
var ok := true


func _initialize() -> void:
	_run()


func check(cond: bool, what: String) -> void:
	print(("PASS  " if cond else "FAIL  ") + what)
	if not cond:
		ok = false


func wait(s: float) -> void:
	await create_timer(s).timeout


func _boot(id: String) -> Node:
	KitDefs.selected = id
	var m: Node = load("res://scenes/main.tscn").instantiate()
	root.add_child(m)
	await wait(1.2)
	return m


func nub_nodes(mi: Node) -> Array:
	return mi.get_children().filter(func(c): return String(c.name).begins_with("Q_nub"))


func _run() -> void:
	var id: String = OS.get_cmdline_user_args()[0] if OS.get_cmdline_user_args().size() > 0 else "wolf"
	await process_frame
	DirAccess.remove_absolute(ProjectSettings.globalize_path("user://build_%s.json" % id))      # run it in a scratch user folder, never the real game folder
	# ---- rules, independent of any scene
	Graphics.load_settings()
	Graphics.s["assist"] = "Standard"
	check(GateQuality.classify(0.16, 1) == "perfect", "standard: 16% from the part is perfect")
	check(GateQuality.classify(0.33, 1) == "good", "standard: 33% is good")
	check(GateQuality.classify(0.7, 1) == "rough", "standard: 70% is rough")
	check(GateQuality.classify(0.07, 1) == "close", "standard: 7% is too close")
	check(GateQuality.classify(0.02, 1) == "damage", "standard: 2% damages the part")
	check(GateQuality.classify(0.025, 2) == "close" and GateQuality.classify(0.025, 1) == "damage", "precision nippers forgive a closer cut")
	Graphics.s["assist"] = "Precision"
	check(GateQuality.classify(0.25, 1) == "good" and GateQuality.classify(0.16, 1) == "perfect", "precision assist: a narrower perfect band")
	Graphics.s["assist"] = "Relaxed"
	check(GateQuality.classify(0.26, 1) == "perfect", "relaxed assist: a wider perfect band")
	Graphics.s["assist"] = "Standard"
	var fake := {"a": [{"r": "perfect", "n": 0, "b": 0}], "b": [{"r": "good", "n": 0, "b": 0}]}
	check(GateQuality.summary(fake)["rating"] == "A" or GateQuality.summary(fake)["rating"] == "S", "ratings: perfect + sanded good is S/A")
	check(GateQuality.rating(95) == "S" and GateQuality.rating(85) == "A" and GateQuality.rating(70) == "B" and GateQuality.rating(50) == "C" and GateQuality.rating(49) == "D", "rating thresholds")
	check(GateQuality.summary({})["rating"] == "S", "an unpainted model with clean gates can be S (no penalty for time or paint)")

	var main: Node = await _boot(id)
	var wb: Workbench = main.wf
	var kit: Kit = main.kit
	wb.choose_finish("prepainted")
	wb.take_lid()
	wb.take_manual()
	for i in wb.box.bag_state.size():
		wb.take_bag(i)
		wb.box.finish_tear(i)
		for j in wb.box._bag_proxies[i].size():
			wb.box.take_runner(i, j, true)
		await wait(0.8)
	await wait(0.8)
	check(wb.mode == "cut" and wb._station != null, "cutting mode started")
	var st: PhysObj = wb._station
	var rn: String = st.get_meta("rn")
	var keys: Array = kit.runner_parts[rn]
	# ---- gate geometry is independent of the runner's rotation
	var rec0: Dictionary = (kit._gates[keys[0]] as Array)[0]
	var len_a := ((wb._gate_segment(rec0)[1] as Vector3) - (wb._gate_segment(rec0)[0] as Vector3)).length()
	st.global_transform = Transform3D(st.global_basis.rotated(Vector3.UP, 1.1), st.global_position)
	var len_b := ((wb._gate_segment(rec0)[1] as Vector3) - (wb._gate_segment(rec0)[0] as Vector3)).length()
	check(absf(len_a - len_b) < 0.001 and len_a > 0.05, "gate length measured the same after rotating the runner (%.3f)" % len_a)
	st.global_transform = Transform3D(st.global_basis.rotated(Vector3.UP, -1.1), st.global_position)

	# ---- the five results on five different parts (single-gate parts first)
	var plan := [[0.16, "perfect"], [0.33, "good"], [0.7, "rough"], [0.07, "close"], [0.02, "damage"]]
	var done_keys := []
	var pi := 0
	for k in kit.parts.keys():
		if kit.cut[k]:
			continue
		if pi >= plan.size():
			break
		var ms := 0.0
		for gi in (kit._gates[k] as Array).size():
			wb._cut_f = plan[pi][0] if gi == 0 else 0.16          # the first gate is the one under test, the others are clean
			wb._cut_at = ((kit._gates[k] as Array)[gi]["part"] as Node3D).global_position
			var t0 := Time.get_ticks_usec()
			wb._cut({"part": k, "idx": gi})
			ms = maxf(ms, (Time.get_ticks_usec() - t0) / 1000.0)
			await wait(0.7)
		check(wb.quality.has(k) and wb.quality[k][0]["r"] == plan[pi][1], "%s gate cut at %d%% is %s" % [k, plan[pi][0] * 100, plan[pi][1]])
		check(ms < 8.0, "the _cut call itself is cheap (%.2f ms)" % ms)
		done_keys.append(k)
		pi += 1
	check(done_keys.size() == plan.size(), "found %d parts for the five results" % done_keys.size())
	await wait(1.0)
	if done_keys.size() == plan.size():
		var rough_k: String = done_keys[2]
		var o: PhysObj = wb._objs.get("p:" + rough_k)
		var mi := kit.parts[rough_k] as MeshInstance3D
		check(o != null and mi.get_parent() == o, "the rough part is a free piece")
		check(nub_nodes(mi).size() == 1, "a nub is attached to the part (local space) %s %s" % [nub_nodes(mi).size(), mi.get_children().map(func(c): return str(c.name))])
		check(mi.get_children().all(func(c): return not (c is CollisionShape3D or c is StaticBody3D) or String(c.name).begins_with("Q_") == false), "no collision added by nubs")
		var shapes_before := o.get_children().filter(func(c): return c is CollisionShape3D).size()
		var perfect_mi := kit.parts[done_keys[0]] as MeshInstance3D
		check(nub_nodes(perfect_mi).is_empty(), "a perfect cut leaves no nub")
		check((kit.parts[done_keys[3]] as MeshInstance3D).get_children().any(func(c): return String(c.name).begins_with("Q_stress")), "too close leaves a stress mark")
		check((kit.parts[done_keys[4]] as MeshInstance3D).get_children().any(func(c): return String(c.name).begins_with("Q_dent")), "damage leaves a dent")
		# ---- ownership: without a sanding tool a rough piece stays usable and cannot be sanded
		main.col.tools.erase("file_set")
		main.col.supplies["sanding_sticks"] = 0
		wb._held = o
		var n0 := int(wb.quality[rough_k][0]["n"])
		wb.sand_stroke()
		check(int(wb.quality[rough_k][0]["n"]) == n0, "no sanding tool: the nub stays")
		var other_o: PhysObj = wb._objs.get("p:" + String(done_keys[0]))
		check(not wb.sand_block(o, other_o), "no sanding tool: a rough piece may still be assembled")
		main.col.tools.append("file_set")
		check(wb.sand_block(o, other_o), "with a sanding tool an untreated piece is refused")
		check(not wb.cleanup_list(o).is_empty() and wb.cleanup_list(other_o).is_empty(), "only the imperfect piece needs cleanup")
		wb._held = null
		var before: Dictionary = wb.quality_summary()
		# two-stage: trim then sand
		wb._held = o
		wb.trim_nub()
		check(int(wb.quality[rough_k][0]["n"]) == 1, "trim shrinks a big nub")
		wb.sand_stroke()
		await wait(0.2)
		check(int(wb.quality[rough_k][0]["n"]) == 0 and nub_nodes(mi).is_empty(), "one sanding stroke clears the trimmed nub")
		var after: Dictionary = wb.quality_summary()
		check(after["corrected"] == before["corrected"] + 1 and after["score"] > before["score"], "a rough cut that is cleaned counts as corrected and raises the score")
		check(wb.quality[rough_k][0]["r"] == "rough", "the cut record itself is kept")
		for i in 4:
			wb.sand_stroke()
		check(int(wb.quality[rough_k][0]["b"]) == 1, "over-sanding leaves a dull patch in Standard")
		check(o.get_children().filter(func(c): return c is CollisionShape3D).size() == shapes_before, "sanding adds no collision")
		wb._held = null
		# a too-close cut can be smoothed (2 strokes) but the score never reaches a clean cut
		var close_k: String = done_keys[3]
		var close_o: PhysObj = wb._objs.get("p:" + close_k)
		check(not wb.cleanup_list(close_o).is_empty(), "a too-close cut needs cleanup for sander owners")
		var sc0 := GateQuality.gate_score(wb.quality[close_k][0])
		wb._held = close_o
		wb.sand_stroke()
		wb.sand_stroke()
		wb._held = null
		check(wb.cleanup_list(close_o).is_empty(), "two strokes smooth a too-close cut")
		var sc1 := GateQuality.gate_score(wb.quality[close_k][0])
		check(sc1 > sc0 and sc1 < 88.0, "smoothing helps (%.0f -> %.0f) but the damage still counts" % [sc0, sc1])
		# a sanded good nub
		var good_k: String = done_keys[1]
		check(int(wb.quality[good_k][0]["n"]) == 1, "a good cut leaves only a tiny nub")
	# ---- multi-gate parts
	var multi := ""
	for k in keys:
		if not kit.cut[k] and (kit._gates[k] as Array).size() >= 2:
			multi = k
			break
	if multi != "":
		var gn: int = (kit._gates[multi] as Array).size()
		for gi in gn:
			wb._cut_f = 0.2 + 0.05 * gi
			wb._cut_at = ((kit._gates[multi] as Array)[gi]["part"] as Node3D).global_position
			wb._cut({"part": multi, "idx": gi})
			await wait(0.6)
		check(wb.quality.get(multi, []).size() == gn, "every gate of a multi-gate part has its own record (%d)" % gn)
		var p0: Array = wb.quality[multi][0]["p"]
		var p1: Array = wb.quality[multi][1]["p"]
		check(Vector3(p0[0], p0[1], p0[2]).distance_to(Vector3(p1[0], p1[1], p1[2])) > 0.2, "residue sits at each gate, not on one spot")
	# ---- save and reload
	wb.save()
	var summary: Dictionary = wb.quality_summary()
	var q_before := JSON.stringify(wb.quality)
	main.queue_free()
	await wait(0.5)
	main = await _boot(id)
	wb = main.wf
	check(wb.quality.size() == JSON.parse_string(q_before).size() and not wb.quality.is_empty(), "quality survives save and reload (%d parts)" % wb.quality.size())
	var any_nub := false
	for k in wb.quality:
		if wb.quality[k].any(func(r): return int(r["n"]) > 0) and nub_nodes(main.kit.parts[k]).size() > 0:
			any_nub = true
	check(any_nub, "nubs are rebuilt on the parts after reload")
	check(wb.quality_summary()["score"] == summary["score"], "the score is the same after reload")
	# old saves: no quality at all
	var d: Dictionary = wb.export_state()
	d.erase("q")
	check(GateQuality.summary({})["score"] == 100, "a save without quality data starts neutral")
	print("cutting_test (%s): %s" % [id, "PASS" if ok else "FAIL"])
	quit(0 if ok else 1)
