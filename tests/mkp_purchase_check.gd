extends SceneTree
## Buys a kit and a tool through the redesigned computer on an isolated save and checks money and inventory.
func _initialize() -> void:
	_run()
func _run() -> void:
	KitDefs.selected = "wolf"
	var main: Node = load("res://scenes/main.tscn").instantiate(); root.add_child(main)
	await create_timer(1.5).timeout
	var hub: StationHub = main.hub; hub.to_bench(); hub.show_room(); hub.go("computer"); await create_timer(1.2).timeout
	var pc: StationComputer = hub.station; var fails := 0
	hub.eco.money = 1000
	var m0: int = hub.eco.money; var boxes0: int = hub.col.boxes.size() if "boxes" in hub.col else -1
	var why := pc.buy_kit("rhino") if hub.eco.has_kit("rhino") else "no"
	var def := KitDefs.get_def("wolf"); var w := pc.buy_kit("wolf")
	print("kit buy wolf: '%s' money %d -> %d" % [w, m0, hub.eco.money])
	if w != "" or hub.eco.money != m0 - pc.price_of("wolf"): fails += 1
	var m1: int = hub.eco.money; var r := Supplies.buy(hub.col, hub.eco, "tweezers")
	print("tool buy tweezers: '%s' money %d -> %d owns=%s" % [r, m1, hub.eco.money, Supplies.owns(hub.col, "tweezers")])
	if r != "" or hub.eco.money != m1 - int(Supplies.ITEMS["tweezers"]["price"]) or not Supplies.owns(hub.col, "tweezers"): fails += 1
	pc.os.open("supply"); pc.os.refresh(); pc.os.open("market"); pc.os.open("")
	print("PURCHASE_CHECK fails=%d" % fails); quit(0)
