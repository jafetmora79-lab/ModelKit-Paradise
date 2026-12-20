extends SceneTree
func _init() -> void:
	var sc: Node = load("res://scenes/v2_builder.tscn").instantiate()
	root.add_child(sc)
	await process_frame
	await process_frame
	sc.load_kit("res://assets/kits/cheetah/cheetah_parts_flat.glb")
	await process_frame
	var names: Array = sc.parts.keys()
	names.sort()
	print("BSMOKE cheetah parts ", names.size())
	var open_total := 0
	var open_parts := 0
	for n in names:
		var c: int = sc._boundary_edge_count(sc.parts[n]["mesh"])
		open_total += c
		if c > 0: open_parts += 1
	print("BSMOKE parts with holes ", open_parts, " open edges ", open_total)
	var pick := ""
	for n in names:
		if sc._boundary_edge_count(sc.parts[n]["mesh"]) > 0:
			pick = n
			break
	if pick == "":
		pick = names[0]
	sc.select_part(pick)
	var mi: MeshInstance3D = sc.parts[pick]["mesh"]
	sc.hit_pos = mi.global_transform * mi.get_aabb().get_center()
	sc.hit_nrm = Vector3.UP
	sc.has_hit = true
	sc.fill_holes()
	print("BSMOKE after fill ", sc._boundary_edge_count(mi))
	sc.flatten_here()
	sc.add_peg()
	sc.add_socket()
	sc.paint_part()
	sc.save_edits()
	sc.export_glb()
	print("BSMOKE ok")
	quit()
