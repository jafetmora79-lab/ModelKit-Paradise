extends SceneTree
## Room batch 03: cabinet compartments, paint slots, clearances, doors and lights. Fills the room with every kit (in memory only).
##   godot --headless --path . -s tests/furniture_test.gd
var ok := true


func check(c: bool, what: String) -> void:
	print(("ok   " if c else "FAIL ") + what)
	if not c:
		ok = false


func box_of(n: Node3D) -> AABB:
	var bb := AABB()
	var first := true
	for m in n.find_children("*", "MeshInstance3D", true, false):
		var a: AABB = (m as MeshInstance3D).global_transform * (m as MeshInstance3D).get_aabb()
		bb = a if first else bb.merge(a)
		first = false
	return bb


func _initialize() -> void:
	_run()


func _run() -> void:
	await process_frame
	KitDefs.selected = "wolf"
	var main: Node = load("res://scenes/main.tscn").instantiate()
	root.add_child(main)
	await create_timer(1.0).timeout
	var room: HobbyRoom = main.bench_node.room
	for id in ["display_cabinet", "paint_desk", "paint_rack", "photo_table", "keyboard_mouse"]:
		check(room.from_asset.get(id, false), "%s uses its model" % id)
	var names := {}
	for m in room.display_slots():
		names[String((m as Node).name)] = true
	check(room.display_slots().size() == 36 and names.size() == 36 and names.has("ModelSlot_01") and names.has("ModelSlot_36"), "36 compartments (%d)" % names.size())
	var bottle_marks: Array = room.placed["paint_rack"].find_children("BottleSlot_*", "Node3D", true, false)
	check(bottle_marks.size() == 45, "45 bottle slots (%d)" % bottle_marks.size())
	var posts := []
	for id in KitDefs.IDS:
		posts.append({"kit": id})
	var t0 := Time.get_ticks_msec()
	room.populate(KitDefs.IDS, posts)
	print("filled cabinet and rack in %d ms" % (Time.get_ticks_msec() - t0))
	var bad := []
	var models := 0
	for m in room.display_slots():
		var slot := m as Node3D
		if slot.get_child_count() == 0:
			continue
		models += 1
		var bb := box_of(slot.get_child(0))
		var at := slot.global_position
		if absf(bb.get_center().x - at.x) > 1.2 or bb.size.x > 19.0 or bb.size.z > 20.0 or bb.size.y > 21.0 or absf(bb.position.y - at.y) > 0.2:
			bad.append("%s %s" % [slot.get_child(0).name, str(bb.size.round())])
	check(models == KitDefs.IDS.size() and bad.is_empty(), "%d finished models stand inside their compartments %s" % [models, str(bad)])
	var bottles: Array = room.placed["paint_rack"].find_children("Bottle_*", "Node3D", true, false)
	check(bottles.size() == 45, "owning every kit fills the rack (%d bottles)" % bottles.size())
	room.populate(["wolf"], [])
	check(room.placed["paint_rack"].find_children("Bottle_*", "Node3D", true, false).size() == 3, "a new game shows three bottles")
	check(room.display_slots().all(func(s): return s.get_child_count() == 0), "a new game shows an empty cabinet")
	var booth := box_of(room.placed["spray_booth"])
	var desk := box_of(room.placed["paint_desk"])
	var rack := box_of(room.placed["paint_rack"])
	check(booth.end.y <= 82.0 - 4.0, "booth top %.1f clears the shelf underside at 82" % booth.end.y)
	check(booth.position.x > desk.position.x + 6.0 and booth.end.x < desk.end.x - 6.0 and booth.end.z < 87.0 + 4.0, "booth sits between the desk posts, in front of the panel (z to %.1f)" % booth.end.z)
	check(not booth.grow(-0.2).intersects(rack) and rack.end.x < desk.end.x - 5.0 and absf(rack.position.y) < 0.3, "rack stands on the desk beside the booth")
	check(booth.position.x > -340.0 and box_of(room.placed["display_cabinet"]).end.z < 95.1, "nothing goes through a wall")
	var table := box_of(room.placed["photo_table"])
	check(table.end.z < box_of(room.placed["tripod_camera"]).position.z or box_of(room.placed["tripod_camera"]).end.z < table.position.z + 0.1, "tripod clear of the photo table")
	check(room.placed["photo_table"].find_child("Backdrop", true, false) != null, "backdrop is its own mesh")
	check(room.movables("display_cabinet").size() == 2 and room.movables("paint_desk").size() == 8, "two doors and eight drawers move")
	var door: Node3D = room.movables("display_cabinet").filter(func(d): return d.name == "Door_L")[0]
	var leaf := door as MeshInstance3D
	var shut: AABB = leaf.global_transform * leaf.get_aabb()
	room.set_door("Door_L", true, 0.05)
	await create_timer(0.3).timeout
	check((leaf.global_transform * leaf.get_aabb()).position.z < shut.position.z - 30.0, "the left door swings out towards the room")
	room.set_door("Door_L", false, 0.05)
	var cart := box_of(room.placed["tool_cabinet"])
	var clear := true
	for d in room.movables("display_cabinet"):
		room.set_door(String(d.name), true, 0.05)
	await create_timer(0.3).timeout
	for d in room.movables("display_cabinet"):
		var mi := d as MeshInstance3D
		clear = clear and not (mi.global_transform * mi.get_aabb()).intersects(cart)
		room.set_door(String(d.name), false, 0.05)
	check(clear, "both open doors miss the tool cabinet")
	var lit: int = room.placed["display_cabinet"].find_children("Lamp", "OmniLight3D", true, false).size()
	room.set_compartment_light(1, true)
	var after: int = room.placed["display_cabinet"].find_children("Lamp", "OmniLight3D", true, false).size()
	room.set_compartment_light(1, false)
	check(lit == 0 and after == 1 and room.placed["display_cabinet"].find_children("CompartmentLight_*", "MeshInstance3D", true, false).size() == 36, "36 compartment lights, all off at the start")
	print("PASS" if ok else "FAILED")
	quit()
