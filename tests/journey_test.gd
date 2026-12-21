extends SceneTree
## Whole-game journeys played with real mouse and key events (title, unboxing, cutting, joining, streaming, painting,
## photo, cabinet, quit, continue). Needs a window and an EMPTY save folder (set APPDATA to a throwaway directory):
##   godot --rendering-method gl_compatibility --resolution 1280x720 --path . -s tests/journey_test.gd -- career [shots_dir]
##   godot ... -s tests/journey_test.gd -- sandbox
## It moves the mouse cursor: leave the machine alone while it runs.
## Assembly is long, so a few pieces are cut and joined by hand and the rest is completed through the workbench's own
## cut/merge calls. Those lines are printed as "AUTO".
var ok := true
var pos := Vector2(640, 360)
var mode := "career"
var shots := ""
var main: Node
var step := 0


func check(c: bool, what: String) -> void:
	print(("ok   " if c else "FAIL ") + what)
	ok = ok and c


func wait(s: float) -> void:
	await create_timer(s).timeout


func shot(name_: String) -> void:
	if shots == "":
		return
	await RenderingServer.frame_post_draw
	step += 1
	root.get_texture().get_image().save_png("%s/%s_%02d_%s.png" % [shots, mode, step, name_])


func motion(p: Vector2, mask := 0) -> void:
	var e := InputEventMouseMotion.new()
	e.position = p
	e.global_position = p
	e.relative = p - pos
	e.button_mask = mask
	Input.warp_mouse(p)                           # the nippers follow the real cursor position, not the event
	Input.parse_input_event(e)
	pos = p


func button_event(b: int, down: bool, at: Vector2) -> void:
	var e := InputEventMouseButton.new()
	e.button_index = b
	e.pressed = down
	e.position = at
	e.global_position = at
	e.button_mask = (1 << (b - 1)) if down else 0
	Input.parse_input_event(e)


func click(at: Vector2) -> void:
	motion(at)
	await wait(0.05)
	button_event(MOUSE_BUTTON_LEFT, true, at)
	await wait(0.06)
	button_event(MOUSE_BUTTON_LEFT, false, at)
	await wait(0.2)


func drag(from: Vector2, to: Vector2, steps := 14) -> void:
	motion(from)
	await wait(0.05)
	button_event(MOUSE_BUTTON_LEFT, true, from)
	await wait(0.05)
	for i in range(1, steps + 1):
		motion(from.lerp(to, float(i) / steps), MOUSE_BUTTON_MASK_LEFT)
		await wait(0.03)
	button_event(MOUSE_BUTTON_LEFT, false, to)
	await wait(0.4)


func key(k: int) -> void:
	for down in [true, false]:
		var e := InputEventKey.new()
		e.keycode = k
		e.physical_keycode = k
		e.pressed = down
		Input.parse_input_event(e)
		await wait(0.05)


## The visible, enabled button whose text starts with `text`, anywhere under `from`.
func find_button(text: String, from: Node = null) -> BaseButton:
	for n in (from if from != null else root).find_children("*", "Button", true, false):
		var b := n as Button
		if b.is_visible_in_tree() and not b.disabled and b.text.strip_edges().begins_with(text):
			return b
	return null


func scroll_into_view(c: Control) -> void:
	var p: Node = c.get_parent()
	while p != null and not p is ScrollContainer:
		p = p.get_parent()
	if p != null:
		(p as ScrollContainer).ensure_control_visible(c)
		await process_frame
		await process_frame


func press(text: String, what := "") -> bool:
	await wait(0.25)
	var b := find_button(text)
	if b == null:
		check(false, "button '%s' %s" % [text, what])
		return false
	await scroll_into_view(b)
	await click(b.get_global_rect().get_center())
	await wait(0.3)
	return true


