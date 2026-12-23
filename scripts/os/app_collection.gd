class_name AppCollection
extends OsApp
## MyCollection: the same persistent models the room shows, as a dashboard. Nothing here copies a model.

const TABS := ["Completed models", "In-progress projects", "Unopened kits", "Display cabinet"]

var tab := "Completed models"
var picked := ""                 # model being inspected
var slot := "A1"
var moving := ""


func title() -> String:
	return "MyCollection"


func back() -> bool:
	if moving != "":
		moving = ""
		return true
	if picked != "":
		picked = ""
		return true
	return false


## How far an unfinished build is, from its save (0 - 1): cutting counts half, joining the other half.
static func progress(id: String) -> float:
	var state := Collection.build_state(id)
	if state.is_empty():
		return 0.0
	var total := float(StationComputer.pieces(id))
	var cut := 0
	for k in state.get("gates", {}):
		var g: Array = state["gates"][k]
		if not g.is_empty() and g.all(func(v): return bool(v)):
			cut += 1
	var joined := 0
	for c in state.get("clusters", []):
		if (c["m"] as Array).size() > 1:
			joined += (c["m"] as Array).size()
	return clampf((cut + joined) / (2.0 * total), 0.0, 1.0)


func build(root: VBoxContainer) -> void:
	var head := OsUi.flow(root)
	head.add_child(OsIcon.make("grid", 31, Color(HobbyOs.APPS["collection"][3], 0.15), HobbyOs.APPS["collection"][3]))
	OsUi.label(head, "MyCollection", "Heading")
	for t in TABS:
		OsUi.chip(head, t, t == tab, func():
			tab = t
			picked = ""
			moving = ""
			os.refresh()).name = "Tab" + t.replace(" ", "").replace("-", "")
	var body := OsUi.scroll(root)
	if picked != "" and not col().model(picked).is_empty():
		_inspect(body, col().model(picked))
		return
	match tab:
		"Completed models": _completed(body)
		"In-progress projects": _projects(body)
		"Unopened kits": _sealed(body)
		_: _cabinet(body)


func _cols() -> int:
	return clampi(int((os.size.x - 100.0) / 258.0), 2, 4)


func _painted(m: Dictionary) -> String:
	if ModelView.PaintArt.is_custom(m):
		return "Your own paint"
	var n: int = (m.get("colors", {}) as Dictionary).size()
	return "Custom paint: %d parts" % n if n > 0 else "Factory colours"


func _empty(body: VBoxContainer, text: String) -> void:
	var c := OsUi.card(body, OsUi.SURFACE, 18)
	OsUi.label(c, text, "Muted", true)


func _completed(body: VBoxContainer) -> void:
	if col().models.is_empty():
		_empty(body, "No finished models yet. Complete a build at the workbench and it appears here.")
		return
	var g := OsUi.grid(body, _cols())
	for m in col().models:
		var c := OsUi.card(g, OsUi.SURFACE, 8)
		OsUi.picture(c, Thumbs.model(hub(), m), Vector2(0, 124), false)
		OsUi.label(c, col().label(m)).add_theme_font_override("font", OsUi.bold())
		OsUi.label(c, col().where(m), "Accent")
		OsUi.label(c, _painted(m), "Muted")
		if m.has("q"):
			OsUi.label(c, "Build quality %s (%d)" % [m["q"]["rating"], int(m["q"]["score"])], "Accent")
		var row := OsUi.flow(c, 4)
		OsUi.button(row, "Inspect", func():
			picked = m["uid"]
			os.refresh()).name = "Inspect_" + String(m["uid"])
		OsUi.button(row, "Locate", os.pc.locate.bind(m["uid"]))


