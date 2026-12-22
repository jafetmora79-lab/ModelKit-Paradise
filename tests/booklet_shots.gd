extends SceneTree
## In-game screenshots of the illustrated booklet (needs a window):
##   godot --rendering-method gl_compatibility --resolution 1920x1080 --path . -s tests/booklet_shots.gd -- <kit> <out dir> [unpainted]


func wait(s: float) -> void:
	await create_timer(s).timeout


func _initialize() -> void:
	_run()


func _shot(name: String, dir: String) -> void:
	await wait(0.4)
	await RenderingServer.frame_post_draw
	root.get_texture().get_image().save_png(dir.path_join(name + ".png"))


func _run() -> void:
	var args := OS.get_cmdline_user_args()
	var id: String = args[0] if args.size() > 0 else "rex"
	var dir: String = args[1] if args.size() > 1 else "user://shots"
	var finish := "unpainted" if args.has("unpainted") else "prepainted"
	DirAccess.make_dir_recursive_absolute(dir)
	DirAccess.remove_absolute(ProjectSettings.globalize_path("user://build_%s.json" % id))
	await process_frame
	KitDefs.selected = id
	root.set_meta("title_seen", true)
	var m: Node = load("res://scenes/main.tscn").instantiate()
	root.add_child(m)
	await wait(3.0)
	var wb: Workbench = m.wf
	var b := wb.booklet
	wb.choose_finish(finish)
	wb.take_lid()
	wb.take_manual()
	await wait(0.5)
	wb.read_book()
	await wait(0.6)
	var tag := "%s_%s" % [id, finish]
	await _shot("%s_1_opens_at_step" % tag, dir)
	b.reader.go(1)
	await _shot("%s_2_cover" % tag, dir)
	b.reader.go(2)
	await _shot("%s_3_inventory" % tag, dir)
	b.reader.go(b.page_of_step(wb.kit.steps().size() / 2))
	await _shot("%s_4_assembly_spread" % tag, dir)
	b.reader._zoom(2.4, b.reader.size * Vector2(0.3, 0.45))
	await _shot("%s_5_zoomed" % tag, dir)
	b.reader._action("Fit")
	wb._locate_part(String(wb.def["numbers"][wb.kit.parts.keys()[3]]))
	await _shot("%s_6_part_clicked" % tag, dir)
	b.reader.go(b.page_of_step(-1))
	await _shot("%s_7_final_inspection" % tag, dir)
	print("SHOTS ", tag)
	quit()
