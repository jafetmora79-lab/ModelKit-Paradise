extends SceneTree
## Offline bake of the bag drapes (BagDrape) from the real runner geometry. Writes assets/bags/<kit>.res.
##   godot --headless --path . -s tools/bake_bags.gd [-- kit ...]      (all kits by default)
## Re-run after changing runners, bags or BagDrape. Does not touch save files.


func _initialize() -> void:
	_run()


func _run() -> void:
	var defs = load("res://scripts/kit_defs.gd")
	var kits: Array = Array(OS.get_cmdline_user_args())
	if kits.is_empty():
		kits = Array(defs.get("IDS"))
	DirAccess.make_dir_recursive_absolute("res://assets/bags")
	for kid in kits:
		defs.set("selected", kid)
		var main = load("res://scenes/main.tscn").instantiate()
		root.add_child(main)
		var waited := 0.0
		while main.get("wf") == null and waited < 60.0:
			await create_timer(0.25).timeout
			waited += 0.25
		await create_timer(0.5).timeout
		var box = main.wf.box
		var res = load("res://scripts/bag_drape.gd").new()
		var start := Time.get_ticks_msec()
		for i in box.bags_def.size():
			res.bags.append(box.drape_bag(i))
		var err := ResourceSaver.save(res, "res://assets/bags/%s.res" % kid, ResourceSaver.FLAG_COMPRESS)
		print(kid, " bags=", res.bags.size(), " ms=", Time.get_ticks_msec() - start, " err=", err)
		main.queue_free()
		await process_frame
	quit()
