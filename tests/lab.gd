extends SceneTree
## Controlled render lab (same world, light, camera for every stage):
##   xvfb-run godot --rendering-method gl_compatibility --resolution 1100x700 --path . -s tests/lab.gd -- <glb|game> <out.png> [res://model.glb]
var main: Node
func _initialize() -> void:
	var a := OS.get_cmdline_user_args()
	KitDefs.selected = (OS.get_environment("LABKIT") if OS.get_environment("LABKIT") != "" else "rhino")
	main = load("res://scenes/main.tscn").instantiate()
	root.add_child(main)
	_run(a)

func _run(a: PackedStringArray) -> void:
	await process_frame
	await process_frame
	for c in main.get_children():
		if c is CanvasLayer: c.visible = false
	var kit: Node = main.get("kit")
	if a[0] == "glb":
		kit.queue_free()
		var inst: Node3D = (load(a[2]) as PackedScene).instantiate()
		inst.rotation.y = PI if a.size() > 3 and a[3] == "orig" else 0.0
		inst.scale = Vector3.ONE * (10.0 if a.size() > 3 and a[3] == "orig" else 1.0)
		inst.position = Vector3(0, 3.42 if a.size() > 3 and a[3] == "orig" else 0.0, 0)
		if OS.get_environment("LABSCALE") != "":           # other kits: the export's scale and floor offset (tools/mecha/nf_export.py)
			inst.scale = Vector3.ONE * float(OS.get_environment("LABSCALE"))
			inst.position.y = float(OS.get_environment("LABY"))
		main.add_child(inst)
	else:
		kit.auto_place_all()
		for n in kit.get("pads_root") if false else []: pass
		kit.set_paint_enabled(true)
		for i in 6: kit.debug_finish_coat()
	for i in (120 if a[0] == "game" else 4): await process_frame
	var rig: Node3D = main.get("rig")
	rig.set("target", Vector3(0, float(OS.get_environment("LABTY")) if OS.get_environment("LABTY") != "" else 3.0, 0)); rig.set("distance", 9.0)
	rig.set("yaw", PI + 0.7); rig.set("pitch", 0.22)
	for i in 8: await process_frame
	get_root().get_texture().get_image().save_png(a[1])
	quit()