func ready_world() -> void:
	var saw_loading := false
	for i in 6000:
		if main.get_node_or_null("CinematicIntro") != null:
			break                                  # a new game: the introduction is up
		if i > 5 and main.get("hub") != null and main.hub.current == "":
			saw_loading = true                      # still on its way in
			await process_frame
			continue
		if FrameBudget.loading:
			saw_loading = true
		elif main.get("wf") != null and main.wf != null and main.wf.box != null and main.hub != null and i > 5:
			break
		await process_frame
	await wait(1.0)
	print("INFO loading screen seen: ", saw_loading)
	if saw_loading:
		step += 0
	_loaded_with_screen = _loaded_with_screen or saw_loading

var _loaded_with_screen := false


func boot() -> void:
	main = load("res://scenes/main.tscn").instantiate()
	root.add_child(main)
	current_scene = main                         # changing kits reloads the current scene, as in the game
	await wait(1.5)


func title_click(index: int) -> void:
	var title: Node = main.find_child("*", false, false)
	for c in main.get_children():
		if c is TitleScreen:
			title = c
	var b: Button = (title as TitleScreen)._menu.buttons[index]
	await click(b.get_global_rect().get_center())
	await wait(0.4)


func room_tag(id: String) -> void:
	await wait(0.8)
	var tag := main.hub.find_child("Tag_" + id, true, false) as Control
	if tag == null or not tag.is_visible_in_tree():
		check(false, "room has a clickable name for " + id)
		return
	await click(tag.get_global_rect().get_center())
	await wait(1.6)


## A control drawn on the in-game computer screen.
func tap_pc(name_: String) -> void:
	await wait(0.4)
	var pc := main.hub.station as StationComputer
	var b := pc.os.find_child(name_, true, false) as Control if pc != null else null
	if b == null:
		check(false, "computer control " + name_)
		return
	await scroll_into_view(b)
	await click(pc._overlay.position + b.get_global_rect().get_center() * pc._overlay.size / Vector2(pc.screen.size_2d_override))
	await wait(0.5)


## The shop, from wherever the computer is: its tile on the home screen, or its dock icon inside another app.
func open_market() -> void:
	await wait(0.8)
	var pc := main.hub.station as StationComputer
	if pc.os.current == "market":
		return
	if pc.os.find_child("Dock_market", true, false) != null:
		await tap_pc("Dock_market")
		return
	for l in pc.os.find_children("*", "Label", true, false):
		if (l as Label).text == "KitMarket" and (l as Label).is_visible_in_tree():
			await click(pc._overlay.position + (l as Label).get_global_rect().get_center() * pc._overlay.size / Vector2(pc.screen.size_2d_override))
			await wait(0.8)
			return
	check(false, "a way into KitMarket")


func project(p: Vector3) -> Vector2:
	return main.wf.rig.camera.unproject_position(p)


## Where on screen the next uncut gate of `part` is (the middle of its two ends).
func gate_pos(part: String) -> Vector2:
	var wb: Workbench = main.wf
	for rec in wb.kit._gates.get(part, []):
		if not rec["cut"] and rec.get("part") != null:
			var seg: Array = wb._gate_segment(rec)
			if not seg.is_empty():
				return project((seg[0] as Vector3).lerp(seg[1], 0.5))
	return Vector2(-1, -1)


## A point on the topmost bag in the box that a click would really hit, and which bag it is.
func bag_on_top() -> Array:
	var wb: Workbench = main.wf
	for i in wb.box._bag_proxies.size():
		var at := project(wb.box.bag_node(i).global_position)
		for off in [Vector2.ZERO, Vector2(20, 0), Vector2(-20, 0), Vector2(0, 14), Vector2(0, -14)]:
			var hit: Dictionary = wb._ray(at + off)
			if not hit.is_empty() and (hit["collider"] as Node).has_meta("act") and String((hit["collider"] as Node).get_meta("act")) == "bag":
				return [int((hit["collider"] as Node).get_meta("bag")), at + off]
	return [0, project(wb.box.bag_node(0).global_position)]


func _initialize() -> void:
	_run()


