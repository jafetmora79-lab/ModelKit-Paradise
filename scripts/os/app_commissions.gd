class_name AppCommissions
extends OsApp
## CommissionDesk: customer orders for finished models.

const TABS := ["Requests", "Open orders", "Completed", "Sponsors"]

var tab := "Requests"


func title() -> String:
	return "CommissionDesk"


func _avatar(parent: Node) -> void:
	parent.add_child(OsIcon.make("user", 34, Color("42352a"), Color("ffbd63")))


func build(root: VBoxContainer) -> void:
	Commissions.tick(col(), eco())
	for text in Sponsors.tick(col(), eco()):
		os.notify(text)
	var j := Commissions._state(col())         # empty in a game that never ticks orders (Sandbox)
	var head := OsUi.flow(root)
	head.add_child(OsIcon.make("briefcase", 31, Color(HobbyOs.APPS["commissions"][3], 0.15), HobbyOs.APPS["commissions"][3]))
	OsUi.label(head, "CommissionDesk", "Heading")
	for t in TABS:
		var n := (j["offers"] as Array).size() if t == "Requests" else ((j["active"] as Array).size() if t == "Open orders" else 0)
		OsUi.chip(head, "%s (%d)" % [t, n] if n > 0 else t, t == tab, func():
			tab = t
			os.refresh()).name = "Tab" + t.replace(" ", "")
	var body := OsUi.scroll(root)
	match tab:
		"Requests": _requests(body, j["offers"])
		"Open orders": _orders(body, j["active"])
		"Sponsors": _sponsors(body)
		_: _done(body, j["done"])


func _head(c: VBoxContainer, o: Dictionary, note: String) -> void:
	var row := OsUi.hbox(c)
	_avatar(row)
	var v := OsUi.vbox(row, 0)
	v.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	OsUi.label(v, o["customer"]).add_theme_font_override("font", OsUi.bold())
	OsUi.label(v, note, "Muted", true)
	var money := OsUi.vbox(row, 0)
	OsUi.label(money, "$%d" % o["pay"], "Money").horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	OsUi.label(money, "+%d reputation" % o["rep"], "Muted")


func _wants(o: Dictionary) -> String:
	var parts := ["%s build or better" % Supplies.GRADES[int(o["grade"])]]
	if o["colour"] != "":
		parts.append("painted mostly %s" % String(PaintShop.PAINTS[o["colour"]][0]).to_lower())
	if o["topcoat"] != "":
		parts.append("%s topcoat" % o["topcoat"])
	if o["photo"]:
		parts.append("photographed first")
	if o["base"]:
		parts.append("on a display base")
	return "Wants: " + ", ".join(parts)


func _requests(body: VBoxContainer, offers: Array) -> void:
	if offers.is_empty():
		var c := OsUi.card(body, OsUi.SURFACE, 16)
		OsUi.label(c, "No requests right now. New customers write in as the day goes on.", "Muted", true)
		return
	var g := OsUi.grid(body, clampi(int((os.size.x - 96.0) / 360.0), 1, mini(3, offers.size())), 10)
	for o in offers:
		var c := OsUi.card(g, OsUi.SURFACE, 10)
		_head(c, o, "Deliver within %d days" % o["days"])
		OsUi.picture(c, AppMarket.art(o["kit"]), Vector2(0, 148), false)
		var v := OsUi.vbox(c, 2)
		v.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		OsUi.label(v, KitDefs.get_def(o["kit"])["title"], "Heading", true)
		OsUi.label(v, "\"%s\"" % o["why"], "Muted", true)
		OsUi.label(c, _wants(o), "Accent", true)
		OsUi.space(c)
		var a := OsUi.hbox(c)
		OsUi.button(a, "Accept order", func():
			var why := Commissions.accept(col(), int(o["id"]))
			os.notify(why if why != "" else "Order accepted from %s" % o["customer"], false)
			if why == "":
				tab = "Open orders"
			os.refresh(), "Primary").name = "Accept_%d" % o["id"]
		OsUi.button(a, "Decline", func():
			Commissions.decline(col(), int(o["id"]))
			os.refresh()).name = "Decline_%d" % o["id"]


