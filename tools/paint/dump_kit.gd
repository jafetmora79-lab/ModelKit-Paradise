extends SceneTree
## Prints the module list of a kit as the game sees it (after PartMerge / VerifiedGraph). Usage: godot --headless -s tools/paint/dump_kit.gd -- lion
func _init() -> void:
	var id := "lion"
	for a in OS.get_cmdline_user_args():
		id = a
	var d := KitDefs.pipeline_data(id)
	print("keys ", d.keys())
	print("modules ", (d["modules"] as Dictionary).size(), " order ", d.get("assembly_order"))
	var by := {}
	for p in d["modules"]:
		by[d["modules"][p]] = by.get(d["modules"][p], 0) + 1
	print(by)
	for p in d["modules"]:
		print(p, " -> ", d["modules"][p])
	quit()
