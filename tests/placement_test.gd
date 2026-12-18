extends SceneTree
## Box placement: standard footprint, lid nested under the open box (and back), parking needs the cabinet. Headless.
##   godot --headless -s tests/placement_test.gd -- wolf
var fails := 0
func check(ok: bool, what: String) -> void:
	print(("PASS  " if ok else "FAIL  ") + what)
	if not ok:
		fails += 1
func _initialize() -> void:
	_run()
func wait(s: float) -> void:
	await create_timer(s).timeout
func _run() -> void:
	var id: String = OS.get_cmdline_user_args()[0] if OS.get_cmdline_user_args().size() > 0 else "wolf"
	await process_frame
	KitDefs.selected = id
	DirAccess.remove_absolute(ProjectSettings.globalize_path("user://build_%s.json" % id))
	var main: Node = load("res://scenes/main.tscn").instantiate()
	root.add_child(main)
	var t := 0
	while (main.get("wf") == null or main.wf.box == null) and t < 3000:
		await process_frame
		t += 1
	await wait(1.0)
	var wb: Workbench = main.wf
	var b: BoxScene = wb.box
	check(absf(b.box_w - BoxScene.STD_W) < 0.01 and absf(b.box_d - BoxScene.STD_D) < 0.01, "standard footprint %.1f x %.1f cm" % [b.box_w * 2.25, b.box_d * 2.25])
	check(b.lid_size().x * 2.25 < 42.5 and b.lid_size().z * 2.25 < 30.0, "lid stays within 42 x 30 cm")
	wb.choose_finish("prepainted")
	await wait(0.5)
	var lid: PhysObj = wb.take_lid()
	lid.global_position = Vector3(-30, 3, 10)
	await wait(1.5)
	var bx: PhysObj = wb._objs["box"]
	wb.toggle_nest()
	check(wb.lid_nested and lid.anchored, "nest flag set and the cover is pinned")
	await wait(2.0)
	check(lid.global_basis.y.y < -0.9, "cover lies upside down (up.y %.2f)" % lid.global_basis.y.y)
	var rel := bx.global_position - lid.global_position
	check(absf(rel.x) < 0.3 and absf(rel.z) < 0.3, "box centred in the cover (%.2f, %.2f)" % [rel.x, rel.z])
	check(bx.global_position.y > lid.global_position.y - b.lid_size().y / 2.0 and bx.global_position.y < lid.global_position.y + 1.0, "box sits down inside the cover (dy %.2f)" % rel.y)
	wb.toggle_nest()
	await wait(1.0)
	check(not wb.lid_nested and not lid.anchored and lid.global_basis.y.y > 0.9, "cover comes back upright beside the box")
	wb.toggle_park_box()
	check(not wb.box_parked, "parking needs the rolling cabinet and a closed box")
	print("placement_test (%s): %s" % [id, "PASS" if fails == 0 else "FAIL"])
	quit(fails)
