class_name HobbyOs
extends Control
## The desktop on the studio computer: wallpaper, status bar, dock, application window and notifications. Laid out for
## the ultrawide screen (about 2.5 : 1).

## id -> [name, subtitle, icon, tile colour]
const APPS := {
	"market": ["KitMarket", "Model kits", "box", Color("#467aa8")],
	"supply": ["HobbySupply", "Tools & paints", "brush", Color("#568a78")],
	"modelgram": ["Modelgram", "Social network", "camera", Color("#8b5fbf")],
	"collection": ["MyCollection", "Your models", "grid", Color("#aa8c46")],
	"commissions": ["CommissionDesk", "Customer orders", "briefcase", Color("#5968b0")],
	"settings": ["Settings", "Preferences", "gear", Color("#6b7280")],
}

var pc: StationComputer
var current := ""                # "" is the desktop
var apps := {}
var _status: HBoxContainer
var _dock: VBoxContainer
var _body: VBoxContainer
var _overlay: Control            # notification panel
var _toast: PanelContainer
var _toast_left := 0.0
var _clock: Label


func setup(station: StationComputer) -> void:
	pc = station
	theme = OsUi.theme()
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_STOP
	apps = {"market": AppMarket.new(), "supply": AppSupply.new(), "modelgram": AppModelgram.new(), "collection": AppCollection.new(),
		"commissions": AppCommissions.new(), "settings": AppSettings.new()}
	for id in apps:
		(apps[id] as OsApp).os = self
	var wall := Control.new()
	wall.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	wall.mouse_filter = Control.MOUSE_FILTER_IGNORE
	wall.draw.connect(_wallpaper.bind(wall))
	wall.resized.connect(wall.queue_redraw)
	add_child(wall)
	var col_ := VBoxContainer.new()
	col_.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	col_.add_theme_constant_override("separation", 0)
	add_child(col_)
	var bar := PanelContainer.new()
	bar.add_theme_stylebox_override("panel", OsUi.sb(Color("#0b111b"), 0, 10))
	col_.add_child(bar)
	_status = OsUi.hbox(bar, 10)
	_status.custom_minimum_size.y = 26
	var row := HBoxContainer.new()
	row.size_flags_vertical = Control.SIZE_EXPAND_FILL
	row.add_theme_constant_override("separation", 0)
	col_.add_child(row)
	var dock := PanelContainer.new()
	dock.add_theme_stylebox_override("panel", OsUi.sb(Color(0.04, 0.07, 0.11, 0.85), 0, 7))
	row.add_child(dock)
	_dock = OsUi.vbox(dock, 2)
	_dock.alignment = BoxContainer.ALIGNMENT_CENTER
	var pad := MarginContainer.new()
	pad.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	for side in ["left", "right", "top", "bottom"]:
		pad.add_theme_constant_override("margin_" + side, 10)
	row.add_child(pad)
	_body = VBoxContainer.new()
	_body.add_theme_constant_override("separation", 8)
	pad.add_child(_body)
	_overlay = Control.new()
	_overlay.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_overlay.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_overlay)
	refresh()


func _wallpaper(w: Control) -> void:
	var s := w.size
	w.draw_polygon(PackedVector2Array([Vector2.ZERO, Vector2(s.x, 0), s, Vector2(0, s.y)]),
		PackedColorArray([Color("#101a2b"), Color("#17263d"), Color("#0c131f"), Color("#0a1019")]))
	# a quiet engineering drawing: rings and runner lines
	var c := Vector2(s.x * 0.80, s.y * 0.55)
	for i in 4:
		w.draw_arc(c, s.y * (0.18 + i * 0.13), 0, TAU, 96, Color(OsUi.ACCENT, 0.07), 1.5, true)
	for i in 7:
		var y := s.y * (0.2 + i * 0.1)
		w.draw_line(Vector2(s.x * 0.55, y), Vector2(s.x * 0.66 + i * 9, y), Color(OsUi.ACCENT, 0.09), 1.0)


