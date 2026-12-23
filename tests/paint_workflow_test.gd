extends SceneTree
## Paint It Myself, engine level (no rendering, isolated user dir):
##   godot --headless --path . -s tests/paint_workflow_test.gd -- lion
## Unpainted choice -> modules built on the mat (final connections refused) -> station -> reload while painting -> return ->
## final connections -> display. With MKP_OWN_WAY=1 set the booth is skipped and the finished model waits in primer. Uses a throwaway build save of the kit; the project uses its own user directory.

var fails := 0
var main: Node


func check(ok: bool, what: String) -> void:
	print(("PASS " if ok else "FAIL ") + what)
	if not ok:
		fails += 1


func wait(s: float) -> void:
	await create_timer(s).timeout


func boot(id: String) -> Node:
	if main != null:
		main.queue_free()
		await wait(0.4)
	KitDefs.selected = id
	main = load("res://scenes/main.tscn").instantiate()
	root.add_child(main)
	await wait(0.6)
	return main


func _initialize() -> void:
	_run()


func merge_within(wb: Workbench, limit := 80) -> int:
	var merges := 0
	while merges < limit:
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
		await wait(0.5)
	return merges


func _run() -> void:
	create_timer(520.0).timeout.connect(func():
		print("TIMEOUT")
		quit(2))
	var id := "lion"
	for a in OS.get_cmdline_user_args():
		id = a
	var path := "user://build_%s.json" % id
	DirAccess.remove_absolute(ProjectSettings.globalize_path(path))
	await process_frame
	await boot(id)
	var wb: Workbench = main.wf
	var kit: Kit = main.kit
	check(PaintStudio.unsupported_reason(wb) == "", "kit supports the studio: " + PaintStudio.unsupported_reason(wb))
	wb.choose_finish("unpainted")
	check(wb.studio != null and wb.studio.stage == "build", "unpainted choice starts the studio workflow")
	check(wb.asm.defer_cross and not kit.paint_enabled, "final connections held back, no whole-model paint step")
	var cross := wb.asm.cross_joints()
	check(cross.size() > 0, "kit has %d connections between modules" % cross.size())
	var j: Dictionary = cross[0]
	check(wb.asm.between({j["a"]: true}, {j["b"]: true}).is_empty(), "an early final snap is refused")
	for m in kit.modules:
		check(wb.asm.module_connected(m.name), "module %s is buildable from internal joints" % m.name)
	# cut everything out
	wb.take_lid()
	wb.take_manual()
	for i in wb.box.bag_state.size():
		wb.take_bag(i)
		wb.box.finish_tear(i)
		for jj in wb.box._bag_proxies[i].size():
			wb.box.take_runner(i, jj, true)
		await wait(0.6)
	for k in kit.parts:
		var gates := (kit._gates.get(k, []) as Array).size()
		for gi in gates:
			if not kit.cut[k]:
				kit.clip_gate(k, gi)
	await wait(2.5)
	check(wb._clusters().size() == kit.parts.size(), "loose parts %d of %d" % [wb._clusters().size(), kit.parts.size()])
	check(not wb.studio_modules_built(), "tray is not ready while modules are unbuilt")
	var merges := await merge_within(wb)
	await wait(0.8)
	check(wb._clusters().size() == kit.modules.size(), "internal snaps built exactly the modules: %d clusters for %d modules (%d snaps)" % [wb._clusters().size(), kit.modules.size(), merges])
	check(wb.studio_modules_built(), "every module is built")
	check(not wb.done and not wb._celebrated, "no completion yet")
	var mod_done := true
	for i in kit.steps().size():
		mod_done = mod_done and wb.step_done(i)
	check(mod_done, "every manual step counts as done without final connections (no deadlock)")
	# stage change
	var coll_before: int = main.col.models.size()
	var ok := wb._hud.find_child("PaintOk", true, false) as Button
	check(ok != null, "all assembled: the time-to-paint popup is up")
	if ok != null:
		ok.pressed.emit()                  # OK takes the modules to the booth
	else:
		wb.studio_transfer()
	await wait(0.6)
	check(wb.studio.stage == "paint", "tray moved to the painting station")
	check(wb._clusters().all(func(o): return o.has_meta("studio_away")), "all modules left the mat")
	check(main.col.models.size() == coll_before, "nothing registered as a finished model")
	check(not wb.studio_return(), "an unfinished tray cannot unlock final assembly")
	# paint two modules fully, one partly; then reload mid-paint
	var all_names: Array = wb.studio.module_names()
	# modules with nothing to paint (only plain parts) are finished from the start: leave them out of the sample
	var names: Array = all_names.filter(func(n): return not (wb.studio.coat(n) as PaintCoat).required().is_empty())
	check(names.size() >= 1, "%d of %d modules need painting" % [names.size(), all_names.size()])
	var partial: String = names[mini(2, names.size() - 1)]
	var filled: Array = names.filter(func(n): return n != partial).slice(0, 2)
	for n in filled:
		wb.studio.coat(n).fill_all()
	var part_coat: PaintCoat = wb.studio.coat(partial)
	var look := PackedInt32Array()
	look.resize(512 * 512)
	look.fill(-1)
	var req := part_coat.required()
	var mid: Array = []
	for k in PaintData.N:
		if part_coat.ref[k] != 0 and part_coat.data.labels[k] == req[0]:
			look[k] = k
			mid.append(k)
	var centre: int = mid[mid.size() / 2]
	part_coat.spray(look, 512, 512, Vector2(centre % 512, centre / 512), 8, 120, req[0])
	var amount_before := part_coat.amount[req[0]]
	wb.save()
	await boot(id)
	wb = main.wf
	kit = main.kit
	check(wb.studio != null and wb.studio.stage == "paint", "reload restores the painting stage")
	check(filled.all(func(n): return wb.studio.module_finished(n)) and not wb.studio.module_finished(partial), "per-module progress restored")
	check(wb.studio.coat(partial).amount[req[0]] == amount_before, "partial coat restored exactly")
	check(wb._clusters().all(func(o): return o.has_meta("studio_away")), "tray still at the station after reload")
	check(wb.asm.defer_cross, "connections still held back while painting")
	check(not wb.studio_return(), "still cannot return with unfinished modules")
	var own := OS.has_environment("MKP_OWN_WAY")
	if own:
		wb.studio.own_way = true
	for n in ([] if own else all_names):
		wb.studio.coat(n).fill_all()
	check(wb.studio.all_finished(), "all modules painted")
	check(wb.studio_return(), "return to workbench unlocks final assembly")
	await wait(0.8)
	check(wb.studio.stage == "final" and not wb.asm.defer_cross and kit.studio_painted == not own, "final stage: connections open, finish as chosen")
	check(wb._clusters().size() == kit.modules.size() and wb._clusters().all(func(o): return o.visible), "modules back on the mat")
	var overlap := 0
	var boxes: Array = []
	for o in wb._clusters():
		boxes.append((o as PhysObj).global_transform * wb._bounds_of(o))
	for a in boxes.size():
		for b in range(a + 1, boxes.size()):
			if (boxes[a] as AABB).intersects(boxes[b]):
				overlap += 1
	check(overlap == 0, "returned modules do not overlap (%d overlapping pairs)" % overlap)
	var outside := 0
	for bx in boxes:
		if not Workbench.MAT.grow(0.6).encloses(Rect2(Vector2((bx as AABB).position.x, (bx as AABB).position.z), Vector2((bx as AABB).size.x, (bx as AABB).size.z))):
			outside += 1
			print("outside mat: ", bx, " mat ", Workbench.MAT)
	check(outside == 0, "returned modules lie on the cutting mat (%d outside)" % outside)
	for k in kit.parts:
		check(own != ((kit.parts[k] as MeshInstance3D).material_override == null), "part %s shows the right finish" % k) if k == kit.parts.keys()[0] else null
	wb.save()
	await boot(id)
	wb = main.wf
	kit = main.kit
	check(wb.studio != null and wb.studio.stage == "final" and not wb.asm.defer_cross, "reload at final assembly keeps the stage")
	var m2 := await merge_within(wb)
	await wait(0.8)
	check(wb._clusters().size() == 1, "existing snapping joins the painted modules (%d snaps, %d clusters)" % [m2, wb._clusters().size()])
	wb.display_model()
	await wait(0.6)
	check(wb.done, "display completes the build")
	if own:
		check(String((main.hub.bench_model().get("art", {}) as Dictionary).get("base", "")) == "primer", "the finished model waits in primer")
	check(wb._celebrated, "completion sequence ran once")
	DirAccess.remove_absolute(ProjectSettings.globalize_path(path))
	print("FAILS ", fails)
	quit(1 if fails > 0 else 0)
