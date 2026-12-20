extends SceneTree
## Lists the kits whose painting data (assets/paint/<kit>/) no longer matches the kit's geometry, UVs, module split or albedo
## pixels. Prints "STALE <kit> <reason>" per outdated kit and "CURRENT <kit>" per good one; exit code 1 if any is stale.
##   godot --headless --path . -s tools/paint/stale_kits.gd
## tools/paint/rollout.sh --stale regenerates exactly these (single command: tools/paint/regenerate.sh).
func _init() -> void:
	var bad := 0
	var d := DirAccess.open("res://assets/paint")
	var ids: Array = []
	if d != null:
		for n in d.get_directories():
			ids.append(n)
	ids.sort()
	for id in ids:
		var inp := PaintData.inputs_for(id)
		if PaintData.load_for(id, inp["modules"], inp["meshes"], inp["tex"]) == null:
			print("STALE ", id, " ", PaintData.last_error)
			bad += 1
		else:
			print("CURRENT ", id)
	quit(1 if bad > 0 else 0)
