extends SceneTree
## Room batch 03: cabinet compartments, paint slots, clearances, doors and lights. Fills the room with every kit (in memory only).
##   godot --headless --path . -s tests/furniture_test.gd
var ok := true


func check(c: bool, what: String) -> void:
	print(("ok   " if c else "FAIL ") + what)
	if not c:
		ok = false


## The room is drawn at 1 / KIT_SCALE; every measurement here is in its own centimetres.
func cm(a: AABB) -> AABB:
	return AABB(a.position * Workbench.KIT_SCALE, a.size * Workbench.KIT_SCALE)


func box_of(n: Node3D) -> AABB:
	var bb := AABB()
	var first := true
	for m in n.find_children("*", "MeshInstance3D", true, false):
		var a: AABB = (m as MeshInstance3D).global_transform * (m as MeshInstance3D).get_aabb()
		bb = a if first else bb.merge(a)
		first = false
	return cm(bb)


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
	check(room.display_slots().size() == 20 and names.size() == 20 and names.has("ModelSlot_01") and names.has("ModelSlot_20"), "20 compartments (%d)" % names.size())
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
		var at := slot.global_position * Workbench.KIT_SCALE
		check(is_equal_approx((slot.get_child(0) as Node3D).scale.x, Workbench.KIT_SCALE), "%s stands at true size" % slot.get_child(0).name)
		if absf(bb.get_center().x - at.x) > 1.2 or bb.size.x > 39.0 or bb.size.z > 24.0 or bb.size.y > 21.0 or absf(bb.position.y - at.y) > 0.2:
			bad.append("%s %s" % [slot.get_child(0).name, str(bb.size.round())])
	check(models == mini(KitDefs.IDS.size(), room.display_slots().size()), "%d finished models are shown" % models)
	check(bad.is_empty(), "every finished model fits its compartment %s" % str(bad))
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
	var shut: AABB = cm(leaf.global_transform * leaf.get_aabb())
	room.set_door("Door_L", true, 0.05)
	await create_timer(0.3).timeout
	check(cm(leaf.global_transform * leaf.get_aabb()).position.z < shut.position.z - 30.0, "the left door swings out towards the room")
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
	check(lit == 0 and after == 1 and room.placed["display_cabinet"].find_children("CompartmentLight_*", "MeshInstance3D", true, false).size() == 20, "20 compartment lights, all off at the start")
	# ---- batch 04
	for id in ["light_tent", "softbox_light", "computer_desk", "led_task_bar", "floor_rug"]:
		check(room.from_asset.get(id, false), "%s uses its model" % id)
	var tent := box_of(room.placed["light_tent"])
	table = box_of(room.placed["photo_table"])
	check(tent.position.x > table.position.x and tent.end.x < table.end.x and tent.position.z > table.position.z and tent.end.z < table.end.z and absf(tent.position.y) < 0.3, "light tent stands on the table without overhang %s" % str(tent.size.round()))
	check(tent.size.x > 40.0 and tent.size.z > 40.0 and tent.size.y > 40.0, "tent is several times the largest model (12 x 10 x 7)")
	var tripod := box_of(room.placed["tripod_camera"])
	for k in ["softbox_light", "softbox_light_2"]:
		var sb := box_of(room.placed[k])
		check(not sb.intersects(table) and not sb.intersects(tripod) and not sb.intersects(tent) and sb.end.x < 340.0 and absf(sb.position.y + 76.0) < 0.5, "%s is clear of table, camera, tent and wall %s %s table %s %s" % [k, str(sb.position.round()), str(sb.end.round()), str(table.position.round()), str(table.end.round())])
	check(room.placed["softbox_light"].find_children("SoftboxLight", "SpotLight3D", true, false).size() == 1, "softbox has a Godot light")
	var cdesk := box_of(room.placed["computer_desk"])
	var kit_boxes := {}
	for k in ["monitor", "pc_tower", "keyboard_mouse", "mouse"]:
		kit_boxes[k] = box_of(room.placed[k])
	var overlaps := []
	for i in kit_boxes.keys().size():
		var a1: String = kit_boxes.keys()[i]
		var bb: AABB = kit_boxes[a1]
		check(bb.position.x > cdesk.position.x - 1.0 and bb.end.x < cdesk.end.x and bb.position.z > cdesk.position.z and bb.end.z < cdesk.end.z, "%s is on the computer desk" % a1)
		for j in range(i + 1, kit_boxes.keys().size()):
			if bb.grow(-0.2).intersects(kit_boxes[kit_boxes.keys()[j]]):
				overlaps.append([a1, kit_boxes.keys()[j]])
	check(overlaps.is_empty(), "computer equipment does not intersect %s" % str(overlaps))
	check(absf(kit_boxes["monitor"].position.y - 12.0) < 0.3 and absf(kit_boxes["pc_tower"].position.y) < 0.3, "monitor on the shelf, tower on the desktop")
	var bar := box_of(room.placed["led_task_bar"])
	check(absf(bar.end.y - HobbyRoom.CEIL) < 0.1 and bar.position.y > 120.0, "task bar hangs from the ceiling, above the camera's reach (bottom %.0f)" % bar.position.y)
	var rug := box_of(room.placed["floor_rug"])
	check(rug.end.y - HobbyRoom.FLOOR < 1.0 and rug.position.x < -121.0 and rug.end.x > 121.0, "rug is flat and wider than the workbench")
	for k in ["tool_cabinet", "paint_desk", "computer_desk", "photo_table", "kit_shelf", "display_cabinet"]:
		var f := box_of(room.placed[k])
		check(f.position.x >= rug.end.x or f.end.x <= rug.position.x or f.position.z >= rug.end.z or f.end.z <= rug.position.z, "%s stands off the rug" % k)
	for id in ["keyboard_mouse", "floor_rug"]:      # a texture must actually be spread over its surface
		var span := 0.0
		for n in room.placed[id].find_children("*", "MeshInstance3D", true, false):
			var mesh := (n as MeshInstance3D).mesh
			for i in mesh.get_surface_count():
				var mat := mesh.surface_get_material(i) as BaseMaterial3D
				if mat == null or mat.albedo_texture == null:
					continue
				var uvs: PackedVector2Array = mesh.surface_get_arrays(i)[Mesh.ARRAY_TEX_UV]
				var lo := Vector2(1e9, 1e9)
				var hi := -lo
				for u in uvs:
					lo = lo.min(u)
					hi = hi.max(u)
				span = maxf(span, minf(hi.x - lo.x, hi.y - lo.y))
		check(span > 0.5, "%s texture is mapped across the image (%.2f)" % [id, span])
	# ---- final batch
	for id in ["window", "tool_organizer"]:
		check(room.from_asset.get(id, false), "%s uses its model" % id)
	var win: Node3D = room.placed["window"]
	for part in ["SashLeft", "SashRight", "Body"]:
		check(win.find_child(part, true, false) != null, "window has %s" % part)
	var blocked := false
	for n in room.find_children("*", "MeshInstance3D", false, false):
		var a: AABB = cm((n as MeshInstance3D).global_transform * (n as MeshInstance3D).get_aabb())
		if not String(n.name).begins_with("Sky") and a.position.z <= HobbyRoom.Z1 + 2.0 and a.end.z >= HobbyRoom.Z1 and a.intersects(AABB(Vector3(-90, 25, 94), Vector3(180, 98, 4))):
			blocked = true
	check(not blocked, "no wall behind the glass")
	var org := box_of(room.placed["tool_organizer"])
	check(absf(org.position.y) < 0.3, "organizer sits on the desk")
	check(not org.intersects(cm(AABB(Vector3(Workbench.MAT.position.x, -1, Workbench.MAT.position.y), Vector3(Workbench.MAT.size.x, 20, Workbench.MAT.size.y)))), "organizer is off the cutting mat %s %s" % [str(org.position), str(org.end)])
	var bench: Workbench = main.wf
	for k in bench._objs:
		var o := bench._objs[k] as Node3D
		for n in o.find_children("*", "MeshInstance3D", true, false):
			var a: AABB = cm((n as MeshInstance3D).global_transform * (n as MeshInstance3D).get_aabb())
			if a.intersects(org):
				check(false, "organizer clear of %s" % str(k))
				break
	check(not org.grow(1.0).has_point(Workbench.BIN_AT * Workbench.KIT_SCALE), "organizer clear of the bin")
	for kind in [["nipper", 5], ["file", 4], ["tweezer", 16], ["round", 15], ["sanding", 5], ["bin", 6], ["tray", 2]]:
		check(room.tool_anchors(kind[0]).size() == kind[1], "%d %s anchors (%d)" % [kind[1], kind[0], room.tool_anchors(kind[0]).size()])
	for a in room.tool_anchors("nipper") + room.tool_anchors("sanding") + room.tool_anchors("bin"):
		var q := PhysicsRayQueryParameters3D.create((a as Node3D).global_position + Vector3(0, 0.5, 0), (a as Node3D).global_position - Vector3(0, 0.6, 0), PhysObj.LAYER_FLOOR)
		var hit := room.get_world_3d().direct_space_state.intersect_ray(q)
		if hit.is_empty():
			check(false, "%s has a floor under it" % a.name)
	print("PASS" if ok else "FAILED")
	quit()
