extends SceneTree
## Save compatibility of the MagnaFit rollout (run with an isolated APPDATA, it writes user://build_<kit>.json):
##   APPDATA=<empty dir> godot --headless --path . -s tests/magnafit_legacy_test.gd
var fails := 0
func check(ok: bool, what: String) -> void:
	if not ok:
		fails += 1
		print("FAIL  " + what)
func _initialize() -> void:
	await process_frame
	_run()
func _kit_numbers(id: String) -> Dictionary:
	var pair := KitDefs._legacy_pair(id)
	return {"old": JSON.parse_string(pair[0])["numbers"], "new": JSON.parse_string(pair[1])["numbers"]}
func _load(id: String) -> int:
	var def := KitDefs.get_def(id)
	var kit := Kit.new()
	kit.def = def
	root.add_child(kit)
	kit.setup(load(def["assembled"]), load(def["flat"]), Vector3(9, 0.2, 4))
	var n := kit.total()
	kit.queue_free()
	return n
func _run() -> void:
	for id in KitDefs.LEGACY_KITS:
		var path := "user://build_%s.json" % id
		var nums := _kit_numbers(id)
		var old_only: Array = (nums["old"] as Dictionary).keys().filter(func(k): return not (nums["new"] as Dictionary).has(k))
		check(old_only.size() > 0, "%s: legacy data has part ids that the new kit does not" % id)
		KitDefs._legacy_cache.clear()
		if FileAccess.file_exists(path):
			DirAccess.remove_absolute(ProjectSettings.globalize_path(path))
		check(KitDefs.effective_id(id) == id, "%s: clean profile uses the new kit" % id)
		check(_load(id) == (nums["new"] as Dictionary).size(), "%s: new kit loads %d parts" % [id, (nums["new"] as Dictionary).size()])
		# a saved build with old ids
		var f := FileAccess.open(path, FileAccess.WRITE)
		f.store_string(JSON.stringify({"kit_id": id, "objs": {old_only[0]: {}}}))
		f.close()
		KitDefs._legacy_cache.clear()
		check(KitDefs.effective_id(id) == id + "_legacy", "%s: build saved with old part ids keeps the legacy kit" % id)
		check(_load(id) == (nums["old"] as Dictionary).size(), "%s: legacy kit loads %d parts" % [id, (nums["old"] as Dictionary).size()])
		check(String(KitDefs.get_def(id)["assembled"]).contains("_legacy"), "%s: legacy def points at the legacy glb" % id)
		# a saved build that only uses ids present in both versions or new ids does not pin the legacy kit
		var new_only: Array = (nums["new"] as Dictionary).keys().filter(func(k): return not (nums["old"] as Dictionary).has(k))
		f = FileAccess.open(path, FileAccess.WRITE)
		f.store_string(JSON.stringify({"kit_id": id, "objs": {new_only[0] if new_only.size() > 0 else "x": {}}}))
		f.close()
		KitDefs._legacy_cache.clear()
		check(KitDefs.effective_id(id) == id, "%s: build saved with new part ids uses the new kit" % id)
		DirAccess.remove_absolute(ProjectSettings.globalize_path(path))
		KitDefs._legacy_cache.clear()
	print("MAGNAFIT LEGACY TEST ", "PASS" if fails == 0 else "FAIL (%d)" % fails)
	quit(1 if fails > 0 else 0)
