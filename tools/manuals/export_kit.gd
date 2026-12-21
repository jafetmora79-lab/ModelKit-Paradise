extends SceneTree
## Manual data exporter (headless). Loads a kit exactly as the game does and writes what the manual generator needs:
##   godot --headless --path . -s tools/manuals/export_kit.gd -- <kit id> <out dir>
## Writes <out>/<id>/manifest.json (parts, runners, modules, steps, joints, painting) and <out>/<id>/geom.bin (assembled geometry,
## game space, float32 vertices + normals and uint32 indices per part). Nothing in the game is changed.
const FORMAT := 2


func _initialize() -> void:
	await process_frame
	_run()


func _run() -> void:
	var args := OS.get_cmdline_user_args()
	var id: String = args[0] if args.size() > 0 else "wolf"
	var out_dir: String = args[1] if args.size() > 1 else "user://manual_export"
	var def := KitDefs.get_def(id)
	if def.get("workflow", false):
		KitPlan.make(def)
	var kit := Kit.new()
	kit.def = def
	kit.marker_data = JSON.parse_string(def["markers"])
	root.add_child(kit)
	kit.setup(load(def["assembled"]), load(def["flat"]), Vector3(9, 0.2, 4))
	var asm := Assembly.new(kit)
	var nums: Dictionary = def.get("numbers", {})
	var mod_of := {}
	var steps := []
	for m in kit.steps():
		var names := []
		for n in m.part_names:
			names.append(n)
			mod_of[n] = m.name
		steps.append({"module": m.name, "parts": names})
	var parts := {}
	var bin := PackedByteArray()
	var keys: Array = kit.parts.keys()
	keys.sort()
	for k in keys:
		var mi := kit.parts[k] as MeshInstance3D
		var xf: Transform3D = kit.targets[k]
		var vs := PackedVector3Array()
		var ns := PackedVector3Array()
		var idx := PackedInt32Array()
		for s in mi.mesh.get_surface_count():
			var arr := mi.mesh.surface_get_arrays(s)
			var v: PackedVector3Array = arr[Mesh.ARRAY_VERTEX]
			var n: PackedVector3Array = arr[Mesh.ARRAY_NORMAL] if arr[Mesh.ARRAY_NORMAL] != null else PackedVector3Array()
			var ix = arr[Mesh.ARRAY_INDEX]
			var base := vs.size()
			for i in v.size():
				vs.append(xf * v[i])
				ns.append((xf.basis * (n[i] if i < n.size() else Vector3.UP)).normalized())
			if ix == null or (ix as PackedInt32Array).is_empty():
				for i in v.size():
					idx.append(base + i)
			else:
				for i in (ix as PackedInt32Array):
					idx.append(base + i)
		var bb := AABB()
		for i in vs.size():
			bb = AABB(vs[i], Vector3.ZERO) if i == 0 else bb.expand(vs[i])
		var off := bin.size()
		bin.append_array(vs.to_byte_array())
		bin.append_array(ns.to_byte_array())
		bin.append_array(idx.to_byte_array())
		var num := String(nums.get(k, ""))
		parts[k] = {"number": num, "runner": num.substr(0, 1), "module": mod_of.get(k, ""), "offset": off, "verts": vs.size(), "tris": idx.size() / 3,
			"bbox": [bb.position.x, bb.position.y, bb.position.z, bb.size.x, bb.size.y, bb.size.z]}
	var joints := []
	for j in asm.joints:
		joints.append({"a": j["a"], "b": j["b"], "point": _v(j["point"]), "dir": _v(j["dir"]), "kind": j.get("kind", ""),
			"physical": bool(j.get("physical", false)), "clearance": float(j.get("clearance", 0.0))})
	var runners := {}
	for r in kit.runner_parts:
		runners[String(r)] = kit.runner_parts[r]
	var paint := []
	for p in kit.paint_steps():
		paint.append({"name": p["name"], "prefix": p["prefix"]})
	var colors := []
	if PaintData.has_data(id):
		var pj = JSON.parse_string(FileAccess.get_file_as_string(PaintData.dir_of(id) + "paint.json"))
		if pj is Dictionary:
			colors = pj.get("colors", [])
	var man := {
		"format": FORMAT, "id": id, "title": def.get("title", id), "designation": def.get("designation", ""), "collection": def.get("collection", ""),
		"difficulty": def.get("difficulty", ""), "kit_index": KitDefs.IDS.find(id) + 1, "legacy_kit": bool(def.get("legacy", false)),
		"parts": parts, "runners": runners, "steps": steps, "step_text": def.get("steps", []), "joints": joints, "bags": def.get("bags", []), "def_runners": def.get("runners", {}),
		"meta": KitPlan.meta(def, kit.total()),
		"paint_zones": paint, "factory_colors": colors, "has_paint_data": PaintData.has_data(id), "workflow": bool(def.get("workflow", false)),
		"markers": kit.marker_data, "unit_scale": 1.0, "forward": (String(KitDefs.pipeline_data(id).get("forward_in_game", "+x")) if id != "wolf" else "+x"), "bin_bytes": bin.size(),
	}
	var dir := out_dir.path_join(id)
	DirAccess.make_dir_recursive_absolute(dir)
	var f := FileAccess.open(dir.path_join("geom.bin"), FileAccess.WRITE)
	f.store_buffer(bin)
	f.close()
	f = FileAccess.open(dir.path_join("manifest.json"), FileAccess.WRITE)
	f.store_string(JSON.stringify(man))
	f.close()
	print("EXPORTED ", id, " parts=", parts.size(), " steps=", steps.size(), " joints=", joints.size(), " bin=", bin.size())
	quit()


func _v(v: Vector3) -> Array:
	return [v.x, v.y, v.z]
