extends SceneTree
## Workflow on the pipeline kits (rhino, lion, scorpion), engine run under Xvfb: unbox -> booklet -> bag 1 -> clip + build step 1 -> page turn,
## and every manual page renders. Usage: ... -s tests/workflow_kits_test.gd -- rhino lion scorpion   (SHOTDIR=dir for screenshots)
var main: Node3D
var kit: Kit
var wf: Workflow
var fails: Array = []


func _initialize() -> void:
	_run()


func _w(sec: float) -> void:
	await create_timer(sec).timeout


func _shot(name: String) -> void:
	var dir := OS.get_environment("SHOTDIR")
	if dir == "":
		return
	await process_frame
	await process_frame
	root.get_texture().get_image().save_png(dir + "/" + name + ".png")


func _check(ok: bool, what: String) -> void:
	print(("ok   " if ok else "FAIL ") + what)
	if not ok:
		fails.append(what)


func _click_obj(world: Vector3) -> void:
	var cam: Camera3D = main.rig.camera
	var p: Vector2 = cam.unproject_position(world)
	_check(wf.click_world(cam, p), "click hit at %s" % str(p.snapped(Vector2.ONE)))


func _build_step(si: int) -> void:
	var m: Kit.Mod = kit.steps()[si]
	var names: Array = m.part_names.duplicate()
	for k in names:
		var mi := kit.parts[k] as MeshInstance3D
		if kit.can_clip(mi):
			kit.snip(mi)
	await _w(0.6)
	wf.go_view("main", true)
	await _w(0.8)
	var seated := 0
	for k in names:
		var mi := kit.parts[k] as MeshInstance3D
		if kit.placed[k]:
			seated += 1
			continue
		kit.begin_drag(mi, main.rig.camera, main.rig.camera.unproject_position(kit.part_center(mi)))
		kit.auto_align_held()
		await _w(0.4)
		mi.global_position += kit.piece_target(k).origin - mi.global_transform.origin
		kit._want = kit.part_center(mi)
		if kit.end_drag():
			seated += 1
		await _w(0.4)
	_check(seated == names.size(), "step %d (%s): %d/%d seated" % [si + 1, m.name, seated, names.size()])
	_check(m.unit != null and absf(m.pad_pos.z - wf.prep_center.z) < 8.0, "step %d: %s built on the work mat next to the prepared parts" % [si + 1, m.name])
	wf.go_view("main", true)
	await _w(0.6)
	var u := m.unit
	kit.begin_drag(u, main.rig.camera, main.rig.camera.unproject_position(u.global_position))
	kit.auto_align_held()
	await _w(0.4)
	u.global_position = m.center
	kit._want = m.center
	_check(kit.end_drag(), "step %d: %s installed on the model" % [si + 1, m.name])
	await _w(0.6)


func _open_bags(si: int) -> void:
	for bi in wf._needed_bags(kit.steps()[si]):
		if wf.box.bag_state[bi] == "open":
			continue
		wf.go_view("box", true)
		await _w(1.0)
		if wf.box.bag_state[bi] == "box":
			_click_obj(wf.box._bags[bi].global_position)
			await _w(1.6)
		_click_obj(wf.box._bags[bi].global_position)
		await _w(2.2)
		_check(wf.box.bag_state[bi] == "open", "bag %d opened for step %d" % [bi + 1, si + 1])


func _kit(id: String) -> void:
	print("=== ", id)
	var sp := "user://build_%s.json" % id
	if FileAccess.file_exists(sp):
		DirAccess.remove_absolute(ProjectSettings.globalize_path(sp))
	if main != null:
		main.queue_free()
		await process_frame
	KitDefs.selected = id
	main = (load("res://scenes/main.tscn") as PackedScene).instantiate()
	root.add_child(main)
	await _w(0.6)
	kit = main.kit
	wf = main.wf
	_check(kit.workflow and kit.flat_layout and wf != null, "workflow on")
	_check(wf.finish == "" and wf._ask != null, "new kit asks for the finish")
	wf.choose_finish("prepainted")
	var textured := true
	for k in kit.parts:
		textured = textured and (kit.parts[k] as MeshInstance3D).material_override == null
	_check(textured, "pre-painted parts keep their original material")
	var ids := {}
	for k in kit.parts:
		ids[kit.def["numbers"][k]] = true
	_check(ids.size() == kit.total(), "%d unique part IDs for %d parts" % [ids.size(), kit.total()])
	var vis := 0
	for k in kit.parts:
		if (kit.parts[k] as MeshInstance3D).visible:
			vis += 1
	_check(vis == 0, "nothing on the mat before a bag is opened")
	await _w(0.8)
	await _shot(id + "_01_box")
	_click_obj(wf.box.global_position + Vector3(0, 6.0, 0))
	await _w(1.6)
	_check(wf.box.lid_open, "lid lifted")
	_click_obj(wf.box.booklet_world_pos())
	await _w(1.6)
	_check(wf.box.booklet_taken and wf.manual.visible, "booklet open")
	# render every page of the booklet
	var n := wf.manual.pages.size()
	for pi in n:
		wf.manual.goto_page(pi)
		await _w(0.35)
		if pi == 1 or pi == 2 or pi == 3 or pi == 4 or pi == 5 or pi == n - 1:
			await _w(2.0)
			await _shot("%s_page%02d" % [id, pi])
	_check(n >= 3 + kit.steps().size() + 1, "%d booklet pages for %d steps" % [n, kit.steps().size()])
	wf.manual.goto_page(wf.manual.page_for_step(0))
	await _w(1.0)
	wf.toggle_manual()
	wf.go_view("box", true)
	await _w(1.0)
	await _open_bags(0)
	await _shot(id + "_runners")
	await _build_step(0)
	_check(wf.step_done(0), "step 1 complete")
	wf.manual.docked = false
	wf.open_manual(wf.manual.page_for_step(0))
	await _w(1.0)
	wf.manual.turn(1)
	await _w(1.2)
	_check(wf.active_step == 1, "page turn unlocks step 2")
	wf.manual.close_book()
	await _open_bags(1)
	await _build_step(1)
	await _shot(id + "_after_step2")


func _run() -> void:
	var ids: Array = OS.get_cmdline_user_args()
	if ids.is_empty():
		ids = ["rhino", "lion", "scorpion"]
	for id in ids:
		await _kit(String(id))
	print("RESULT ", "PASS" if fails.is_empty() else "FAIL " + str(fails))
	quit()
