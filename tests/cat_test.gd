extends SceneTree
## The workshop cat: adoption and naming per mode, saves, walking, petting, jumps, staying out of the way. Headless.

var fails := 0
var m: Node


func ok(cond: bool, what: String) -> void:
	print(("  ok   " if cond else "FAIL   ") + what)
	if not cond:
		fails += 1


func _initialize() -> void:
	_run()


func _wait(cond: Callable, secs: float) -> bool:
	var t := 0.0
	while t < secs:
		if cond.call():
			return true
		await process_frame
		t += root.get_process_delta_time()
	return cond.call()


## Unpack the real box with the workbench's own steps and carry everything well away from it.
func empty_box(_cat: RoomCat) -> void:
	var wf: Workbench = m.wf
	var lid := wf.take_lid()
	lid.freeze = true
	lid.global_position = Vector3(-38, 0.2, -14)
	var manual := wf.take_manual()
	manual.freeze = true
	manual.global_position = Vector3(-30, 0.2, -16)
	for i in wf.box.bags_def.size():
		var bag := wf.take_bag(i)
		bag.freeze = true
		bag.global_position = Vector3(-24 + i * 4.0, 0.2, -12)
		wf.box.bag_state[i] = "gone"
		bag.visible = false
	for k in 10:
		await process_frame