func _run() -> void:
	var args := OS.get_cmdline_user_args()
	mode = args[0] if args.size() > 0 else "career"
	shots = args[1] if args.size() > 1 else ""
	var career := mode == "career"
	await process_frame
	process_frame.connect(func(): _loaded_with_screen = _loaded_with_screen or FrameBudget.loading)
	var career_before := FileAccess.get_file_as_string(Profile.path("save.json", Profile.CAREER)) if not career else ""
	await boot()

	# ---- title screen: New Game, then the mode card
	await shot("title")
	await title_click(1)
	await press("Start " + ("Career" if career else "Sandbox"), "on the mode card")
	if find_button("Erase and start") != null:
		await press("Erase and start")
	await ready_world()
	check(Profile.mode == (Profile.CAREER if career else Profile.SANDBOX), "%s game started from the title screen" % mode)
	check(main.get_node_or_null("CinematicIntro") != null, "the introduction plays for a new game")
	var esc := InputEventKey.new()
	esc.keycode = KEY_ESCAPE
	esc.pressed = true
	Input.parse_input_event(esc)
	for i in 3:
		await process_frame
	check(main.get_node_or_null("CinematicIntro") == null and main.hub.current == "", "Escape skips it, to the workbench")
	for i in 5:
		await process_frame
	var offer := main.get_node_or_null("AdoptCat") as AdoptCat
	check(offer != null, "a new game offers the cat")
	if offer != null:
		offer.decide(true)                       # AUTO: adopted, so the rest of the journey runs with the cat about
	main.hub.show_room()                        # AUTO: the journey goes on from the room
	print("AUTO back to the room after the introduction")
	await wait(1.0)
	await shot("room")

	# ---- obtain a kit
	var money0: int = main.economy.money
	if career:
		await room_tag("computer")
		check(main.hub.current == "computer", "computer opened by clicking it")
		await shot("computer")
		key(KEY_ESCAPE)
		await wait(1.0)
		if main.hub.current == "computer":
			key(KEY_ESCAPE)
			await wait(1.0)
	else:
		check(main.col.stock.size() >= 1 and KitDefs.IDS.all(func(i): return main.economy.has_kit(i)), "sandbox: all %d kits are open" % KitDefs.IDS.size())
		check(main.col.paints.size() == PaintShop.PAINTS.size(), "sandbox: every paint owned")
		await room_tag("computer")
		await open_market()
		var in_categories := {}
		for c in AppMarket.CATEGORIES:
			for id in AppMarket.CATEGORIES[c]:
				in_categories[id] = true
		check(KitDefs.IDS.all(func(id): return in_categories.has(id)), "every kit is listed in a shop category")
		check(money0 == main.economy.money, "nothing to pay for in Sandbox")
		main.hub.show_room()
		await wait(0.8)

	# ---- unbox
	await room_tag("bench")
	if main.hub.current != "bench":
		main.hub.to_bench()
		await wait(2.0)
		print("AUTO walked to the bench")
	var wb: Workbench = main.wf
	check(wb != null and wb.box != null, "at the workbench with a kit")
	if wb.finish == "":
		await press("Pre-painted", "finish choice")
		if wb.finish == "":
			wb.choose_finish("prepainted")
			print("AUTO chose the factory finish")
	await wait(1.0)
	if wb.unwrap != null:
		await shot("wrapped")
		await press("Quick unwrap")
		for i in 200:
			if wb.unwrap == null:
				break
			await wait(0.1)
		check(wb.unwrap == null, "shrink wrap removed")
	var box_obj: PhysObj = wb._objs["box"]
	# drag the cover off by its top
	var top := box_obj.global_position + Vector3(0, wb.box.box_h + 0.6, 0)
	await drag(project(top), project(top + Vector3(22, 0, -2)), 20)
	await wait(1.5)
	check(not wb.lid_on, "cover dragged off the box")
	await shot("open_box")
	# the booklet lies on the bags: lift it out first
	var book: Node3D = wb.box.find_child("Booklet*", true, false) as Node3D
	var book_at := project(box_obj.global_position + Vector3(0, wb.box.box_h, 0))
	await drag(book_at, project(Vector3(14, 1.5, -6)), 18)
	await wait(1.5)
	check(wb._objs.has("manual") and not wb._within(box_obj, wb._objs["manual"].global_position), "manual lifted out of the box")
	var top_bag := bag_on_top()
	await drag(top_bag[1], project(Vector3(-4, 1.5, -2)), 18)
	await wait(1.5)
	var bi: int = top_bag[0]
	check(wb._objs.has("bag%d" % bi) and not wb._bag_in_box(wb._objs["bag%d" % bi]), "bag %d lifted out onto the mat" % bi)
	var bag_node: Node3D = wb.box.bag_node(bi)
	var w := wb.box.bag_width(bi)
	var h := wb.box.bag_half(bi)
	await drag(project(bag_node.to_global(Vector3(-w / 2.0 + 0.5, 0.2, h - 0.5))), project(bag_node.to_global(Vector3(w / 2.0 + 0.5, 0.2, h - 0.5))), 22)
	await wait(1.0)
	check(wb.box.bag_state[bi] in ["torn", "open"], "bag torn open with a drag (%s)" % wb.box.bag_state[bi])
	await shot("bag_open")
	for i in wb.box._bag_proxies.size():
		if i != bi:
			wb.take_bag(i)
			wb.box.finish_tear(i)
		for j in wb.box._bag_proxies[i].size():
			wb.box.take_runner(i, j, true)
			await wait(0.6)
	print("AUTO opened the other bags and slid all the runners out")
	await wait(2.0)

	# ---- stream, then cut with real clicks while it runs
	wb.leave_mode()
	await wait(1.0)
	main.hub.go("computer", "live")
	await wait(2.0)
	var heard: Array = []
	main.stream.chat_line.connect(func(u, t): heard.append(u + ": " + t))
	await tap_pc("StartStream")
	check(main.stream.is_live(), "stream started from the computer")
	main.hub.to_bench()
	await wait(2.0)
	var cut_done := 0
	var st: PhysObj = wb._station
	if st == null:
		var runners: Array = wb._objs.values().filter(func(o): return o.kind == "runner")
		await click(project(runners[0].global_position))
		await wait(1.5)
		st = wb._station
	if st == null and not wb._objs.values().filter(func(o): return o.kind == "runner").is_empty():
		wb.enter_cut(wb._objs.values().filter(func(o): return o.kind == "runner")[0])
		await wait(1.5)
		st = wb._station
		print("AUTO put a runner on the cutting station")
	check(st != null, "a runner is on the cutting station")
	for part in wb.kit.runner_parts[st.get_meta("rn")]:
		for n in 4:
			if wb.kit.cut[part]:
				break
			var at := gate_pos(part)
			if at.x < 0.0:
				break
			motion(at)
			await wait(0.3)
			await click(at)
			await wait(0.7)
		if wb.kit.cut[part]:
			cut_done += 1
	check(cut_done >= 2, "%d pieces cut off the runner with mouse clicks" % cut_done)
	await shot("cut")
	for i in 60:
		main.stream._process(0.5)
	await wait(0.5)
	print("INFO viewers %d, chat: %s" % [int(main.stream.s.get("viewers", 0)), str(heard.slice(0, 4))])
	check(main.stream.is_live() and not heard.is_empty(), "the stream runs while building and the chat talks (%d lines)" % heard.size())
	await shot("streaming")
	var money1: int = main.economy.money
	var fol1: int = main.economy.followers

	# ---- join two pieces by hand
	wb.leave_mode()
	await wait(1.0)
	for part in wb.kit.parts:
		if not wb.kit.cut[part]:
			for gi in (wb.kit._gates.get(part, []) as Array).size():
				wb._cut({"part": part, "idx": gi})
				while wb._cutting:                   # one cut at a time, as at the bench
					await process_frame
	print("AUTO cut the remaining pieces")
	await wait(3.0)
	wb.leave_mode()
	wb.gather()
	await wait(2.0)

	# ---- complete the model
	var guard := 0
	while wb._clusters().size() > 2 and guard < 80:
		guard += 1
		var joined := false
		var list: Array = wb._clusters()
		for x in list:
			for y in list:
				if not joined and x != y:
					var js: Array = wb.asm.between(x.get_meta("members"), y.get_meta("members"))
					if not js.is_empty():
						wb.merge(x, y, js[0])
						joined = true
		if not joined:
			break
		await wait(0.45)
	print("AUTO joined all but the last pair (%d clusters left)" % wb._clusters().size())
	var last: Array = wb._clusters()
	if last.size() == 2:                          # the last join goes through two-part assembly, as a player's does
		var fb := wb.focus_build
		var strokes := 0                          # with a sander owned (Sandbox), rough gates must be cleaned before a join
		for o in last:
			while not wb.cleanup_list(o).is_empty() and strokes < 300:
				wb._selected = o
				wb.sand_stroke(wb.cleanup_list(o)[0])
				strokes += 1
				await wait(0.02)
		if strokes > 0:
			print("AUTO sanded the gates that needed it (%d strokes)" % strokes)
		fb.enter_pair(last[0], last[1])
		await wait(1.2)
		var js: Array = wb.asm.between(fb.mover.get_meta("members"), fb.base.get_meta("members"))
		if not js.is_empty():
			fb.joint = js[0]
			fb._join()
			await wait(1.5)
		check(wb._clusters().size() == 1, "last two pieces joined in two-part assembly")
		if find_button("Store model") == null:
			key(KEY_ESCAPE)                       # set the model down
		await wait(2.0)
	await wait(2.0)
	if not wb.done:
		var disp := find_button("Display model")
		if disp != null:
			await click(disp.get_global_rect().get_center())
		await wait(3.0)
	check(wb.done or find_button("Store model") != null, "model complete")
	if main.stream.is_live():
		main.hub.go("computer", "live")
		await wait(2.0)
		await tap_pc("EndStream")
		check(not main.stream.is_live(), "stream ended with its button")
		main.hub.to_bench()
		await wait(2.0)
	if career:
		check(main.economy.money > money0 - 1 and (main.economy.money > money1 or main.economy.followers > fol1), "stream paid: $%d -> $%d, followers %d -> %d" % [money1, main.economy.money, fol1, main.economy.followers])
	else:
		check(main.economy.money == money0 or main.economy.money >= money0, "sandbox money unaffected by limits")
	await shot("complete")
	var card_btn := find_button("Store model")
	if card_btn == null:
		wb._show_panel()
		await wait(1.0)
		card_btn = find_button("Store model")
		print("AUTO reopened the completion card")
	await press("Store model", "on the completion card")
	await wait(1.0)
	var mine: Array = main.col.models
	check(mine.size() == 1 and mine[0]["loc"] == "storage", "one finished model in storage (%d)" % mine.size())
	var uid: String = mine[0]["uid"] if not mine.is_empty() else ""

	# ---- paint it
	main.hub.show_room()
	await wait(1.0)
	await room_tag("paint")
	check(main.hub.current == "paint", "spray booth opened (%s)" % main.hub.current)
	await press("Bring ", "model into the booth")
	await wait(1.0)
	var paint := main.hub.station as StationPaint
	await press("Whole model", "paint scope")
	var swatch: Button = null
	for n in root.find_children("*", "Button", true, false):
		var b := n as Button
		if b.is_visible_in_tree() and b.text == "" and b.tooltip_text != "" and b.custom_minimum_size == Vector2(44, 44):
			swatch = b
	if swatch != null:
		await scroll_into_view(swatch)
		await click(swatch.get_global_rect().get_center())
		await wait(0.5)
	await press("Save paint")
	var rec: Dictionary = main.col.model(uid)
	check(not (rec.get("colors", {}) as Dictionary).is_empty(), "paint saved on the model (%d pieces)" % (rec.get("colors", {}) as Dictionary).size())
	await shot("painted")

	# ---- photograph it
	var photos0: int = main.col.photos.size()
	await press("Photograph", "from the booth")
	await wait(2.0)
	await press("TAKE PHOTOGRAPH")
	await wait(4.0)
	await press("Save photograph", "on the review")
	await wait(1.0)
	check(main.col.photos.size() == photos0 + 1, "photograph taken (%d)" % main.col.photos.size())
	await shot("photo")
	main.hub.show_room()
	await wait(1.0)

	# ---- cabinet
	await room_tag("cabinet")
	check(main.hub.current == "cabinet", "cabinet opened (%s)" % main.hub.current)
	await press("Wolf Mech", "the model in the cabinet list")
	if find_button("Confirm placement") != null:
		await press("Confirm placement")
	rec = main.col.model(uid)
	check(rec.get("loc", "") == "cabinet", "model stands in compartment %s" % rec.get("slot", "-"))
	await shot("cabinet")

	# ---- an unfinished project on the bench, save through the pause menu, quit, continue
	main.hub.show_room()
	await wait(1.0)
	if career:                                  # a second box, bought with the stream money
		await room_tag("computer")
		var shop := main.hub.station as StationComputer
		await open_market()
		var money_shop: int = main.economy.money
		await tap_pc("Buy_wolf")
		if is_instance_valid(main.receipt_layer):
			await click(Vector2(40, 40))
		check(int(main.col.stock.get("wolf", 0)) == 1 and main.economy.money < money_shop, "bought another box: $%d -> $%d" % [money_shop, main.economy.money])
		main.hub.show_room()
		await wait(1.0)
	var started := ""
	if career:
		started = main.hub.start_kit("wolf")
	else:                                       # Sandbox: the shop's Build button opens another copy of the same kit
		await room_tag("computer")
		await open_market()
		await tap_pc("Buy_wolf")
	if started != "":
		check(false, "second project: " + started)
	await wait(2.0)
	main = current_scene
	await ready_world()
	wb = main.wf
	var second := started == ""
	check(String(main.kit.def["id"]) == "wolf" and wb.lid_on, "a second, fresh copy of the same kit is on the bench")
	if second:
		main.hub.to_bench()
		await wait(2.0)
		if wb.finish == "":
			wb.choose_finish("prepainted")
		if wb.unwrap != null:
			await press("Quick unwrap")
			await wait(4.0)
		var t := (wb._objs["box"] as PhysObj).global_position + Vector3(0, wb.box.box_h + 0.6, 0)
		await drag(project(t), project(t + Vector3(-18, 0, 6)), 20)
		await wait(1.5)
		check(not wb.lid_on, "second box opened")
	var kit_id := String(main.kit.def["id"])
	var expect := {"money": main.economy.money, "followers": main.economy.followers, "models": main.col.models.size(),
		"loc": main.col.model(uid).get("loc", ""), "streams": int(main.economy.stream_meta.get("streams", 0))}
	main.notification(Node.NOTIFICATION_WM_CLOSE_REQUEST)        # what closing the window sends the game
	main.free()
	root.remove_meta("title_seen")
	KitDefs.selected = ""
	await wait(1.0)
	await boot()
	await title_click(0)
	if find_button("Continue Career" if career else "Continue Sandbox") != null:
		await press("Continue Career" if career else "Continue Sandbox")
	await ready_world()
	check(main.economy.money == expect["money"] and main.economy.followers == expect["followers"], "continue: money and followers as left ($%d, %d)" % [main.economy.money, main.economy.followers])
	check(main.col.models.size() == expect["models"] and main.col.model(uid).get("loc", "") == expect["loc"], "continue: the model is where it was left (%s)" % expect["loc"])
	check(int(main.economy.stream_meta.get("streams", 0)) == expect["streams"] and not main.stream.is_live(), "continue: stream history kept, not paid again")
	if second:
		check(String(main.kit.def["id"]) == kit_id and not main.wf.lid_on, "continue: the unfinished %s is still open" % kit_id)
	await shot("continued")
	if not career:
		check(FileAccess.get_file_as_string(Profile.path("save.json", Profile.CAREER)) == career_before, "the Career save was not touched by Sandbox play")
	print("INFO loading screen seen at least once: ", _loaded_with_screen)
	print("JOURNEY %s %s" % [mode, "PASS" if ok else "FAIL"])
	quit(0 if ok else 1)
