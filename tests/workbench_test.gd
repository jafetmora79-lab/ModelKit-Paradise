extends SceneTree
## Headless drive of the physical workbench through code (no mouse):
##   godot --headless --path . -s tests/workbench_test.gd [-- wolf]
## Also: box storage, the bin, two-part joining, inspection.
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
	await wait(0.55)
	var waited := 0.0
	while m.get("wf") == null and waited < 120.0:      # big premium kits take a while to build their workbench
		await wait(0.5)
		waited += 0.5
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
	var box_start: Vector3 = wb._objs["box"].global_position
	wb.take_manual()
	for i in wb.box.bag_state.size():
		wb.take_bag(i)
		wb.box.finish_tear(i)
		for j in wb.box._bag_proxies[i].size():
			wb.box.take_runner(i, j, true)
		await wait(1.0)
	await wait(1.0)
	check(wb._objs["box"].global_position.distance_to(box_start) < 1.0, "taking runners out leaves the box where it is (%s)" % wb._objs["box"].global_position)
	var runners: int = wb._objs.values().filter(func(o): return o.kind == "runner").size()
	check(runners == kit.runner_nodes.size(), "runners out %d of %d" % [runners, kit.runner_nodes.size()])

	# the last runner out sits level on the cutting station, and cutting does not move it
	check(wb.mode == "cut" and wb._station != null, "taking a runner starts cutting mode")
	var st: PhysObj = wb._station
	var st_at := st.global_position
	var key0: String = (kit.runner_parts[st.get_meta("rn")] as Array)[0]
	for gi in (kit._gates.get(key0, []) as Array).size():
		wb._cut({"part": key0, "idx": gi})
		await wait(0.6)
	check(st.global_position.distance_to(st_at) < 0.01, "station runner stays put")
	await wait(1.0)
	var drop: PhysObj = wb._objs["p:" + key0]
	var bottom: float = drop.global_position.y - wb._depth_below(drop)
	# it may come to rest on another runner instead of the bare mat: fallen means well below where it was cut, and still
	check(bottom < 1.2 and drop.global_position.y > -0.3 and drop.linear_velocity.length() < 0.5, "cut piece fell and came to rest (y=%.2f bottom=%.2f runner=%.2f)" % [drop.global_position.y, bottom, st_at.y])
	for key in wb.kit.runner_parts[st.get_meta("rn")]:
		for gi in (wb.kit._gates.get(key, []) as Array).size():
			wb._cut({"part": key, "idx": gi})
			await wait(0.5)
	await wait(1.6)
	var nip: PhysObj = wb._objs["nippers"]
	check(wb.mode == "bench" and wb._station == null, "last gate ends cutting mode")
	check(not nip.held and not st.held and is_instance_valid(st), "nippers released and the empty runner can be picked up")
	wb.enter_cut(st)
	check(wb.mode == "bench", "an empty runner does not restart cutting")
	wb.leave_mode()
	await wait(1.0)

	# assembly mode: the receiver stays still and the other piece moves to it
	var made: Array = []
	for o in wb._clusters():
		if o != drop and not wb.asm.between(drop.get_meta("members"), o.get_meta("members")).is_empty():
			made.append(o)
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
	var base: PhysObj = wb._clusters()[0]
	wb.enter_build(base)
	await wait(1.0)
	var other: PhysObj = null
	for o in wb._clusters():
		if o != base and not wb.asm.between(base.get_meta("members"), o.get_meta("members")).is_empty():
			other = o
			break
	if other != null:
		var at := base.global_position
		wb.merge(other, base, wb.asm.between(other.get_meta("members"), base.get_meta("members"))[0])
		await wait(0.8)
		check(base.global_position.distance_to(at) < 0.01 and (base.get_meta("members") as Dictionary).size() > 1, "receiver stayed still while the piece seated")
	wb.leave_mode()
	await wait(0.8)
	# two-part focus: pick, join by the shared merge, cancel; inspect; store the empty runner; bin it
	var pa: PhysObj = null
	var pb: PhysObj = null
	for x in wb._clusters():
		for y in wb._clusters():
			if pa == null and x != y and not wb.asm.between(x.get_meta("members"), y.get_meta("members")).is_empty():
				pa = x
				pb = y
	if pa != null:
		var n: int = wb._clusters().size()
		wb.focus_build.enter_pair(pa, pb)
		await wait(0.8)
		check(wb.mode == "pair" and pa.held and pb.held, "two parts enter focused assembly")
		var held_at := wb.focus_build.center(pa)
		wb.focus_build.mover = pb
		wb.focus_build.joint = wb.asm.between(pb.get_meta("members"), pa.get_meta("members"))[0]
		wb.focus_build._join()
		await wait(1.2)
		check(wb._clusters().size() == n - 1 and wb.mode == "pair" and pa.held and wb.focus_build.mover == null, "joined, and the result stays as piece 1")
		wb.leave_mode()
		await wait(0.8)
		check(wb.mode == "bench" and not pa.held, "set down again")
		wb.focus_build.enter_inspect(pa)
		await wait(0.8)
		var mid := wb.focus_build.center(pa)
		wb.focus_build.spin_drag(pa, Vector2(0, 260))
		check(wb.focus_build.center(pa).distance_to(mid) < 0.05, "inspection turns about the visual centre")
		wb.leave_mode()
		await wait(0.8)
	if wb.lid_on:
		wb.take_lid().global_position = Vector3(-24, 6, 14)
		await wait(0.5)
	var box_was: Vector3 = wb._objs["box"].global_position
	wb._forget_stored(st)
	st.set_held(true)
	st.global_position = box_was + Vector3(0, 9, 0)
	wb._store(st)
	await wait(1.5)
	check(st.has_meta("stored") and wb._objs["box"].global_position.distance_to(box_was) < 0.01 and wb._obstruction() != st, "empty runner stored without pushing the box")
	wb._bin_it(st)
	check(not st.visible and st.has_meta("binned") and wb._disposable(st), "empty runner can be thrown away")
	wb.gather()
	await wait(1.0)

	# booklet opens on the desk and its page buttons work
	wb.read_book()
	await wait(1.0)
	if wb.booklet.usable():
		var at_page: int = wb.booklet.page
		wb.booklet.reader._action("Next")
		check(wb.booklet.is_open() and wb.booklet.page > at_page, "Next in the illustrated booklet (%d -> %d)" % [at_page, wb.booklet.page])
	else:
		var page: int = wb.manual.index
		var nx: Rect2 = wb.manual._next.get_global_rect()
		var at: Vector2 = nx.get_center() / Vector2(Workbench.BOOK_PX) - Vector2(0.5, 0.5)
		wb._click_page(wb._spread.global_transform * Vector3(at.x * Workbench.BOOK.x, 0, at.y * Workbench.BOOK.y))
		await wait(0.55)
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
	await wait(0.55)
	check((piece.global_position - tray.global_position).distance_to(rel) < 0.3, "organizer carries its pieces")
	tray.set_held(false)
	wb._unstow_all()
	await wait(1.0)

	# a runner left in the box is put away with the cover, and comes back
	var rn: PhysObj = wb._objs.values().filter(func(o): return o.kind == "runner")[0]
	var roster := []
	for o in wb._objs.values():
		if o.kind == "runner":
			roster.append("%s binned=%s stowed=%s vis=%s" % [o.uid, o.has_meta("binned"), o.has_meta("stowed"), o.visible])
	print("DIAG runners: station was %s; %s" % [st.uid, roster])
	# clear the empty bags and booklet out first: teleporting a runner on top of them makes the physics engine fling
	# one over the rim, and the cover then rightly refuses to close
	for o in wb._objs.values():
		if (o.kind == "bag" or o.kind == "manual") and wb._within(wb._objs["box"], o.global_position):
			o.global_position = Vector3(20 + 0.5 * randf(), 3.0, 14)
			o.rest()
	rn.global_position = wb._objs["box"].global_position + Vector3(0, 1.5, 0)
	await wait(0.6)
	var lid: PhysObj = wb._objs["lid"]
	lid.global_transform = wb._objs["box"].global_transform * Transform3D(Basis.IDENTITY, Vector3(0, 2.7, 0))
	var blk: PhysObj = wb._obstruction()
	check(blk == null, "nothing sticks out of the box (%s)" % ("" if blk == null else blk.uid))
	check(wb._try_close(lid), "cover accepted over the box")
	await wait(1.2)
	if not (wb.lid_on and rn.has_meta("stowed") and not rn.visible):
		printerr("DIAG cover: lid_on %s runner %s at %s box at %s within %s stowed %s visible %s binned %s" % [wb.lid_on, rn.uid, rn.global_position, wb._objs["box"].global_position, wb._within(wb._objs["box"], rn.global_position), rn.has_meta("stowed"), rn.visible, rn.has_meta("binned")])
	check(wb.lid_on and rn.has_meta("stowed") and not rn.visible, "cover slid on and stows the contents")

	# lifting the cover: straight up until clear of the walls, only then sideways
	var up: PhysObj = wb.take_lid()
	var start := up.global_position
	var bx_at: Vector3 = wb._objs["box"].global_position
	var p := start
	var side_low := false
	for i in 200:
		p = wb._guide_lid(p, p.lerp(start + Vector3(-40, 0, 0), 0.2), 1.0 / 60.0)
		if absf(p.x - start.x) > 0.01 and p.y < bx_at.y + wb.box.box_h + wb._lid_mid():
			var in_box: Vector3 = (wb._objs["box"] as Node3D).global_transform.affine_inverse() * p           # the box may stand turned
			side_low = side_low or (absf(in_box.x) < wb.box.lid_size().x and absf(in_box.z) < wb.box.lid_size().z)
	check(not side_low and p.x < start.x - 10.0, "cover clears the walls before moving sideways")
	up.global_position = Vector3(-24, 6, 14)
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
		await wait(0.55)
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
		await wait(0.55)
	check(wb._clusters().size() == 1, "one model at the end, got %d pieces" % wb._clusters().size())
	check(wb.step_done(kit.steps().size() - 1), "booklet marks the last step done")
	wb.display_model()
	await wait(1.0)
	check(wb.done and kit.is_complete(), "kit complete")
	main.queue_free()
	await wait(0.55)

	# leave the player's own saves as they were
	DirAccess.remove_absolute(ProjectSettings.globalize_path(path))
	for pair in [[path, had], ["user://save.json", eco]]:
		if pair[1] != "":
			var f := FileAccess.open(pair[0], FileAccess.WRITE)
			f.store_string(pair[1])
	print("WORKBENCH %s" % ("PASS" if ok else "FAIL"))
	quit(0 if ok else 1)
