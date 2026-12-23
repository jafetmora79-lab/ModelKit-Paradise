extends SceneTree
## The demo: three free kits, no custom colours, one game mode. Needs a window, an isolated save folder and MKP_DEMO=1:
##   MKP_DEMO=1 godot --path . --rendering-method gl_compatibility --resolution 1280x720 -s tests/demo_test.gd [-- <screenshot dir>]
var fails := 0
var shots := ""


func check(ok: bool, what: String) -> void:
	print(("PASS " if ok else "FAIL ") + what)
	fails += 0 if ok else 1


func shot(name_: String) -> void:
	if shots != "":
		await RenderingServer.frame_post_draw
		root.get_texture().get_image().save_png("%s/%s.png" % [shots, name_])


func texts(n: Node) -> String:
	var out := []
	for c in n.find_children("*", "Control", true, false):
		if (c is Label or c is Button) and c.is_visible_in_tree():
			out.append(c.text)
	return "\n".join(out)


func _initialize() -> void:
	_run()


func _run() -> void:
	if OS.get_cmdline_user_args().size() > 0:
		shots = OS.get_cmdline_user_args()[0]
	await process_frame
	check(KitDefs.Demo.on() and KitDefs.IDS == ["wolf", "chibi_phantom", "eclipse"], "three kits")
	for id in KitDefs.IDS:
		var d := KitDefs.get_def(id)
		check(int(d["price"]) == 0 and int(d["need_followers"]) == 0 and AppMarket.art(id) != null, "%s is free and has a shop picture" % id)
		check(ModelView.KitPacks.has(ModelView.KitPacks.booklet(id)) and DirAccess.dir_exists_absolute("res://booklet/" + id), "%s has a printed booklet" % id)
	for id in KitDefs.ALL:
		check(AppMarket.art(id) != null, "%s has a shop picture" % id)
	var eco := Economy.new()
	var title := TitleScreen.make(eco)
	root.add_child(title)
	await create_timer(1.5).timeout
	await shot("title")
	var started := [false]
	title.start_game.connect(func(): started[0] = true)
	title._on_chosen(1)
	check(started[0] and Profile.mode == Profile.CAREER and not title._picker.visible, "New Game starts at once, without a choice of modes")
	title.queue_free()
	eco.reset_all()
	KitDefs.selected = "wolf"
	var main: Node = load("res://scenes/main.tscn").instantiate()
	root.add_child(main)
	while main.get("hub") == null or FrameBudget.loading:
		await create_timer(0.25).timeout
	await create_timer(1.0).timeout
	var hub: StationHub = main.hub
	var col: Collection = main.col
	for n in range(0, 40, 5):
		check(String(Commissions.make(col, main.economy, n)["colour"]) == "" and String(Sponsors.make(col, main.economy, n)["type"]) != "colour", "order %d asks for no colour" % n)
	hub.show_room()
	hub.go("computer")
	await create_timer(1.8).timeout
	var pc: StationComputer = hub.station
	await shot("desktop")
	pc.os.open("market")
	pc.os.refresh()
	await create_timer(0.8).timeout
	await shot("market")
	var seen := texts(pc.os)
	check(seen.contains("23 more kits in the full game") and seen.contains("Eclipse"), "the shop shows the demo's kits and what the full game has")
	for id in ["chibi_phantom", "eclipse"]:
		pc.os.apps["market"].buy(id)
		check(int(col.stock.get(id, 0)) == 1, "%s can be taken for free" % id)
	await create_timer(2.2).timeout
	pc.os.open("supply")
	pc.os.refresh()
	await create_timer(0.5).timeout
	await shot("supply")
	check(not texts(pc.os).contains("Signal red") and texts(pc.os).contains("Precision nippers"), "the supply shop has tools but no paints")
	var m: Dictionary = col.add_model("eclipse", "prepainted", "storage")
	col.save()
	hub.go("paint", m["uid"])
	await create_timer(2.0).timeout
	await shot("booth")
	var booth: StationPaint = hub._stations["paint"]
	seen = texts(hub)
	check(not seen.contains("Free paint") and not seen.contains("Whole model") and seen.contains("original colours"), "the booth offers no custom colours")
	check(seen.contains("Matte coat") and seen.contains("Photograph"), "the booth still sands, coats and sends on")
	booth.start_free()
	check(not booth.free.on, "free paint stays shut")
	hub.to_bench()
	await create_timer(1.0).timeout
	main.wf._show_panel()
	await create_timer(1.5).timeout
	await shot("complete")
	seen = texts(main.wf._panel)
	check(seen.contains("Demo: 1 of 3 kits built") and not seen.contains("Customize"), "the finish card counts the demo's kits")
	print("DEMO %s" % ("PASS" if fails == 0 else "FAIL %d" % fails))
	quit(1 if fails else 0)
