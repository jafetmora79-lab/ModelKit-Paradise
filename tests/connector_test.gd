extends SceneTree
## Connector transform check (headless):  godot --headless --path . -s tests/connector_test.gd -- lion
## For every joint that has real connector geometry: the guide markers must sit exactly on the real pin tip / hole opening, stay glued to their parts when the
## parts move (assembled -> tray -> random held poses), be hidden by default, and the pin tip must lie inside the socket along the axis.

func _initialize() -> void:
	await process_frame
	_run()


func _verts(mi: MeshInstance3D) -> PackedVector3Array:
	var out := PackedVector3Array()
	for s in mi.mesh.get_surface_count():
		out.append_array(mi.mesh.surface_get_arrays(s)[Mesh.ARRAY_VERTEX])
	return out


func _min_dist(v: PackedVector3Array, p: Vector3) -> float:
	var best := 1e9
	for q in v:
		best = minf(best, q.distance_to(p))
	return best


func _run() -> void:
	var ok := true
	var args := OS.get_cmdline_user_args()
	var def := KitDefs.get_def(args[0] if args.size() > 0 else "lion")
	var kit := Kit.new()
	kit.def = def
	kit.marker_data = JSON.parse_string(def["markers"])
	root.add_child(kit)
	kit.setup(load(def["assembled"]), load(def["flat"]), Vector3(9, 0.2, 4))
	var checked := 0
	var rng := RandomNumberGenerator.new()
	rng.seed = 7
	for d in kit.marker_data:
		if not bool(d.get("geometry", false)):
			continue
		var a := String(d["a"])
		var b := String(d["b"])
		var mk = null
		for m in kit._markers:
			if m["a"] == a and m["b"] == b:
				mk = m
		if mk == null:
			printerr("FAIL: no marker for ", a, " -> ", b); ok = false; continue
		var tip := Vector3(d["tip"][0], d["tip"][2], -d["tip"][1])
		var hole := Vector3(d["p"][0], d["p"][2], -d["p"][1])
		var dir := Vector3(d["d"][0], d["d"][2], -d["d"][1]).normalized()
		var r := maxf(float(d["r"]), 0.03)
		var pa := kit.parts[a] as MeshInstance3D
		var pb := kit.parts[b] as MeshInstance3D
		var na := mk["na"] as Node3D
		var nb := mk["nb"] as Node3D
		# 1. hidden by default
		if na.visible or nb.visible:
			printerr("FAIL: marker visible by default ", a); ok = false
		# 2. assembled pose: markers on the exact positions, pin tip is inside the socket (tip is `depth` beyond the hole along the axis)
		pa.global_transform = kit.targets[a]
		pb.global_transform = kit.targets[b]
		if na.global_position.distance_to(tip) > 1e-3 or nb.global_position.distance_to(hole) > 1e-3:
			printerr("FAIL: marker off its connector (assembled) ", a, " ", na.global_position.distance_to(tip), " ", nb.global_position.distance_to(hole)); ok = false
		var depth := (tip - hole).dot(dir)
		if depth < r or (tip - hole - dir * depth).length() > 1e-3:
			printerr("FAIL: pin tip not on the socket axis / not inside the socket ", a, " depth ", depth); ok = false
		# 3. markers coincide with REAL geometry: the pin tip ring (vertices at radius r) and the hole rim (radius ~1.12 r)
		var dt := _min_dist(_verts(pa), pa.to_local(tip))
		var dh := _min_dist(_verts(pb), pb.to_local(hole))
		if dt > 1.35 * r or dh > 1.9 * r:
			printerr("FAIL: marker not on real geometry ", a, " tip-to-mesh ", dt, " hole-to-mesh ", dh, " r ", r); ok = false
		# 4. the markers follow their parts: tray pose and random held poses keep the same local offsets
		var local_a := na.position
		var local_b := nb.position
		var poses: Array = [kit.tray_xf[a], Transform3D(Basis(Vector3.UP, rng.randf() * TAU) * Basis(Vector3.RIGHT, rng.randf() * TAU), Vector3(rng.randf_range(-5, 5), 3, rng.randf_range(-5, 5)))]
		for xf in poses:
			pa.global_transform = xf
			var want: Vector3 = xf * (kit.targets[a] as Transform3D).affine_inverse() * tip
			if na.global_position.distance_to(want) > 1e-3 or na.position.distance_to(local_a) > 1e-6:
				printerr("FAIL: peg marker did not follow its part ", a); ok = false
			var axis_world: Vector3 = (xf.basis * (kit.targets[a] as Transform3D).basis.inverse() * dir).normalized()
			if (na.global_transform.basis * Vector3.UP).normalized().distance_to(axis_world) > 1e-3:
				printerr("FAIL: peg marker axis does not rotate with its part ", a); ok = false
		pb.global_transform = kit.tray_xf[b]
		if nb.global_position.distance_to(kit.tray_xf[b] * (kit.targets[b] as Transform3D).affine_inverse() * hole) > 1e-3 or nb.position.distance_to(local_b) > 1e-6:
			printerr("FAIL: hole marker did not follow its part ", b); ok = false
		checked += 1
	# 5. debug toggle shows them, then hides again
	kit.set_debug_markers(true)
	var shown := 0
	for m in kit._markers:
		if (m["na"] as Node3D).visible:
			shown += 1
	kit.set_debug_markers(false)
	for m in kit._markers:
		if (m["na"] as Node3D).visible:
			printerr("FAIL: marker still visible after debug off"); ok = false
	print("joints with real connector geometry checked: ", checked, "  markers shown in debug mode: ", shown)
	if checked == 0 and def["id"] == "lion":
		printerr("FAIL: nothing checked"); ok = false
	print("PASS" if ok else "FAIL")
	quit(0 if ok else 1)
