extends SceneTree
func _initialize() -> void:
	KitDefs.selected = ""
	root.set_meta("title_seen", true)        # start on the kit list instead of the title screen
	var m = load("res://scenes/main.tscn").instantiate()
	root.add_child(m)
	_r.call_deferred(m)
func _r(m) -> void:
	for i in 20: await process_frame
	print("buy poor: '", m.economy.buy_kit("rhino",250,20), "'")
	m.economy.money = 300; m.economy.followers = 25
	m._fill_shop()
	for i in 10: await process_frame
	root.get_viewport().get_texture().get_image().save_png(OS.get_cmdline_user_args()[0])
	print("buy rich: '", m.economy.buy_kit("rhino",250,20), "' money ", m.economy.money, " owned ", m.economy.owned)
	var ok: bool = m.economy.has_kit("rhino") and m.economy.money == 50
	print("PASS" if ok else "FAIL: the kit was not bought at the list price")
	quit(0 if ok else 1)
