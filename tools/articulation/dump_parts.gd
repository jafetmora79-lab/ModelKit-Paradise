extends SceneTree
## Dumps per-part module + scene-space AABB for every kit to work/artic/dump.json (tool, not shipped).
func _initialize() -> void:
	_run()
func _run() -> void:
	await process_frame
	var out := {}
	var only := OS.get_cmdline_user_args()                  # optional: kit ids to dump (default: all)
	for id in KitDefs.IDS:
		if only.size() > 0 and not only.has(id):
			continue
		var d := KitDefs.get_def(id)
		var scene := (load(d["assembled"]) as PackedScene).instantiate() as Node3D
		var parts := {}
		for n in scene.find_children("*", "MeshInstance3D", true, false):
			var mi := n as MeshInstance3D
			var t := mi.transform
			var p := mi.get_parent()
			var direct := p == scene
			while p != null and p != scene and p is Node3D:
				t = (p as Node3D).transform * t
				p = p.get_parent()
			var a: AABB = t * mi.get_aabb()
			var mod := String((d["module_fn"] as Callable).call(String(mi.name)))
			parts[String(mi.name)] = {"m": mod, "p": [a.position.x, a.position.y, a.position.z], "s": [a.size.x, a.size.y, a.size.z], "direct": direct,
				"id": t.basis.is_equal_approx(Basis.IDENTITY) and t.origin.is_zero_approx()}
		out[id] = parts
		scene.free()
	var f := FileAccess.open("C:/Users/Themo/Documents/ModelKit-Paradise/work/artic/dump.json", FileAccess.WRITE)
	f.store_string(JSON.stringify(out))
	f.close()
	print("DUMPED ", out.size())
	quit()