func clock_text() -> String:
	var m := int(pc.hub.col.clock) + 9 * 60
	return "Day %d  %02d:%02d" % [1 + m / 1440, (m / 60) % 24, m % 60]


## "3 h ago" from a game-minute stamp.
func ago(stamp: float) -> String:
	var m := maxi(int(pc.hub.col.clock - stamp), 0)
	if m < 1:
		return "just now"
	if m < 60:
		return "%d min ago" % m
	return "%d h ago" % (m / 60) if m < 1440 else "%d d ago" % (m / 1440)


func open(id: String) -> void:
	current = id if APPS.has(id) else ""
	_close_popups()
	refresh()


## Something happened while the player was reading: redraw, but never under their typing.
func refresh_for_news() -> void:
	var focus := get_viewport().gui_get_focus_owner()
	if focus is LineEdit and is_ancestor_of(focus):
		_fill_status()
		_fill_dock()
	else:
		refresh()


func refresh() -> void:
	var at := 0
	var old := _find_scroll(_body)
	if old != null:
		at = old.scroll_vertical
	_fill_status()
	_fill_dock()
	OsUi.clear(_body)
	if current == "":
		_desktop()
	else:
		(apps[current] as OsApp).build(_body)
	var now := _find_scroll(_body)
	if now != null and at > 0:
		now.set_deferred("scroll_vertical", at)


func _find_scroll(n: Node) -> ScrollContainer:
	for c in n.get_children():
		if c is ScrollContainer:
			return c
		var deeper := _find_scroll(c)
		if deeper != null:
			return deeper
	return null


func _fill_status() -> void:
	OsUi.clear(_status)
	_status.add_child(OsIcon.make("monitor", 18))
	var name := OsUi.label(_status, "HobbyOS")
	name.add_theme_font_override("font", OsUi.bold())
	var narrow := size.x < 940.0
	if current != "" and not narrow:
		OsUi.label(_status, "/  " + APPS[current][0], "Muted")
	OsUi.space(_status)
	_clock = OsUi.label(_status, clock_text(), "Muted")
	OsUi.label(_status, "$%d" % pc.hub.eco.money, "Money")
	OsUi.label(_status, "%d %s" % [pc.hub.eco.followers, "fans" if narrow else "followers"], "Muted")
	var unread := pc.hub.col.unread()
	OsUi.button(_status, str(unread) if unread > 0 else "", _toggle_notes, "Ghost", true, "bell").name = "Notes"
	OsUi.button(_status, pc.hub.col.social["name"], func():
		(apps["modelgram"] as AppModelgram).page = "profile"
		open("modelgram"), "Ghost", true, "user")
	OsUi.button(_status, "Exit", pc.leave, "Ghost", true, "power").name = "Exit"


func _fill_dock() -> void:
	OsUi.clear(_dock)
	var ids := [""]
	ids.append_array(APPS.keys())
	for id in ids:
		var spec: Array = ["Desktop", "", "home", Color("#26344c")] if id == "" else APPS[id]
		var b := Button.new()
		b.name = "Dock_" + (id if id != "" else "home")
		b.focus_mode = Control.FOCUS_NONE
		b.tooltip_text = spec[0]
		var d := 30.0 if size.y < 380.0 else 38.0
		b.custom_minimum_size = Vector2(d, d)
		b.theme_type_variation = "Ghost"
		var icon := OsIcon.make(spec[2], d - 6.0, spec[3])
		icon.position = Vector2(3, 3)
		icon.size = Vector2(d - 6.0, d - 6.0)
		b.add_child(icon)
		if id == current:
			var mark := ColorRect.new()
			mark.color = OsUi.ACCENT
			mark.position = Vector2(-5, d / 2.0 - 8.0)
			mark.size = Vector2(3, 16)
			b.add_child(mark)
		b.pressed.connect(open.bind(id))
		_dock.add_child(b)


