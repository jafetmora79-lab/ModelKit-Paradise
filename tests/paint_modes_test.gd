extends SceneTree
## Paint It Myself, the other ways a build can start or come back (isolated user dir):
##   godot --headless --path . -s tests/paint_modes_test.gd -- wolf
## pre-painted kit unchanged, legacy unpainted save keeps the classic flow, interrupted build restores, stale paint is dropped
## without losing the build, a fresh build after a cancelled one starts clean (duplicate builds of one kit).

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


func _save_path(id: String) -> String:
	return ProjectSettings.globalize_path("user://build_%s.json" % id)


func _rewrite(id: String, fn: Callable) -> void:
	var d: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(_save_path(id)))
	fn.call(d)
	var f := FileAccess.open(_save_path(id), FileAccess.WRITE)
	f.store_string(JSON.stringify(d))
	f.close()


func _run() -> void:
	create_timer(400.0).timeout.connect(func():
		print("TIMEOUT")
		quit(2))
	var id := "lion"
	for a in OS.get_cmdline_user_args():
		id = a
	SafeSave.remove("user://build_%s.json" % id)
	await process_frame
	# 1. pre-painted kit: no studio, whole-model flow, nothing deferred
	await boot(id)
	var wb: Workbench = main.wf
	wb.choose_finish("prepainted")
	check(wb.studio == null, "pre-painted: no painting studio")
	check(not wb.asm.defer_cross and not main.kit.studio_painted, "pre-painted: every connection open, finish unchanged")
	await boot(id)
	wb = main.wf
	check(wb.studio == null and wb.finish == "prepainted", "pre-painted: reload keeps the classic flow")
	# 2. a build made before this feature (unpainted, no studio record) keeps the classic whole-model paint flow
	SafeSave.remove("user://build_%s.json" % id)
	await boot(id)
	wb = main.wf
	wb.choose_finish("unpainted")
	check(wb.studio != null, "unpainted choice creates the studio")
	wb.save()
	_rewrite(id, func(d): d.erase("studio"))
	await boot(id)
	wb = main.wf
	check(wb.studio == null and wb.finish == "unpainted", "old unpainted save: classic flow, no studio")
	check(not wb.asm.defer_cross, "old unpainted save: no connection is held back")
	# 3. interrupted in the build stage: reload keeps the studio and the held-back connections
	SafeSave.remove("user://build_%s.json" % id)
	await boot(id)
	wb = main.wf
	wb.choose_finish("unpainted")
	wb.save()
	await boot(id)
	wb = main.wf
	check(wb.studio != null and wb.studio.stage == "build" and wb.asm.defer_cross, "interrupted build stage restores")
	# 4. outdated paint (another kit revision) is dropped, the stage and the build survive
	wb.studio.stage = "paint"
	var names: Array = wb.studio.module_names()
	wb.studio.coat(names[0]).fill_all()
	wb.save()
	_rewrite(id, func(d): d["studio"]["rev"] = "0000000000000000")
	await boot(id)
	wb = main.wf
	check(wb.studio != null and wb.studio.stage == "paint", "outdated paint: the painting stage is kept")
	check(not wb.studio.module_finished(names[0]) and wb.studio.stale != "", "outdated paint: cleared with a message (%s)" % wb.studio.stale)
	# 5. cancelled build, then a new build of the same kit starts clean
	SafeSave.remove("user://build_%s.json" % id)
	await boot(id)
	wb = main.wf
	check(wb.studio == null and wb.finish == "", "after a cancelled build the kit starts at the finish choice")
	wb.choose_finish("unpainted")
	check(wb.studio != null and wb.studio.stage == "build" and not wb.studio.module_finished(names[0]), "a new build starts with no old paint")
	SafeSave.remove("user://build_%s.json" % id)
	print("FAILS ", fails)
	quit(1 if fails > 0 else 0)
