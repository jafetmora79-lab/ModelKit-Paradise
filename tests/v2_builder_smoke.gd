extends SceneTree
func _init() -> void:
	var sc: Node = load("res://scenes/v2_builder.tscn").instantiate()
	root.add_child(sc)
	await process_frame
	await process_frame
	var names: Array = sc.parts.keys()
	names.sort()
	print("BSMOKE parts ", names.size())
	sc.select_part(names[0])
	sc.hit_pos = sc.parts[names[0]]["mesh"].get_aabb().get_center() * 10.0
	sc.hit_nrm = Vector3.UP
	sc.has_hit = true
	sc.paint_part()
	sc.add_cutter(); sc.add_hole(); sc.add_peg()
	sc.move_part(Vector3.RIGHT); sc.turn_part(Vector3.UP)
	sc.undo_op()
	sc.toggle_hidden(); sc.toggle_hidden()
	sc.save_edits()
	print("BSMOKE ok edits ", sc.edits.size())
	quit()