func _desktop() -> void:
	var goal := OsUi.label(_body, "Next: " + Progress.goal(pc.hub.col, pc.hub.eco), "Accent")
	goal.name = "Goal"
	goal.clip_text = true
	goal.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	var center := CenterContainer.new()
	center.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_body.add_child(center)
	var g := OsUi.grid(center, 3, 14)
	g.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	var short := size.y < 340.0
	for id in APPS:
		var spec: Array = APPS[id]
		var b := Button.new()
		b.name = "App_" + id
		b.focus_mode = Control.FOCUS_NONE
		b.theme_type_variation = "Ghost"
		b.custom_minimum_size = Vector2(190, 84 if short else 118)
		var v := VBoxContainer.new()
		v.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		v.alignment = BoxContainer.ALIGNMENT_CENTER
		v.mouse_filter = Control.MOUSE_FILTER_IGNORE
		b.add_child(v)
		v.add_child(OsIcon.make(spec[2], 40 if short else 56, spec[3]))
		var n := OsUi.label(v, spec[0])
		n.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		n.add_theme_font_override("font", OsUi.bold())
		if not short:
			OsUi.label(v, spec[1], "Muted").horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		b.pressed.connect(open.bind(id))
		g.add_child(b)


## A short message in the corner, also kept under the bell.
func notify(text: String, keep := true) -> void:
	if keep:
		pc.hub.col.note(text)
	if is_instance_valid(_toast):
		_toast.free()
	_toast = PanelContainer.new()
	_toast.add_theme_stylebox_override("panel", OsUi.sb(OsUi.SURFACE_3, 10, 14, OsUi.ACCENT, 1, 10))
	_toast.anchor_left = 1.0
	_toast.anchor_right = 1.0
	_toast.anchor_top = 1.0
	_toast.anchor_bottom = 1.0
	_toast.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	_toast.grow_vertical = Control.GROW_DIRECTION_BEGIN
	_toast.offset_right = -14
	_toast.offset_bottom = -14
	_toast.mouse_filter = Control.MOUSE_FILTER_IGNORE
	OsUi.label(_toast, text)
	add_child(_toast)
	_toast_left = 3.0
	_fill_status()


func _toggle_notes() -> void:
	if _overlay.get_child_count() > 0:
		_close_popups()
		return
	var p := PanelContainer.new()
	p.anchor_left = 1.0
	p.anchor_right = 1.0
	p.anchor_bottom = 1.0
	p.offset_left = -320
	p.offset_top = 34
	p.offset_right = -6
	p.offset_bottom = -6
	_overlay.add_child(p)
	var v := OsUi.vbox(p)
	OsUi.label(v, "Notifications", "Heading")
	var list := OsUi.scroll(v, 6)
	var notes: Array = pc.hub.col.social["notes"]
	if notes.is_empty():
		OsUi.label(list, "Nothing new yet.", "Muted")
	for n in notes:
		var c := OsUi.card(list, OsUi.SURFACE_2, 8)
		OsUi.label(c, n["text"], "", true)
		OsUi.label(c, ago(n["t"]), "Muted")
	pc.hub.col.social["seen"] = pc.hub.col.social["total"]
	pc.hub.col.save()
	_fill_status()


func _close_popups() -> void:
	if _overlay != null:
		OsUi.clear(_overlay)


## Escape: close what is on top. False when already on the bare desktop.
func escape() -> bool:
	if _overlay.get_child_count() > 0:
		_close_popups()
		return true
	if current == "":
		return false
	if (apps[current] as OsApp).back():
		refresh()
	else:
		open("")
	return true


func _process(dt: float) -> void:
	if not pc.is_open:
		return
	if is_instance_valid(_clock):
		_clock.text = clock_text()
	if _toast_left > 0.0:
		_toast_left -= dt
		if _toast_left <= 0.0 and is_instance_valid(_toast):
			_toast.queue_free()