func _inspect(body: VBoxContainer, m: Dictionary) -> void:
	OsUi.button(body, "Back to the collection", func():
		picked = ""
		os.refresh(), "Ghost", true, "back")
	var row := OsUi.hbox(body, 16)
	var w := clampf(os.size.x * 0.36, 260.0, 460.0)
	OsUi.picture(row, Thumbs.model(hub(), m), Vector2(w, w * 0.6667), false)
	var v := OsUi.vbox(row, 8)
	v.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	OsUi.label(v, col().label(m), "Display")
	OsUi.label(v, col().where(m), "Accent")
	if m.has("q"):
		OsUi.label(v, "Build quality %s - %s (%d / 100)" % [m["q"]["rating"], GateQuality.rating_name(String(m["q"]["rating"])), int(m["q"]["score"])], "Accent")
	OsUi.label(v, "%s.  %s." % [_painted(m), "%d photographs saved" % col().photos.filter(func(p): return p["model"] == m["uid"]).size()], "Muted", true)
	var a := OsUi.flow(v)
	OsUi.button(a, "Locate", os.pc.locate.bind(m["uid"]), "Primary")
	OsUi.button(a, "Paint it", func(): hub().go("paint", m["uid"]), "", true, "brush")
	OsUi.button(a, "Photograph it", func(): hub().go("photo", m["uid"]), "", true, "camera")
	if ArticulationTuned.has(String(m["kit"])):
		OsUi.button(a, "Move its parts", func(): hub().go("play", m["uid"]))
	OsUi.button(a, "Choose compartment", func():
		moving = m["uid"]
		picked = ""
		tab = "Display cabinet"
		os.refresh(), "", true, "cabinet")
	if m["loc"] == "cabinet":
		OsUi.button(a, "Return to storage", func():
			col().move(m["uid"], "storage")
			hub().refresh_world()
			os.refresh())


func _projects(body: VBoxContainer) -> void:
	var any := false
	var g := OsUi.grid(body, _cols())
	for id in KitDefs.IDS:
		var state := Collection.build_state(id)
		if state.is_empty() or Collection.build_finished(state):
			continue
		any = true
		var c := OsUi.card(g, OsUi.SURFACE, 8)
		OsUi.picture(c, AppMarket.art(id), Vector2(0, 134))
		OsUi.label(c, KitDefs.get_def(id)["title"], "Heading", true).add_theme_font_size_override("font_size", 20)
		var on_bench: bool = id == hub().kit.def["id"] and not col().bench_empty
		OsUi.label(c, "On the workbench" if on_bench else "Stored on the shelves", "Accent")
		var p := progress(id)
		var bar := ProgressBar.new()
		bar.value = p * 100.0
		bar.show_percentage = false
		bar.custom_minimum_size = Vector2(0, 8)
		c.add_child(bar)
		OsUi.label(c, "%d%% complete" % roundi(p * 100.0), "Muted")
		var row := OsUi.flow(c, 4)
		OsUi.button(row, "Resume", func():
			if on_bench:
				hub().to_bench()
			else:
				var why := hub().start_kit(id)
				if why != "":
					os.notify(why), "Primary").name = "Resume_" + id
		if not on_bench:
			OsUi.button(row, "Locate", func(): hub().go("shelves", id))
	if not any:
		_empty(body, "No unfinished builds.")


func _sealed(body: VBoxContainer) -> void:
	var count := 0
	for amount in col().stock.values():
		count += int(amount)
	OsUi.label(body, "%d unopened boxes   /   %d finished models" % [count, col().models.size()], "Muted")
	var g := OsUi.grid(body, _cols())
	var any := false
	for id in KitDefs.IDS:
		var n := int(col().stock.get(id, 0))
		if n <= 0:
			continue
		any = true
		var c := OsUi.card(g, OsUi.SURFACE, 8)
		OsUi.picture(c, AppMarket.art(id), Vector2(0, 134))
		OsUi.label(c, KitDefs.get_def(id)["title"], "Heading", true).add_theme_font_size_override("font_size", 20)
		var on_bench: bool = id == hub().kit.def["id"] and not col().bench_empty and not col().opened.get(id, false)
		var shelved := n - (1 if on_bench else 0)
		OsUi.label(c, "%d shelved%s" % [shelved, "  ·  1 on bench" if on_bench else ""], "Accent", true)
		OsUi.button(c, "Locate box", func():
			if shelved > 0:
				hub().go("shelves", id)
			else:
				hub().to_bench())
	if not any:
		_empty(body, "No unopened kits. KitMarket delivers to your shelves.")


