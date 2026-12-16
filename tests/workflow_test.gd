extends SceneTree
## Vertical slice of the physical workflow on the wolf (engine, Xvfb): box -> booklet -> bag -> clip -> subassembly -> install -> page turn -> save -> resume.
## Uses the game's own objects (clicks are routed through Workflow.click_world with real ray casts for the box actions).
## xvfb-run -a -s "-screen 0 1280x720x24" godot --rendering-driver opengl3 --resolution 1280x720 --path . -s tests/workflow_test.gd
## SHOTDIR=dir saves screenshots. Prints PASS/FAIL lines.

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
	# a real mouse click on a 3D point, through the same path as the player's click
	var cam: Camera3D = main.rig.camera
	var p: Vector2 = cam.unproject_position(world)
	var ok := wf.click_world(cam, p)
	_check(ok, "click on %s hit something (%s)" % [str(world.snapped(Vector3.ONE * 0.1)), str(p.snapped(Vector2.ONE))])


func _start_main() -> void:
	if main != null:
		main.queue_free()
		await process_frame
	KitDefs.selected = "wolf"
	main = (load("res://scenes/main.tscn") as PackedScene).instantiate()
	root.add_child(main)
	await _w(0.5)
	kit = main.kit
	wf = main.wf


func _run() -> void:
	# fresh start: no old save
	var dirp := ProjectSettings.globalize_path("user://build_wolf.json")
	if FileAccess.file_exists("user://build_wolf.json"):
		DirAccess.remove_absolute(dirp)
	await _start_main()
	print("window ", root.size, " kit parts ", kit.total(), " runners ", kit.runner_nodes.size(), " bags ", wf.box.bags_def.size())
	_check(kit.workflow and kit.flat_layout, "workflow + flat layout on")
	_check(wf.finish == "" and wf._ask != null, "new kit asks pre-painted or unpainted")
	wf.choose_finish("unpainted")
	_check(wf.finish == "unpainted" and (kit.parts["Body_Chest"] as MeshInstance3D).material_override != null, "unpainted parts are plastic")
	# every part has an ID, runners are letters
	var ids := {}
	for k in kit.parts:
		ids[kit.def["numbers"][k]] = true
	_check(ids.size() == 27, "27 unique permanent part IDs")
	await _w(1.0)
	await _shot("01_box_closed")
	_check(not wf.box.lid_open and wf.view == "box", "starts in box view, lid closed")
	# nothing on the mat yet
	var vis := 0
	for k in kit.parts:
		if (kit.parts[k] as MeshInstance3D).visible:
			vis += 1
	_check(vis == 0, "no parts visible before the bags are opened (%d)" % vis)
	_click_obj(wf.box.global_position + Vector3(0, 6.0, 0))
	await _w(1.6)
	await _shot("02_lid_off")
	_check(wf.box.lid_open, "lid lifted")
	_click_obj(wf.box.booklet_world_pos())
	await _w(1.6)
	_check(wf.box.booklet_taken, "booklet taken out")
	_check(wf.manual.visible and not wf.manual.docked, "manual opened full size")
	await _w(1.5)
	await _shot("03_manual_cover")
	wf.manual.turn(1)
	await _w(1.2)
	wf.manual.turn(1)
	await _w(1.5)
	await _shot("04_manual_runners")
	wf.manual.goto_page(wf.manual.page_for_step(0))
	await _w(2.5)
	await _shot("05_manual_step1")
	_check(kit.step_gate != null and kit.step_gate.name == "Body", "page 1 gates the Body step")
	# clipping before the bag is open must be refused
	var chest := kit.parts["Body_Chest"] as MeshInstance3D
	_check(not kit.can_clip(chest), "cannot clip a runner that is still in its sealed bag")
	wf.toggle_manual()   # -> docked
	await _w(0.5)
	# take bag 1 out, tear it open
	wf.go_view("box", true)
	await _w(1.0)
	_click_obj(wf.box._bags[0].global_position)
	await _w(1.6)
	_check(wf.box.bag_state[0] == "table", "bag 1 taken out of the box")
	await _shot("06_bag_on_table")
	_click_obj(wf.box._bags[0].global_position)
	await _w(2.2)
	_check(wf.box.bag_state[0] == "open", "bag 1 torn open")
	_check(kit.runner_open.values().has(true), "runners dropped on the cutting mat")
	await _w(1.0)
	await _shot("07_runners_on_mat")
	_check(wf.view == "runners", "camera went to runner view")
	# clip the three body pieces (only these are allowed on page 1)
	var clipped := 0
	for k in ["Body_Chest", "Body_Mid", "Body_Rear"]:
		var mi := kit.parts[k] as MeshInstance3D
		if kit.can_clip(mi) and kit.snip(mi):
			clipped += 1
	_check(clipped == 3, "clipped the 3 page-1 pieces")
	var head_piece := kit.parts["Head_Skull"] as MeshInstance3D
	_check(not kit.can_clip(head_piece), "later-step piece (Head_Skull) is not clippable yet")
	await _w(1.0)
	await _shot("08_prepared_tray")
	# build the body: drag each piece to its place with the hand mechanics (auto-align assist)
	wf.go_view("sub", true)
	await _w(1.0)
	var bm := kit.mod_of["Body_Chest"] as Kit.Mod
	var tray_c: Vector3 = wf.prep_center
	_check(not bm.in_place and absf(bm.pad_pos.x - tray_c.x) < 1.0 and absf(bm.pad_pos.z - tray_c.z) < 7.0, "body is assembled on the work mat, beside the prepared parts (%s vs tray %s)" % [str(bm.pad_pos.snapped(Vector3.ONE * 0.1)), str(tray_c.snapped(Vector3.ONE * 0.1))])
	for k in ["Body_Chest", "Body_Mid", "Body_Rear"]:
		var mi := kit.parts[k] as MeshInstance3D
		kit.begin_drag(mi, main.rig.camera, main.rig.camera.unproject_position(kit.part_center(mi)))
		kit.auto_align_held()
		await _w(0.4)
		mi.global_position += kit.piece_target(k).origin - mi.global_transform.origin
		kit._want = kit.part_center(mi)
		kit.end_drag()
		await _w(0.5)
	_check(bm.unit != null and not bm.attached, "body subassembly finished on the work mat")
	wf.go_view("main", true)
	await _w(0.8)
	var bu := bm.unit
	kit.begin_drag(bu, main.rig.camera, main.rig.camera.unproject_position(bu.global_position))
	kit.auto_align_held()
	await _w(0.4)
	bu.global_position = bm.center
	kit._want = bm.center
	_check(kit.end_drag(), "body carried to the model stand")
	await _w(0.8)
	_check(kit.current_module() != null and kit.current_module().name == "Head", "Body installed, model advances")
	await _shot("09_body_done")
	# the manual now shows the step as done; turn the page
	wf.manual.docked = false
	wf.open_manual(wf.manual.page_for_step(0))
	await _w(1.5)
	await _shot("10_page_done_stamp")
	_check(wf.step_done(0), "step 1 marked complete")
	_check(kit.step_gate.name == "Body", "still gated to page 1 until the page is turned")
	wf.manual.turn(1)
	await _w(1.2)
	_check(wf.active_step == 1 and kit.step_gate.name == "Head", "turning the page unlocks step 2 (Head)")
	# step 2: head subassembly, same bag
	wf.manual.close_book()
	var hs := 0
	for k in kit.mod_of["Head_Skull"].part_names:
		var mi := kit.parts[k] as MeshInstance3D
		if kit.can_clip(mi) and kit.snip(mi):
			hs += 1
	_check(hs == 3, "clipped the head pieces")
	await _w(0.8)
	for k in kit.mod_of["Head_Skull"].part_names:
		var mi := kit.parts[k] as MeshInstance3D
		kit.begin_drag(mi, main.rig.camera, main.rig.camera.unproject_position(kit.part_center(mi)))
		kit.auto_align_held()
		await _w(0.4)
		mi.global_position += kit.piece_target(k).origin - mi.global_transform.origin
		kit._want = kit.part_center(mi)
		kit.end_drag()
		await _w(0.5)
	var head := kit.mod_of["Head_Skull"] as Kit.Mod
	_check(head.unit != null, "head subassembly built on its pad")
	await _shot("11_head_unit")
	# install on the model
	var u := head.unit
	kit.begin_drag(u, main.rig.camera, main.rig.camera.unproject_position(u.global_position))
	kit.auto_align_held()
	await _w(0.4)
	u.global_position = head.center
	kit._want = head.center
	_check(kit.end_drag(), "head installed on the model")
	await _w(0.8)
	await _shot("12_head_installed")
	# save, then resume in a fresh scene
	wf.save()
	_check(FileAccess.file_exists("user://build_wolf.json"), "save file written")
	var placed_before := kit.placed_count()
	var attached_before := kit.attached_count()
	await _start_main()
	await _w(1.0)
	_check(kit.placed_count() == placed_before and kit.attached_count() == attached_before, "resumed: %d parts placed / %d modules attached (was %d / %d)" % [kit.placed_count(), kit.attached_count(), placed_before, attached_before])
	_check(wf.box.lid_open and wf.box.booklet_taken and wf.box.bag_state[0] == "open", "resumed: lid, booklet and bag 1 state kept")
	_check(wf.active_step == 2 or wf.active_step == 1, "resumed on the right page (step %d)" % wf.active_step)
	var loose := 0
	for k in kit.parts:
		if kit.cut[k] and not kit.placed[k]:
			loose += 1
	print("clipped-but-unused parts after resume: ", loose)
	var unopened := 0
	for rn in kit.runner_nodes:
		if not kit.runner_open.get(rn, false):
			unopened += 1
	_check(unopened == 4, "4 runners still sealed in bags 2 and 3 (%d)" % unopened)
	await _w(1.0)
	await _shot("13_resumed")
	print("WORKFLOW ", "PASS" if fails.is_empty() else "FAIL " + str(fails))
	quit(0 if fails.is_empty() else 1)
