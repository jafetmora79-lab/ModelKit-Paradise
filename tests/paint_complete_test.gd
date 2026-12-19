extends SceneTree
## A kit chosen "unpainted" is not complete (no card, no payout, no rating) until it is painted. Run on a COPY (clears the wolf build):
##   godot --headless --path . -s tests/paint_complete_test.gd
var ok := true


func check(c: bool, what: String) -> void:
	print(("ok   " if c else "FAIL ") + what)
	if not c:
		ok = false


func wait(s: float) -> void:
	await create_timer(s).timeout


func _initialize() -> void:
	_run()


func _run() -> void:
	KitDefs.selected = "wolf"
	DirAccess.remove_absolute(ProjectSettings.globalize_path("user://build_wolf.json"))
	await process_frame
	var main: Node = load("res://scenes/main.tscn").instantiate()
	root.add_child(main)
	await wait(0.8)
	var wb: Workbench = main.wf
	var kit: Kit = main.kit
	wb.choose_finish("unpainted")
	wb.take_lid()
	wb.take_manual()
	for k in kit.parts:
		for gi in (kit._gates.get(k, []) as Array).size():
			if not kit.cut[k]:
				kit.clip_gate(k, gi)
	await wait(2.5)
	var guard := 0
	while wb._clusters().size() > 1 and guard < 200:
		guard += 1
		var merged := false
		for a in wb._clusters():
			for b in wb._clusters():
				if a != b and not wb.asm.between(a.get_meta("members"), b.get_meta("members")).is_empty():
					wb.merge(a, b, wb.asm.between(a.get_meta("members"), b.get_meta("members"))[0])
					merged = true
					break
			if merged:
				break
		await wait(0.15)
		if not merged:
			break
	await wait(1.0)
	check(wb._clusters().size() == 1, "every part is joined into one model (%d clusters)" % wb._clusters().size())
	check(kit.paint_pending(), "paint is still pending")
	check(not wb._celebrated, "no completion while the paint is pending")
	check(wb._panel == null, "no score card while the paint is pending")
	wb.display_model()
	await wait(0.6)
	check(wb.done and not wb._celebrated, "displayed, still not complete")
	kit.paint_step = kit.paint_steps().size()          # the last paint step is done
	await wait(1.0)
	check(wb._celebrated and wb._panel != null, "complete and scored once the paint is done")
	print("RESULT ", "PASS" if ok else "FAIL")
	quit(0 if ok else 1)