func _set_led(on: bool, color: Color, level: float) -> void:
	col().set_led(slot, on, color, level)
	col().save()
	hub().room.apply_leds(col())
	os.refresh()


func pick_slot(id: String) -> void:
	slot = id
	if moving != "":
		if col().move(moving, "cabinet", id):
			os.notify("%s moved to %s" % [col().label(col().model(moving)), id], false)
			moving = ""
			hub().refresh_world()
		else:
			os.notify("That compartment is occupied", false)
	os.refresh()


func _cabinet(body: VBoxContainer) -> void:
	if moving != "":
		OsUi.label(body, "Click an empty compartment for %s." % col().label(col().model(moving)), "Accent")
	var row := OsUi.hbox(body, 14)
	var g := OsUi.grid(row, 3, 6)
	var w := clampf((os.size.x - 90.0) * 0.6 / 3.0 - 8.0, 130.0, 220.0)
	for i in 18:
		var id := Collection.slot_id(i)
		var there := col().in_slot(id)
		var l := col().led(id)
		var b := Button.new()
		b.name = "Slot_" + id
		b.focus_mode = Control.FOCUS_NONE
		b.theme_type_variation = "Card"
		b.custom_minimum_size = Vector2(w, 74)
		if not there.is_empty():
			var t := OsUi.picture(b, Thumbs.model(hub(), there), Vector2.ZERO, false)
			t.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
			t.offset_left = 26
		var tag := OsUi.label(b, id, "Accent" if id == slot else "Muted")
		tag.position = Vector2(8, 4)
		var strip := ColorRect.new()
		strip.color = Color(String(l["color"])) if bool(l["on"]) else OsUi.SURFACE_3
		strip.position = Vector2(8, 4)
		strip.size = Vector2(w - 16, 3)
		strip.position.y = 68
		strip.mouse_filter = Control.MOUSE_FILTER_IGNORE
		b.add_child(strip)
		b.pressed.connect(pick_slot.bind(id))
		g.add_child(b)
	var side := OsUi.card(row, OsUi.SURFACE, 12)
	var there := col().in_slot(slot)
	OsUi.label(side, "Compartment " + slot, "Heading")
	OsUi.label(side, col().label(there) if not there.is_empty() else "Empty", "Muted")
	var a := OsUi.flow(side, 4)
	if not there.is_empty():
		OsUi.button(a, "Move", func():
			moving = there["uid"]
			os.refresh())
		OsUi.button(a, "Inspect", func():
			picked = there["uid"]
			os.refresh())
	OsUi.button(a, "Go to cabinet", func(): hub().go("cabinet", slot))
	var l := col().led(slot)
	var color := Color(String(l["color"]))
	var level := float(l["level"])
	var on := bool(l["on"])
	OsUi.label(side, "LED strip", "Muted")
	OsUi.button(side, "Light on" if on else "Light off", func(): _set_led(not on, color, level), "Primary" if on else "")
	var sw := OsUi.flow(side, 4)
	for p in StationCabinet.LED_PRESETS:
		var b := Button.new()
		b.focus_mode = Control.FOCUS_NONE
		b.custom_minimum_size = Vector2(28, 24)
		b.tooltip_text = p[0]
		var on_color := color.is_equal_approx(Color(String(p[1])))
		for st in ["normal", "hover", "pressed"]:
			b.add_theme_stylebox_override(st, OsUi.sb(Color(String(p[1])), 6, 2, OsUi.TEXT if on_color else OsUi.LINE, 2 if on_color else 1))
		b.pressed.connect(func(): _set_led(true, Color(String(p[1])), level))
		sw.add_child(b)
	OsUi.label(side, "Brightness", "Muted")
	var s := HSlider.new()
	s.min_value = 0.1
	s.max_value = 1.0
	s.step = 0.05
	s.value = level
	s.focus_mode = Control.FOCUS_NONE
	s.drag_ended.connect(func(_c): _set_led(true, color, s.value))
	side.add_child(s)
