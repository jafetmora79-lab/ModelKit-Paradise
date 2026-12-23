extends SceneTree
## The shop's table of finished sizes matches the kits, and nothing waits for a download outside the web build.
##   godot --headless --path . -s tests/kit_packs_test.gd
func _initialize() -> void:
	await process_frame
	var market := load("res://scripts/os/app_market.gd") as GDScript
	var sizes: Dictionary = market.get_script_constant_map()["SIZES"]
	var ok := true
	for id in KitDefs.IDS:
		var m := ModelView.build({"kit": id, "colors": {}})
		var d: Vector3 = (m.get_meta("box") as AABB).size
		m.free()
		if not sizes.has(id) or (sizes[id] as Vector3).distance_to(d) > 0.02:
			print("FAIL size of %s is %s" % [id, d])
			ok = false
		if not ModelView.KitPacks.has(id) or not ModelView.KitPacks.has(ModelView.KitPacks.booklet(id)):
			print("FAIL %s counts as missing" % id)
			ok = false
	print("KIT PACKS PASS" if ok else "KIT PACKS FAIL")
	quit(0 if ok else 1)