func _run() -> void:
	await process_frame
	Engine.time_scale = 4.0
	for mode in [Profile.CAREER, Profile.SANDBOX]:
		Profile.mode = mode
		SafeSave.remove(Profile.path(PetData.FILE))
		ok(not PetData.load_pet()["decided"], mode + ": an existing save without a cat loads as undecided")
	Profile.mode = Profile.CAREER
	root.set_meta("title_seen", true)
	Economy.new().reset_all()
	KitDefs.selected = "wolf"
	m = load("res://scenes/main.tscn").instantiate()
	root.add_child(m)
	current_scene = m
	await _wait(func(): return m.get("wf") != null and m.wf.box != null and m.hub != null and RoomCat.get_in(m) != null and not FrameBudget.loading, 600.0)
	var cat := RoomCat.get_in(m)
	cat.auto = false
	ok(cat.actor == null, "no cat until one is adopted")
	var money: int = m.economy.money

	var offer := AdoptCat.offer(m)
	await process_frame
	(offer.find_child("CatNameEdit", true, false) as LineEdit).text = "Pixel\u00e9 the very long name"
	(offer.find_child("Adopt", true, false) as Button).pressed.emit()
	await process_frame
	ok(cat.actor != null, "adopting brings the cat in")
	ok(PetData.load_pet()["name"] == "Pixel the very", "name is cleaned and capped: " + str(PetData.load_pet()["name"]))
	ok(m.economy.money == money, "adoption costs nothing")
	Profile.mode = Profile.SANDBOX
	ok(not PetData.load_pet()["adopted"], "Sandbox keeps its own cat")
	PetData.save_pet({"decided": true, "adopted": true, "enabled": true, "name": "Sandy"})
	ok(PetData.load_pet()["name"] == "Sandy", "Sandbox name persists")
	Profile.mode = Profile.CAREER
	ok(PetData.load_pet()["name"] == "Pixel the very", "Career name untouched")

	m.hub.show_room()
	await create_timer(3.0).timeout
	var a: Node3D = cat.actor
	cat._place("bed", &"Idle")
	var sk: Skeleton3D = a.find_child("*Skeleton*", true, false)
	var tail := sk.get_bone_count() - 1
	var length := func() -> float: return sk.get_bone_global_pose(0).origin.distance_to(sk.get_bone_global_pose(tail).origin)
	cat.command("approach")
	var start := a.position
	var seen := {"walk": false, "low": 0.0}
	await _wait(func():
		seen["walk"] = seen["walk"] or a.player.current_animation == "Walk"
		seen["low"] = minf(seen["low"], a.position.y - HobbyRoom.FLOOR)
		return cat.path.is_empty(), 90.0)
	ok(seen["walk"] and cat.spot == "front" and start.distance_to(a.position) > 200.0, "walks the route to the front and arrives (%s)" % cat.spot)
	ok(seen["low"] > -0.01 and a.scale.is_equal_approx(Vector3.ONE * RoomCat.SCALE), "stays on the floor, uniform scale")
	ok(a.player.current_animation == "Sit", "sits when it gets there")

	await create_timer(1.0).timeout
	var at := cat.screen_at()
	ok(cat.click(at), "a click on the cat is a stroke")
	ok(a.player.current_animation == "Pet" and a.voice.playing and a.voice.bus == "SFX", "pet clip and purr on the effects bus")
	ok(await _wait(func(): return a.player.current_animation == "Idle", 30.0), "returns to idle after petting")
	ok(not cat.click(at + Vector2(400, 0)), "a click elsewhere is left to the room")

	ok(m.hub.room.get_node("CatThings").get_child_count() == 2, "the bed is the only thing added to the room")
	ok(not cat.box_ready(), "a sealed box is left alone")
	cat.command("box")
	ok(cat.path.is_empty() and not cat._want_box, "and nothing sends the cat to it")

	cat._place("right", &"Idle")
	ok(cat.desk_clear(), "the landing end of the desk is empty")
	cat.command("desk")
	ok(await _wait(func(): return a.jumping, 90.0), "jumps to the desk")
	ok(await _wait(func(): return not a.jumping, 30.0), "lands on the desk")
	ok(cat.perch == "desk" and a.position.distance_to(RoomCat.DESK_LAND) < 1.0, "on the desk, clear of the mat")
	m.hub.to_bench()
	await process_frame
	await process_frame
	ok(cat.perch == "" and a.position.y < HobbyRoom.FLOOR + 3.0 and cat.spot == "bed", "gone to bed the moment the bench is used")
	ok(a.player.current_animation in ["Idle", "Sleep"], "resting")
	ok(not cat.click(cat.screen_at()), "cannot be clicked at the bench")

	await empty_box(cat)
	var box: BoxScene = m.wf.box
	var boxes := m.find_children("KitBox", "", true, false).size()
	var was := box.global_transform
	m.hub.show_room()
	await create_timer(3.0).timeout
	cat._place("right", &"Idle")
	cat.command("box")
	ok(await _wait(func(): return cat.perch == "desk", 120.0), "up to the desk first")
	ok(cat.goal == "boxjump", "finds a clear takeoff beside the box")
	ok(await _wait(func(): return cat.perch == "box", 120.0), "jumps into the emptied box")
	ok(await _wait(func(): return a.player.current_animation == "Sleep", 30.0), "sits, then sleeps")
	await create_timer(3.0).timeout
	var lids: MeshInstance3D = a.find_child("Lids", true, false)
	ok(lids.get_blend_shape_value(3) > 0.99, "eyes closed")
	var mi: MeshInstance3D = a.find_child("Mesh", true, false)
	var body: AABB = box.global_transform.affine_inverse() * mi.global_transform * mi.bake_mesh_from_current_skeleton_pose().get_aabb()
	print("       curled cat in box units ", body, " box ", Vector3(box.box_w, box.box_h, box.box_d))
	ok(absf(body.position.x) <= box.box_w / 2.0 and body.end.x <= box.box_w / 2.0 and absf(body.position.z) <= box.box_d / 2.0 and body.end.z <= box.box_d / 2.0, "lies wholly within the walls")
	ok(box.global_transform.is_equal_approx(was) and m.find_children("KitBox", "", true, false).size() == boxes and a.scale.is_equal_approx(Vector3.ONE * RoomCat.SCALE), "box not moved, copied or resized, nor the cat")
	m.hub.to_bench()
	await process_frame
	await process_frame
	ok(cat.perch == "" and cat.spot == "bed", "out of the box the moment the player is at the bench")
	cat._place("box", &"Sleep")
	m.wf.box.booklet_taken = false
	await create_timer(1.0).timeout
	ok(cat.perch == "" and cat.spot == "bed", "leaves a box that stops being empty")
	m.wf.box.booklet_taken = true

	cat._place("bed", &"Sleep")
	m.hub.show_room()
	await create_timer(3.0).timeout
	cat.pet()
	await create_timer(0.5).timeout
	ok(a.player.current_animation == "Sleep", "stroking a sleeping cat does not wake it")

	m.stream.reset_session()
	ok(not m.stream.cat_moment("Pixel", true), "no viewers, no reaction")

	for on in [false, true]:
		var d := PetData.load_pet()
		d["enabled"] = on
		PetData.save_pet(d)
		cat.refresh()
		await process_frame
		await process_frame
		ok((cat.actor != null) == on and (m.hub.room.get_node_or_null("CatThings") != null) == on, "switched %s" % ("on again" if on else "off, bed and carton too"))

	m.hub.go("computer", "settings")
	await create_timer(3.0).timeout
	var app: AppSettings = null
	var os_: HobbyOs = m.hub._stations["computer"].os
	for v in os_.apps.values():
		if v is AppSettings:
			app = v
	app.section = "Pet"
	os_.refresh()
	await process_frame
	await process_frame
	var edit := os_.find_child("CatNameEdit", true, false) as LineEdit
	ok(edit != null, "the computer has a Pet page")
	if edit != null:
		edit.text = "Mochi"
		(os_.find_child("RenameCat", true, false) as Button).pressed.emit()
		await process_frame
		ok(PetData.load_pet()["name"] == "Mochi" and cat._label.text == "Mochi", "renaming at the computer")

	Economy.new().reset_all()
	ok(not PetData.load_pet()["decided"], "a new Career game offers adoption again")
	Profile.mode = Profile.SANDBOX
	ok(PetData.load_pet()["name"] == "Sandy", "and leaves the Sandbox cat alone")
	Profile.mode = Profile.CAREER
	print("CAT PASS" if fails == 0 else "CAT FAIL %d" % fails)
	quit(1 if fails else 0)
