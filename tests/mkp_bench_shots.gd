extends SceneTree
## Bench box (closed, then lid lifted) and the storage shelves, real game, isolated save:  -s tests/mkp_bench_shots.gd -- <out dir> <kit>
func _initialize() -> void:
	_run()
func _run() -> void:
	var a := OS.get_cmdline_user_args(); var out: String = a[0]; var kit: String = a[1]
	KitDefs.selected = kit
	var main: Node = load("res://scenes/main.tscn").instantiate(); root.add_child(main)
	await create_timer(2.5).timeout
	root.get_viewport().get_texture().get_image().save_png("%s/bench_%s_0.png" % [out, kit])
	var wb = main.wf
	if wb != null and wb.has_method("take_lid"):
		wb.take_lid(); await create_timer(2.0).timeout
	root.get_viewport().get_texture().get_image().save_png("%s/bench_%s_1.png" % [out, kit])
	var hub: StationHub = main.hub; hub.to_bench(); hub.show_room(); hub.go("shelves"); await create_timer(1.8).timeout
	root.get_viewport().get_texture().get_image().save_png("%s/shelves.png" % out)
	print("BENCH_DONE"); quit(0)
