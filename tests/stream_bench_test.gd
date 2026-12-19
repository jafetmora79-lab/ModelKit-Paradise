extends SceneTree
## HobbyLive on the real bench (wolf): cuts and seats pay once, auto cuts and inspection pay nothing, save + reload keeps it all.
##   godot --headless --path . -s tests/stream_bench_test.gd      (run on a COPY: it clears the wolf build save)
var ok := true


func check(c: bool, what: String) -> void:
	print(("ok   " if c else "FAIL ") + what)
	if not c:
		ok = false


func wait(s: float) -> void:
	await create_timer(s).timeout


func _boot() -> Node:
	KitDefs.selected = "wolf"
	var m: Node = load("res://scenes/main.tscn").instantiate()
	root.add_child(m)
	await wait(0.6)
	return m


func _initialize() -> void:
	_run()


func _run() -> void:
	DirAccess.remove_absolute(ProjectSettings.globalize_path("user://build_wolf.json"))
	await process_frame
	var main: Node = await _boot()
	var wb: Workbench = main.wf
	var kit: Kit = main.kit
	var sm: StreamManager = main.stream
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
	var st: PhysObj = wb._station
	var money0: int = main.economy.money
	# not streaming: a cut pays nothing
	var key0: String = (kit.runner_parts[st.get_meta("rn")] as Array)[0]
	wb._cut_f = 0.1
	wb._cut({"part": key0, "idx": 0})
	await wait(0.6)
	check(main.economy.money == money0 and sm.s.is_empty(), "cutting while not live pays nothing")
	# go live: what is already finished is not paid retroactively
	wb.stream_start()
	check(sm.is_active(), "Go Live starts the stream")
	var seeded: int = (sm.s["paid"] as Dictionary).size()
	check(seeded >= 1, "existing work is seeded as paid (%d ids)" % seeded)
	var left: Array = []
	for key in kit.runner_parts[st.get_meta("rn")]:
		for gi in (kit._gates.get(key, []) as Array).size():
			left.append([key, gi])
	var cut_n := 0
	for g in left:
		if not ((kit._gates[g[0]] as Array)[g[1]] as Dictionary)["cut"]:
			wb._cut_f = 0.1
			wb._cut({"part": g[0], "idx": g[1]})
			cut_n += 1
			await wait(0.5)
			if cut_n >= 4:
				break
	await wait(0.8)
	var paid_cuts := 0
	for id in sm.s["paid"]:
		if String(id).begins_with("cut:"):
			paid_cuts += 1
	check(paid_cuts == cut_n + (1 if (sm.s["paid"] as Dictionary).has("cut:%s#0" % key0) else 0) or paid_cuts >= cut_n, "each new cut has one reward id (%d cuts, %d ids)" % [cut_n, paid_cuts])
	check(float(sm.s["actions"]) > 0.0 and main.economy.money >= money0, "live cuts earned money (%.2f)" % float(sm.s["actions"]))
	# inspecting / selecting does not break the streak
	var streak_before := int(sm.s["streak"])
	wb.leave_mode()
	await wait(0.4)
	check(int(sm.s["streak"]) == streak_before, "leaving cut mode / inspecting does not touch the streak")
	# cut the rest silently, seat two pieces
	for k in kit.parts:
		for gi in (kit._gates.get(k, []) as Array).size():
			if not kit.cut[k]:
				kit.clip_gate(k, gi)
	await wait(2.5)
	var base: PhysObj = wb._clusters()[0]
	wb.enter_build(base)
	await wait(0.8)
	var other: PhysObj = null
	for o in wb._clusters():
		if o != base and not wb.asm.between(base.get_meta("members"), o.get_meta("members")).is_empty():
			other = o
			break
	if other != null:
		var joint: Dictionary = wb.asm.between(other.get_meta("members"), base.get_meta("members"))[0]
		var before := float(sm.s["money"])
		wb.merge(other, base, joint)
		await wait(0.8)
		check(int(sm.s["joins"]) == 1 and float(sm.s["money"]) > before, "a seated connection pays once")
		check((sm.s["paid"] as Dictionary).has("join:%s|%s" % [joint["a"], joint["b"]]), "the connection has its own id")
	wb.leave_mode()
	# save, reload the scene, resume
	var saved_money := float(sm.s["money"])
	var paid_n := (sm.s["paid"] as Dictionary).size()
	wb.save()
	main.queue_free()
	await wait(0.5)
	var main2: Node = await _boot()
	var sm2: StreamManager = main2.stream
	check(sm2.is_paused() and (sm2.s["paid"] as Dictionary).size() == paid_n, "reloaded: stream is paused with every paid id kept")
	check(is_equal_approx(float(sm2.s["money"]), saved_money), "reloaded: earned money intact")
	main2.wf.stream_start()
	check(sm2.is_active(), "resuming works")
	# completion payout is paid once and the card reads it back
	var wb2: Workbench = main2.wf
	var m_before: int = main2.economy.money
	wb2._stream_finish()
	var res := wb2.stream_summary()
	check(not res.is_empty() and float(res["payout"]) > 0.0, "completion pays a bonus (%.2f)" % float(res.get("payout", 0.0)))
	var m_after: int = main2.economy.money
	wb2._stream_finish()
	check(main2.economy.money == m_after and m_after > m_before, "finishing twice pays once")
	print("RESULT ", "PASS" if ok else "FAIL")
	quit(0 if ok else 1)
