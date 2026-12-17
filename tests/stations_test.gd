extends SceneTree
## The hobby room's stations: ownership and transfers, cabinet and LEDs, photography, painting, computer, shelves, tools.
##   godot --headless --path . -s tests/stations_test.gd
var ok := true
var main: Node
var saved := {}


func check(c: bool, what: String) -> void:
	print(("ok   " if c else "FAIL ") + what)
	if not c:
		ok = false


func _initialize() -> void:
	_run()


func wait(s: float) -> void:
	await create_timer(s).timeout


func boot(id: String) -> void:
	if main != null:
		main.queue_free()
		await process_frame
	KitDefs.selected = id
	main = load("res://scenes/main.tscn").instantiate()
	root.add_child(main)
	await wait(1.2)


func models_in_cabinet() -> int:
	var n := 0
	for m in main.hub.room.display_slots():
		for c in m.get_children():
			if String(c.name).begins_with("Model_"):
				n += 1
	return n


func _run() -> void:
	var files := ["user://save.json", "user://collection.json", "user://room.json"]
	for id in KitDefs.IDS:
		files.append("user://build_%s.json" % id)
	for p in files:
		if FileAccess.file_exists(p):
			saved[p] = FileAccess.get_file_as_string(p)
			DirAccess.remove_absolute(ProjectSettings.globalize_path(p))
	root.set_meta("title_seen", true)

	# ---- a new game
	await boot("wolf")
	var hub: StationHub = main.hub
	var col: Collection = main.col
	check(hub != null and int(col.stock.get("wolf", 0)) == 1 and col.models.is_empty(), "new game: one sealed wolf box, no models")
	check(col.paints.size() == 6, "the basic paints are owned")
	hub.show_room()
	await wait(1.0)
	var found := []
	for id in StationHub.STATIONS:
		var bb := hub.bounds(StationHub.STATIONS[id][1][0])
		var at: Vector2 = hub.rig.camera.unproject_position(bb.get_center() + Vector3(0, bb.size.y * 0.45, 0))
		if hub.station_at(at) == id:
			found.append(id)
	check(found.size() >= 7, "stations can be clicked in the room overview %s" % str(found))
	for id in StationHub.STATIONS:
		hub.go(id)
		await process_frame
		check(hub.current == ("" if id == "bench" else id), "station %s opens" % id)
	hub.to_bench()
	check(not hub.away() and main._hud.visible, "back at the workbench")

	# ---- completion gives the model an identity, once
	main.wf.choose_finish("prepainted")
	main.wf._celebrated = true
	var m: Dictionary = hub.bench_model()
	var again: Dictionary = hub.bench_model()
	check(not m.is_empty() and m["uid"] == again["uid"] and col.models.size() == 1, "one finished build is one model")
	var uid: String = m["uid"]

	# ---- cabinet
	hub.go("cabinet", {"place": uid})
	await process_frame
	var cab: StationCabinet = hub.station
	check(cab.slot == "A1" and cab._preview_fits(), "preview in A1 fits")
	cab._adjust(0.0, 100.0, 100.0)
	var size := ModelView.size_at(cab._ghost.get_child(0), float(cab.preview["yaw"])) * Workbench.KIT_SCALE
	check(absf(float(cab.preview["dx"])) <= (StationCabinet.ROOM_X - size.x) / 2.0 + 0.01, "position is kept inside the walls")
	check(cab.confirm() and col.model(uid)["loc"] == "cabinet" and models_in_cabinet() == 1, "placed in the cabinet")
	hub._apply_bench()
	var shown := 0
	for o in main.wf._objs.values():
		if o.visible and o.has_meta("members") and o.get_meta("members").size() == main.kit.parts.size():
			shown += 1
	var part: Node3D = main.kit.parts.values()[0]
	check(shown == 0 and not part.visible, "it is no longer on the workbench as well")
	cab.pick("C2")
	cab.moving = uid
	cab.pick("C2")
	check(col.model(uid)["slot"] == "C2" and models_in_cabinet() == 1, "moved to C2 without copying")
	cab.set_led(true, Color.RED, 0.8)
	check(bool(col.led("C2")["on"]) and not bool(col.led("C1")["on"]), "one compartment's light")
	check(hub.room.placed["display_cabinet"].find_children("Glow_*", "MeshInstance3D", true, false).size() == 1, "its wash is drawn")
	cab.set_led(true, Color.CYAN, 0.5, true)
	var file = JSON.parse_string(FileAccess.get_file_as_string(Collection.PATH))
	check(file["leds"].size() == 18 and file["leds"]["F3"]["color"] == "#00ffff", "lighting is saved for all 18")
	check(hub.room.placed["display_cabinet"].find_children("*", "OmniLight3D", true, false).size() <= 1, "at most one real cabinet light")

	# ---- photography
	hub.go("photo", uid)
	await wait(0.8)
	var photo: StationPhoto = hub.station
	check(col.model(uid)["loc"] == "photo" and models_in_cabinet() == 0 and is_instance_valid(photo._model), "model moved to the light tent")
	check(absf(photo._model.scale.x - Workbench.KIT_SCALE) < 0.001, "true size in the tent")
	await photo.take()
	check(photo.shot != null, "photograph taken")
	var money_posts: int = main.economy.posts.size()
	photo.keep(true)
	check(col.photos.size() == 1 and bool(col.photos[0]["posted"]) and main.economy.posts.size() == money_posts + 1, "saved and posted")
	hub.send_home(uid)
	hub.refresh_world()
	check(col.model(uid)["slot"] == "C2" and col.model(uid)["loc"] == "cabinet" and models_in_cabinet() == 1, "back in its compartment")

	# ---- painting
	hub.go("paint", uid)
	await wait(0.5)
	var paint: StationPaint = hub.station
	check(col.model(uid)["loc"] == "paint" and is_instance_valid(paint._model), "model in the spray booth")
	var head: String = ModelView.parts(paint._model.get_child(0))[0].name
	paint.select(head)
	paint.apply("red")
	check((col.model(uid)["colors"] as Dictionary).is_empty(), "preview does not save")
	paint.apply("blue", true)
	paint.apply("red")
	paint.save()
	var saved_colors: Dictionary = Collection.open(main.economy).model(uid)["colors"]
	check(saved_colors.size() == main.kit.parts.size() and saved_colors[head] == "red", "paint is saved per part")
	hub.send_home(uid)
	hub.go("cabinet", "C2")
	await process_frame
	var holder: Node3D = null
	for c in hub.room.display_slots()[Collection.slot_index("C2")].get_children():
		holder = c
	var mat: ShaderMaterial = ModelView.parts(holder.get_child(0))[0].material_override
	check(float(mat.get_shader_parameter("painted")) == 1.0, "the cabinet shows the paint")
	hub.go("paint", uid)
	await process_frame
	hub.station.apply("", true)
	hub.station.save()
	check((col.model(uid)["colors"] as Dictionary).is_empty(), "factory colours restored")
	hub.send_home(uid)
	hub.refresh_world()

	# ---- computer
	hub.go("computer")
	await wait(0.9)
	var pc: StationComputer = hub.station
	check(pc._window != null, "HobbyHub opens")
	for t in StationComputer.TABS:
		pc.tab = t
		pc.fill()
	main.economy.money = 0
	check(pc.buy_kit("rex") != "", "no money, no kit")
	main.economy.money = 5000
	main.economy.followers = 500
	check(pc.buy_kit("rex") == "" and int(col.stock.get("rex", 0)) == 1 and main.economy.has_kit("rex"), "rex bought, box in stock")
	check(PaintShop.buy_paint(col, main.economy, "gold") == "" and col.paints.has("gold"), "paint bought")
	check(PaintShop.buy_tool(col, main.economy, "tweezers") == "", "tool bought")
	hub.refresh_world()
	check(hub.room.placed["paint_rack"].find_children("Bottle_*", "Node3D", true, false).size() == 7, "seven bottles on the rack")

	# ---- shelves and tools
	hub.go("shelves", "rex")
	await process_frame
	var shelves: StationShelves = hub.station
	check(shelves.contents().any(func(e): return e["kit"] == "rex" and not e["project"]) and shelves.overflow == 0, "the rex box is on the shelves")
	hub.go("organizer")
	await process_frame
	hub.nippers_away = true
	hub.refresh_world()
	var tools: Node = hub.room.get_node_or_null("OwnedTools")
	check(tools != null and tools.get_child_count() >= 3 and not main.wf._objs["nippers"].visible, "tools in the organizer, nippers put away")
	hub.nippers_away = false
	hub.refresh_world()
	check(main.wf._objs["nippers"].visible, "nippers back on the bench")

	# ---- every kit fits some compartment at true size
	var too_big := []
	for id in KitDefs.IDS:
		var mv := ModelView.build({"kit": id, "colors": {}})
		var fits := false
		for y in [0.0, PI / 2.0, PI / 4.0]:
			fits = fits or StationCabinet.fits(ModelView.size_at(mv, y))
		if not fits:
			too_big.append(id)
		mv.free()
	check(too_big.is_empty(), "every kit's model fits a compartment %s" % str(too_big))

	# ---- another kit on the bench: the wolf model is untouched, the unfinished rex is kept
	check(col.start("rex") == "" and col.active_kit == "rex", "rex goes to the bench")
	await boot("rex")
	check(main.col.models.size() == 1 and main.col.model(uid)["slot"] == "C2", "the wolf stays in C2")
	main.wf.choose_finish("prepainted")
	main.col.mark_opened("rex")
	main.wf.save()
	check(int(main.col.stock.get("rex", 0)) == 0, "the opened box left the stock")
	await boot("wolf")
	check(models_in_cabinet() == 1, "still one wolf after reloading (%d in cabinet, %s)" % [models_in_cabinet(), str(main.col.models)])
	check(main.hub._stations["shelves"].contents().any(func(e): return e["kit"] == "rex" and e["project"]), "rex waits on the shelves as a project")
	check(main.col.can_start("wolf") != "", "a second wolf needs another box")
	main.col.add_box("wolf")
	var why: String = main.col.start("wolf")
	check(why == "" and main.col.model(uid)["loc"] == "cabinet", "second copy starts, first model kept")
	var second: Dictionary = main.col.register_build("wolf", "prepainted", false)
	check(second["uid"] != uid and main.col.models.size() == 2, "two wolves are two collectibles")

	# ---- a save from before the collection
	DirAccess.remove_absolute(ProjectSettings.globalize_path(Collection.PATH))
	var eco := Economy.new()
	eco.owned = ["wolf", "lion"]
	eco.posts = [{"kit": "Sabertooth Lion"}]
	DirAccess.remove_absolute(ProjectSettings.globalize_path("user://build_wolf.json"))
	var old := Collection.open(eco)
	check(old.models.size() == 1 and old.models[0]["kit"] == "lion" and int(old.stock.get("wolf", 0)) == 1, "old save: posted lion is a model, wolf a sealed box")

	for p in files:
		if saved.has(p):
			FileAccess.open(p, FileAccess.WRITE).store_string(saved[p])
		elif FileAccess.file_exists(p):
			DirAccess.remove_absolute(ProjectSettings.globalize_path(p))
	print("PASS" if ok else "FAILED")
	quit()
