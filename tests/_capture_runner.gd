extends SceneTree
var main: Node3D
func _w(s): await create_timer(s).timeout
func _initialize() -> void:
	_run()
func _shot(n: String) -> void:
	await process_frame
	await process_frame
	root.get_texture().get_image().save_png(OS.get_environment("SHOTDIR") + "/" + n + ".png")
func _run() -> void:
	KitDefs.selected = OS.get_environment("KIT") if OS.get_environment("KIT") != "" else "wolf"
	for f in ["build_", "state_"]:
		var sp := "user://%s%s.json" % [f, KitDefs.selected]
		if FileAccess.file_exists(sp):
			DirAccess.remove_absolute(ProjectSettings.globalize_path(sp))
	main = (load("res://scenes/main.tscn") as PackedScene).instantiate()
	root.add_child(main)
	await _w(1.0)
	var kit: Kit = main.kit
	var wf = main.wf
	for rn in kit.runner_nodes:
		kit.open_runner(rn, false)
	await _w(0.5)
	wf.go_view("runners", true)
	await _w(1.5)
	await _shot("runners_all")
	var first: String = kit.runner_nodes.keys()[0]
	var g: Node3D = kit.runner_nodes[first]
	var c := Vector3.ZERO
	var n := 0
	for k in kit.runner_parts[first]:
		c += (kit.parts[k] as MeshInstance3D).global_position
		n += 1
	c /= n
	main.rig.go(c, 14.0, PI, 1.2)
	await _w(1.5)
	await _shot("runner_close")
	var ks: Array = kit.runner_parts[first]
	var um := StandardMaterial3D.new()
	um.albedo_color = Color(1, 0.2, 0.2)
	um.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	(kit.parts[ks[0]] as MeshInstance3D).material_override = um
	var lm := StandardMaterial3D.new()
	lm.albedo_color = Color(0.2, 1, 0.2)
	(kit.parts[ks[1]] as MeshInstance3D).material_override = lm
	print("XFORM ", (kit.parts[ks[0]] as MeshInstance3D).global_transform, (kit.parts[ks[0]] as MeshInstance3D).scale)
	main.rig.go(c, 9.0, PI, 0.6)
	await _w(1.5)
	await _shot("runner_angle")
	# partially clip
	var mi0 := kit.parts[ks[2]] as MeshInstance3D
	var arr := mi0.mesh.surface_get_arrays(0)
	print("HASN ", arr[Mesh.ARRAY_NORMAL] != null, " cols ", arr[Mesh.ARRAY_COLOR] != null, " surf ", mi0.mesh.get_surface_count(), " ", mi0.mesh.surface_get_material(0))
	var vs: PackedVector3Array = arr[Mesh.ARRAY_VERTEX]
	var ns: PackedVector3Array = arr[Mesh.ARRAY_NORMAL]
	var c0 := mi0.get_aabb().get_center()
	var outward := 0
	for i in range(0, vs.size(), 7):
		if (vs[i] - c0).dot(ns[i]) > 0: outward += 1
	print("OUTWARD ", outward, " / ", vs.size() / 7)
	kit.prep_ahead = true
	kit.clip_gate(ks[0], 0)
	kit.snip(kit.parts[ks[1]])
	main.rig.go(c, 14.0, PI, 1.2)
	await _w(1.5)
	await _shot("runner_partial")
	var m0 = (kit.parts[ks[2]] as MeshInstance3D)
	print("OVR ", m0.material_override, " ", kit.plastic_mode, " ", kit.workflow, " ", kit.flat_layout)
	quit()

func ks_all(kit, first):
	return kit.runner_parts[first]
