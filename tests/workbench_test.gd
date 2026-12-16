extends SceneTree
## Headless drive of the physical workbench through code (no mouse):
##   godot --headless --path . -s tests/workbench_test.gd [-- wolf]
## Unbox, open every bag, cut every gate, plug everything together, display, save and reload.

var ok := true


func _initialize() -> void:
	_run()


func check(cond: bool, what: String) -> void:
	if not cond:
		ok = false
		printerr("FAIL: " + what)


func wait(s: float) -> void:
	await create_timer(s).timeout


func _boot(id: String) -> Node:
	KitDefs.selected = id
	var m: Node = load("res://scenes/main.tscn").instantiate()
	root.add_child(m)
	await wait(0.3)
	return m


func _run() -> void:
	var args := OS.get_cmdline_user_args()
	var id: String = args[0] if args.size() > 0 else "wolf"
	var path := "user://build_%s.json" % id
	var had := FileAccess.get_file_as_string(path) if FileAccess.file_exists(path) else ""
	DirAccess.remove_absolute(ProjectSettings.globalize_path(path))
	var eco := FileAccess.get_file_as_string("user://save.json") if FileAccess.file_exists("user://save.json") else ""
	await process_frame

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
		await wait(1.0)
	await wait(1.0)
	var runners: int = wb._objs.values().filter(func(o): return o.kind == "runner").size()
	check(runners == kit.runner_nodes.size(), "runners out %d of %d" % [runners, kit.runner_nodes.size()])

	# one gate through the nippers, the rest directly
	var first: String = kit._gates.keys()[0]
	wb._cut({"part": first, "idx": 0})
	await wait(1.0)
	check(kit.gates_left(first) < (kit._gates.get(first, []) as Array).size() or kit.cut[first], "nippers cut a gate")
	for k in kit.parts:
		var gates := (kit._gates.get(k, []) as Array).size()
		for gi in gates:
			if not kit.cut[k]:
				kit.clip_gate(k, gi)
	await wait(2.5)
	check(wb._clusters().size() == kit.parts.size(), "loose parts %d of %d" % [wb._clusters().size(), kit.parts.size()])
	var low := 0
	for o in wb._clusters():
		if o.global_position.y < -0.5:
			low += 1
			print("low: ", o.uid, " ", o.global_position, " size ", kit.parts[o.get_meta("members").keys()[0]].mesh.get_aabb().size)
	check(low == 0, "%d parts fell through the bench" % low)
	wb.gather()
	await wait(1.0)

	# booklet opens on the desk and its page buttons work
	wb.read_book()
	await wait(1.0)
	var page: int = wb.manual.index
	var nx: Rect2 = wb.manual._next.get_global_rect()
	var at: Vector2 = nx.get_center() / Vector2(Workbench.BOOK_PX) - Vector2(0.5, 0.5)
	wb._click_page(wb._spread.global_transform * Vector3(at.x * Workbench.BOOK.x, 0, at.y * Workbench.BOOK.y))
	await wait(0.3)
	check(wb.manual.index == page + 1, "page button on the desk booklet (%d -> %d)" % [page, wb.manual.index])
	wb.read_book()

	# a piece put in the organizer travels with it
	var piece: PhysObj = wb._clusters()[0]
	var tray: PhysObj = wb._objs["tray"]
	piece.global_position = tray.global_position + Vector3(-4.6, 3.0, 2.5)
	await wait(1.5)
	check(wb._within(tray, piece.global_position), "piece stays in the organizer")
	wb._stow_contents(false, "tray")
	var rel: Vector3 = piece.global_position - tray.global_position
	tray.set_held(true)
	tray.global_position += Vector3(0, 4, -10)
	await wait(0.3)
	check((piece.global_position - tray.global_position).distance_to(rel) < 0.3, "organizer carries its pieces")
	tray.set_held(false)
	wb._unstow_all()
	await wait(1.0)

	# a runner left in the box is put away with the cover, and comes back
	var rn: PhysObj = wb._objs.values().filter(func(o): return o.kind == "runner")[0]
	rn.global_position = wb._objs["box"].global_position + Vector3(0, 1.5, 0)
	await wait(0.6)
	var lid: PhysObj = wb._objs["lid"]
	lid.global_transform = wb._objs["box"].global_transform * Transform3D(Basis.IDENTITY, Vector3(0, 2.7, 0))
	check(wb._try_close(lid) and rn.has_meta("stowed") and not rn.visible, "cover stows the box contents")
	wb.take_lid().global_position = Vector3(-24, 3, 14)
	await wait(0.6)
	check(rn.visible and not rn.has_meta("stowed"), "cover off brings them back")

	# plug clusters together along the connector graph, anywhere on the mat
	var merges := 0
	while wb._clusters().size() > 1 and merges < kit.parts.size():
		var done_one := false
		var list: Array = wb._clusters().filter(func(o): return o.kind == "part")
		for a in list:
			for b in list:
				if a == b:
					continue
				var links: Array = wb.asm.between(a.get_meta("members"), b.get_meta("members"))
				if not links.is_empty():
					wb.merge(a, b, links[0])
					done_one = true
					break
			if done_one:
				break
		if not done_one:
			break
		merges += 1
		await wait(0.35)
		if merges == 12:
			wb.save()
			break
	var sizes: int = wb._clusters().size()
	wb.save()
	main.queue_free()
	await wait(0.5)

	main = await _boot(id)
	wb = main.wf
	kit = main.kit
	await wait(0.5)
	check(wb._clusters().size() == sizes, "restore: %d clusters, expected %d" % [wb._clusters().size(), sizes])
	check(not wb.lid_on and wb.manual_out, "restore: box and booklet state")

	while wb._clusters().size() > 1:
		var list: Array = wb._clusters().filter(func(o): return o.kind == "part")
		var merged := false
		for b in list.slice(1):
			var links: Array = wb.asm.between(list[0].get_meta("members"), b.get_meta("members"))
			if not links.is_empty():
				wb.merge(list[0], b, links[0])
				merged = true
				break
		if not merged:
			break
		await wait(0.3)
	check(wb._clusters().size() == 1, "one model at the end, got %d pieces" % wb._clusters().size())
	check(wb.step_done(kit.steps().size() - 1), "booklet marks the last step done")
	wb.display_model()
	await wait(1.0)
	check(wb.done and kit.is_complete(), "kit complete")
	main.queue_free()
	await wait(0.3)

	# leave the player's own saves as they were
	DirAccess.remove_absolute(ProjectSettings.globalize_path(path))
	for pair in [[path, had], ["user://save.json", eco]]:
		if pair[1] != "":
			var f := FileAccess.open(pair[0], FileAccess.WRITE)
			f.store_string(pair[1])
	print("WORKBENCH %s" % ("PASS" if ok else "FAIL"))
	quit(0 if ok else 1)