func _orders(body: VBoxContainer, active: Array) -> void:
	if active.is_empty():
		var c := OsUi.card(body, OsUi.SURFACE, 16)
		OsUi.label(c, "No open orders. Accept a request to start one.", "Muted", true)
		return
	for o in active:
		var c := OsUi.card(body, OsUi.SURFACE, 10)
		_head(c, o, "%s  -  due in %s" % [KitDefs.get_def(o["kit"])["title"], time_left(float(o["due"]) - col().clock)])
		var mine: Array = col().models.filter(func(m): return m["kit"] == o["kit"])
		mine.sort_custom(func(a, b): return _score(o, a) > _score(o, b))
		var best: Dictionary = mine[0] if not mine.is_empty() else {}
		var row := OsUi.hbox(c, 12)
		var checks := OsUi.vbox(row, 2)
		checks.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		for r in Commissions.checklist(col(), o, best):
			OsUi.label(checks, ("Done   " if r[1] else "To do   ") + r[0], "Accent" if r[1] else "Muted", true)
		var side := OsUi.vbox(row, 4)
		if best.is_empty():
			var kit := String(o["kit"])
			if int(col().stock.get(kit, 0)) > 0 or not Collection.build_state(kit).is_empty():
				OsUi.button(side, "Build it", func():
					var why := hub().start_kit(kit)
					if why != "":
						os.notify(why, false), "Primary").name = "Build_%d" % o["id"]
			else:
				OsUi.button(side, "Buy the kit", func():
					(os.apps["market"] as AppMarket).detail = kit
					os.open("market"), "Primary").name = "BuyKit_%d" % o["id"]
		else:
			OsUi.label(side, "%s  (%s%s)" % [col().label(best), Supplies.GRADES[Supplies.grade(best)], ", quality %s" % best["q"]["rating"] if best.has("q") else ""])
			OsUi.button(side, "Ship it", ship.bind(int(o["id"]), String(best["uid"])), "Primary",
				Commissions.meets(col(), o, best)).name = "Ship_%d" % o["id"]
			var tools := OsUi.flow(side, 4)
			tools.custom_minimum_size.x = 250
			OsUi.button(tools, "Spray booth", func(): hub().go("paint", best["uid"]))
			OsUi.button(tools, "Photo tent", func(): hub().go("photo", best["uid"]))
			OsUi.button(tools, "Supplies", os.open.bind("supply"))


func _score(o: Dictionary, m: Dictionary) -> int:
	return Commissions.checklist(col(), o, m).filter(func(r): return r[1]).size()


func _sponsors(body: VBoxContainer) -> void:
	var j := Sponsors._state(col())
	OsUi.label(body, "Optional. No deadlines, and your model stays yours.", "Muted", true)
	for group in [["active", "Your sponsorships"], ["offers", "Offers"]]:
		if (j[group[0]] as Array).is_empty():
			continue
		OsUi.label(body, group[1], "Heading")
		var g := OsUi.grid(body, clampi(int((os.size.x - 96.0) / 360.0), 1, 2), 10)
		for o in j[group[0]]:
			var c := OsUi.card(g, OsUi.SURFACE, 10)
			OsUi.label(c, o["sponsor"], "Heading", true)
			OsUi.label(c, Sponsors.wants(o), "Accent", true)
			var reward := ["$%d" % o["money"]]
			if int(o["followers"]) > 0:
				reward.append("+%d followers" % o["followers"])
			if int(o["rep"]) > 0:
				reward.append("+%d reputation" % o["rep"])
			OsUi.label(c, "%s   |   Difficulty: %s" % [", ".join(reward), ["Easy", "Medium", "Hard"][int(o["level"]) - 1]], "Muted", true)
			if group[0] == "active":
				var p := Sponsors.progress(col(), eco(), o)
				OsUi.label(c, "Progress %d / %d" % [p[0], p[1]], "Money")
				continue
			var a := OsUi.hbox(c)
			OsUi.button(a, "Accept", func():
				var why := Sponsors.accept(col(), eco(), int(o["id"]))
				os.notify(why if why != "" else "Sponsorship accepted from %s" % o["sponsor"], false)
				os.refresh(), "Primary").name = "Sponsor_%d" % o["id"]
			OsUi.button(a, "Decline", func():
				Sponsors.decline(col(), int(o["id"]))
				Sponsors.tick(col(), eco())
				os.refresh()).name = "SponsorNo_%d" % o["id"]
	if not (j["done"] as Array).is_empty():
		OsUi.label(body, "Completed", "Heading")
		for d in j["done"]:
			OsUi.label(body, "%s  -  %s  -  $%d" % [d["sponsor"], d["what"], d["money"]], "Muted", true)


static func time_left(minutes: float) -> String:
	if minutes >= Commissions.DAY:
		var d := int(ceil(minutes / Commissions.DAY))
		return "%d days" % d
	return "%d hours" % maxi(int(ceil(minutes / 60.0)), 1)


func ship(order: int, uid: String) -> void:
	var o := Commissions.find(col().jobs["active"], order)
	var why := Commissions.deliver(col(), eco(), order, uid)
	if why == "":
		os.notify("%s received the model and paid $%d" % [o["customer"], o["pay"]])
		tab = "Completed"
		hub().refresh_world()
	else:
		os.notify(why, false)
	os.refresh()


func _done(body: VBoxContainer, done: Array) -> void:
	if done.is_empty():
		var c := OsUi.card(body, OsUi.SURFACE, 16)
		OsUi.label(c, "Delivered orders are listed here.", "Muted")
		return
	for d in done:
		var c := OsUi.card(body, OsUi.SURFACE, 8)
		var row := OsUi.hbox(c)
		_avatar(row)
		OsUi.label(row, "%s received a %s  -  %s" % [d["customer"], KitDefs.get_def(d["kit"])["title"], os.ago(d["t"])], "", true)
		OsUi.label(row, "$%d" % d["pay"], "Money")
