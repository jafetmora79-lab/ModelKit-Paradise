extends SceneTree
func _initialize() -> void:
	_run()


func _run() -> void:
	var main: Node = load("res://scenes/main.tscn").instantiate()
	root.add_child(main)
	await create_timer(3.0).timeout
	for l in main.find_children("*", "Light3D", true, false):
		var L := l as Light3D
		if L.visible and L.shadow_enabled:
			var r := -1.0
			if L is OmniLight3D:
				r = (L as OmniLight3D).omni_range
			elif L is SpotLight3D:
				r = (L as SpotLight3D).spot_range
			print("LIGHT ", L.get_class(), " ", L.get_path(), " range ", r, " energy ", L.light_energy, " mask ", L.light_cull_mask)
	quit()
