extends SceneTree
## Runtime connector_fit() check (headless):  godot --headless --path . -s tests/connector_fit_test.gd -- lion
## For every V2 joint (marker "v2"): the part at its target pose fits; a small error (6 deg) still fits (no pixel-perfect needed);
## keyed D pegs reject a 180 deg roll and a 60 deg roll; every V2 joint rejects a 90 deg tilt of the peg axis; dual pegs reject a 90 deg roll about the axis.

func _initialize() -> void:
	await process_frame
	var def := KitDefs.get_def(OS.get_cmdline_user_args()[0] if OS.get_cmdline_user_args().size() > 0 else "lion")
	var kit := Kit.new()
	kit.def = def
	kit.marker_data = JSON.parse_string(def["markers"])
	root.add_child(kit)
	kit.setup(load(def["assembled"]), load(def["flat"]), Vector3(9, 0.2, 4))
	kit.set_preset("hobbyist")
	var bad := 0
	var n_v2 := 0
	var keyed := 0
	for d in kit.marker_data:
		if not d.has("v2") or not kit.parts.has(String(d["a"])):
			continue
		n_v2 += 1
		var mi: MeshInstance3D = kit.parts[String(d["a"])]
		var db: Array = d["d"]
		var ax := Vector3(db[0], db[2], -db[1]).normalized()
		var perp := ax.cross(Vector3.UP)
		if perp.length() < 0.1:
			perp = ax.cross(Vector3.RIGHT)
		perp = perp.normalized()
		var base := mi.global_transform
		mi.global_transform = Transform3D(kit.target_basis(mi), base.origin)
		var tag := "%s (%s)" % [d["a"], d["v2"]]
		var cases := [["target pose", Basis.IDENTITY, true], ["6 deg roll", Basis(ax, deg_to_rad(6.0)), true], ["90 deg tilt", Basis(perp, deg_to_rad(90.0)), false]]
		if String(d["v2"]) == "dpeg":
			keyed += 1
			cases.append(["180 deg roll (wrong key)", Basis(ax, deg_to_rad(180.0)), false])
			cases.append(["60 deg roll (wrong key)", Basis(ax, deg_to_rad(60.0)), false])
		elif String(d["v2"]) == "dual":
			cases.append(["90 deg roll (pegs vs holes)", Basis(ax, deg_to_rad(90.0)), false])
		for c in cases:
			mi.global_transform = Transform3D(c[1] * kit.target_basis(mi), base.origin)
			var r := kit.connector_fit(mi)
			var got := bool(r["ok"])
			if got != bool(c[2]):
				bad += 1
				print("FAIL ", tag, " ", c[0], ": expected ", c[2], " got ", got, " tilt ", snappedf(r["tilt"], 0.1), " roll ", snappedf(r["roll"], 0.1))
		mi.global_transform = base
	print("v2 joints checked: ", n_v2, " (keyed ", keyed, "), failures: ", bad)
	print("PASS" if bad == 0 and n_v2 > 0 else "FAIL")
	quit(0 if bad == 0 and n_v2 > 0 else 1)
