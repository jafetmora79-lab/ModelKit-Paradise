extends SceneTree
## The completion card: what it says, and that its actions register the model once. Isolated save folder only.
##   godot --path . -s tests/completion_test.gd [-- shot.png]
var ok := true


func _initialize() -> void:
	_run()


func check(cond: bool, what: String) -> void:
	print(("ok   " if cond else "FAIL ") + what)
	ok = ok and cond


func button(card: Node, text: String) -> Button:
	for b in card.find_children("*", "Button", true, false):
		if (b as Button).text == text:
			return b
	return null


func _run() -> void:
	await process_frame
	root.set_meta("title_seen", true)
	Economy.new().reset_all()
	KitDefs.selected = "wolf"
	var m: Node = load("res://scenes/main.tscn").instantiate()
	root.add_child(m)
	for i in 4000:
		if m.get("wf") != null and m.wf.box != null and m.hub != null and not FrameBudget.loading:
			break
		await process_frame
	await create_timer(0.6).timeout
	var wf = m.wf
	wf.choose_finish("prepainted")
	wf.done = true
	wf._celebrated = true
	wf._build_time = 754.0
	wf._show_panel()
	await create_timer(1.0).timeout
	var card: Node = wf._panel
	var about := card.find_child("About", true, false) as Label
	check(about != null and "pieces" in about.text and "12 min 34 s" in about.text and "Factory colours" in about.text and "First" in about.text, "piece count, build time, style, first time: %s" % (about.text if about != null else "-"))
	for t in ["Photograph model", "Place in display cabinet", "Store model", "Start another project", "Return to workshop"]:
		check(button(card, t) != null, "action: " + t)
	var args := OS.get_cmdline_user_args()
	if args.size() > 0 and DisplayServer.get_name() != "headless":
		root.get_viewport().get_texture().get_image().save_png(args[0])
	button(card, "Store model").pressed.emit()
	await create_timer(0.5).timeout
	check(m.col.models.size() == 1 and String(m.col.models[0]["loc"]) == "storage", "stored, one model")
	m.hub.to_bench()
	await create_timer(1.0).timeout
	wf._show_panel()
	await process_frame
	check("number 2" not in (wf._panel.find_child("About", true, false) as Label).text, "the same model is not counted as a second one")
	var ev := InputEventKey.new()
	ev.keycode = KEY_ESCAPE
	ev.pressed = true
	Input.parse_input_event(ev)
	await create_timer(0.5).timeout
	check(not is_instance_valid(wf._panel), "Escape skips the card")
	check(m.col.models.size() == 1, "still one model")
	print("COMPLETION " + ("PASS" if ok else "FAIL"))
	quit(0 if ok else 1)
