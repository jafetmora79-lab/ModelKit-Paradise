extends SceneTree
## Bench fixes (headless):  godot --headless --path . -s tests/bench_fixes_test.gd -- phantom
##  1. bags, runners and booklets lie on top of each other without being pushed apart (no popcorn)
##  2. a bag with every runner taken out goes in the bin by itself
##  3. letting go of an empty bag/runner while the mouse points at the bin throws it away, wherever the item is
var ok := true

func check(cond: bool, what: String) -> void:
	if not cond:
		ok = false
		printerr("FAIL: " + what)

func wait(s: float) -> void:
	await create_timer(s).timeout

func _initialize() -> void:
	_run()

func _run() -> void:
	var args := OS.get_cmdline_user_args()
	var id: String = args[0] if args.size() > 0 else "wolf"
	DirAccess.remove_absolute(ProjectSettings.globalize_path("user://build_%s.json" % id))
	await process_frame
	KitDefs.selected = id
	var m: Node = load("res://scenes/main.tscn").instantiate()
	root.add_child(m)
	await wait(2.5)
	var wb: Workbench = m.wf
	wb.choose_finish("prepainted")
	wb.take_lid()
	wb.take_manual()
	# 2. emptied bags bin themselves
	var n := wb.box.bag_state.size()
	for i in n:
		wb.take_bag(i)
		wb.box.finish_tear(i)
		for j in wb.box._bag_proxies[i].size():
			wb.box.take_runner(i, j, true)
		await wait(1.6)
	await wait(1.0)
	var binned := 0
	for i in n:
		var o := wb._objs.get("bag%d" % i) as PhysObj
		if o != null and o.has_meta("binned"):
			binned += 1
	check(binned == n, "every emptied bag was thrown away by itself (%d of %d)" % [binned, n])
	# 1. every soft object can sit inside every other one without a push
	var soft: Array = wb._objs.values().filter(func(o): return o.kind == "runner" or o.kind == "bag" or o.kind == "manual")
	var pairs := 0
	var excepted := 0
	for a in soft:
		for b in soft:
			if a != b:
				pairs += 1
				if (a as PhysObj).get_collision_exceptions().has(b):
					excepted += 1
	check(pairs > 0 and excepted == pairs, "bags, runners and booklets ignore each other (%d of %d pairs)" % [excepted, pairs])
	var runners: Array = wb._objs.values().filter(func(o): return o.kind == "runner")
	if runners.size() >= 2:
		var a: PhysObj = runners[0]
		var b: PhysObj = runners[1]
		a.global_position = b.global_position + Vector3(0.2, 0.2, 0.0)
		a.linear_velocity = Vector3.ZERO
		await wait(1.5)
		check(a.linear_velocity.length() < 3.0 and b.linear_velocity.length() < 3.0, "two runners dropped on top of each other do not fly apart (%.2f, %.2f)" % [a.linear_velocity.length(), b.linear_velocity.length()])
	# 3. aiming at the bin: any point of the lid or body counts, nothing elsewhere does
	var bin: WasteBin = wb.waste_bin
	var c := bin._aim_box.get_center()
	var s := bin._aim_box.size
	check(bin.aimed_at(c + Vector3(0, 40, 0), Vector3.DOWN), "a ray straight down onto the bin counts")
	check(bin.aimed_at(c + Vector3(-s.x * 0.45, 0, 80), Vector3(s.x * 0.45, 0, -80).normalized()), "a ray at the side of the bin counts")
	check(not bin.aimed_at(c + Vector3(s.x * 3.0, 40, 0), Vector3.DOWN), "a ray far beside the bin does not count")
	check(s.x > 5.0 and s.z > 5.0, "the aim target is generous (%s)" % s)
	print("BENCHFIXES ", "PASS" if ok else "FAIL")
	quit(0 if ok else 1)
