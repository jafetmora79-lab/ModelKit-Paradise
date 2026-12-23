class_name HobbyOs
extends Control
## The desktop on the studio computer: wallpaper, status bar, dock, application window and notifications. Laid out for
## the ultrawide screen (about 2.5 : 1).

## app id -> icon cut from the HUD sheet (assets/ui/icons); apps without one keep the drawn OsIcon
const GLYPH := {"": "home", "market": "market", "supply": "supply", "live": "live", "collection": "collection", "commissions": "commissions"}
const TILES := {"market": "kitmarket", "supply": "tools", "modelgram": "photo", "live": "photo", "collection": "collection", "commissions": "commissions", "settings": "settings", "": "home"}

## id -> [name, subtitle, icon, tile colour]
const APPS := {
	"market": ["KitMarket", "Model kits", "box", Color("58e4d4")],
	"supply": ["HobbySupply", "Tools & supplies", "brush", Color("e5abfa")],
	"live": ["HobbyLive", "Livestreaming", "camera", Color("ff8081")],
	"modelgram": ["Modelgram", "Legacy feed", "camera", Color("#8b5fbf")],
	"collection": ["MyCollection", "Your models", "grid", Color("7bbfff")],
	"commissions": ["CommissionDesk", "Customer orders", "briefcase", Color("ffc46d")],
	"awards": ["Awards", "Rank and achievements", "grid", Color("ffd978")],
	"settings": ["Settings", "Preferences", "gear", Color("b4bed1")],
}

## Kept internally until HobbyLive is approved; not shown on the desktop or dock.
const HIDDEN := ["modelgram"]

var pc: StationComputer
var current := ""                # "" is the desktop
var apps := {}
const StudioHome := preload("res://scripts/os/studio_home.gd")
var _home: StudioHome
var _shell: VBoxContainer
var _status: HBoxContainer
var _dock: VBoxContainer
var _body: VBoxContainer
var _overlay: Control            # notification panel
var _toast: PanelContainer
var _toast_left := 0.0
var _clock: Label
var _wall: Control
var _pad: MarginContainer
var _wall_tex: Texture2D
const WALL_PATH := "user://wallpaper.png"


func setup(station: StationComputer) -> void:
	pc = station
	theme = OsUi.theme().duplicate() as Theme
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_STOP
	apps = {"market": AppMarket.new(), "supply": AppSupply.new(), "live": AppLive.new(), "modelgram": AppModelgram.new(), "collection": AppCollection.new(),
		"commissions": AppCommissions.new(), "awards": AppAwards.new(), "settings": AppSettings.new()}
	for id in apps:
		(apps[id] as OsApp).os = self
	var wall := Control.new()
	wall.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	wall.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_wall = wall
	if FileAccess.file_exists(Profile.path("wallpaper.png")):
		var img := Image.load_from_file(Profile.path("wallpaper.png"))
		if img != null and not img.is_empty():
			_wall_tex = ImageTexture.create_from_image(img)
	wall.draw.connect(_wallpaper.bind(wall))
	wall.resized.connect(wall.queue_redraw)
	add_child(wall)
	var col_ := VBoxContainer.new()
	_shell = col_
	col_.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	col_.add_theme_constant_override("separation", 0)
	add_child(col_)
	var bar := PanelContainer.new()
	bar.add_theme_stylebox_override("panel", OsUi.sb(Color("101c2a"), 0, 11))
	col_.add_child(bar)
	_status = OsUi.hbox(bar, 10)
	_status.custom_minimum_size.y = 26
	var row := HBoxContainer.new()
	row.size_flags_vertical = Control.SIZE_EXPAND_FILL
	row.add_theme_constant_override("separation", 0)
	col_.add_child(row)
	var dock := PanelContainer.new()
	dock.add_theme_stylebox_override("panel", OsUi.sb(Color("101c2a"), 0, 8))
	row.add_child(dock)
	_dock = OsUi.vbox(dock, 5)
	_dock.alignment = BoxContainer.ALIGNMENT_CENTER
	var pad := MarginContainer.new()
	pad.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_pad = pad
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


## The player's own picture as the desktop background (kept at most 1920 wide, saved beside the game's other data).
func set_wallpaper(img: Image) -> void:
	if img == null or img.is_empty():
		notify("That picture could not be opened", false)
		return
	if img.get_width() > 1920:
		img.resize(1920, int(img.get_height() * 1920.0 / img.get_width()), Image.INTERPOLATE_LANCZOS)
	img.save_png(Profile.path("wallpaper.png"))
	_wall_tex = ImageTexture.create_from_image(img)
	_wall.queue_redraw()
	notify("Desktop picture changed", false)


func clear_wallpaper() -> void:
	if FileAccess.file_exists(Profile.path("wallpaper.png")):
		DirAccess.remove_absolute(ProjectSettings.globalize_path(Profile.path("wallpaper.png")))
	_wall_tex = null
	_wall.queue_redraw()


## Opens the system's own file picker (in the browser: the page's file chooser).
func choose_wallpaper() -> void:
	var filters := PackedStringArray(["*.png,*.jpg,*.jpeg,*.webp,*.bmp;Pictures"])
	if OS.has_feature("web"):
		JavaScriptBridge.eval("window.mkWall = ''; var i = document.createElement('input'); i.type = 'file'; i.accept = 'image/*'; i.onchange = function() { var f = i.files[0]; if (!f) return; var r = new FileReader(); r.onload = function() { window.mkWall = r.result; }; r.readAsDataURL(f); }; i.click();", true)
		for n in 120:
			await get_tree().create_timer(0.5).timeout
			var got := str(JavaScriptBridge.eval("window.mkWall || ''", true))
			if got != "":
				var comma := got.find(",")
				var bytes := Marshalls.base64_to_raw(got.substr(comma + 1))
				var img := Image.new()
				var head := got.substr(0, comma)
				var err := img.load_jpg_from_buffer(bytes) if "jpeg" in head or "jpg" in head else (img.load_webp_from_buffer(bytes) if "webp" in head else img.load_png_from_buffer(bytes))
				set_wallpaper(img if err == OK else null)
				return
	elif DisplayServer.has_feature(DisplayServer.FEATURE_NATIVE_DIALOG_FILE):
		DisplayServer.file_dialog_show("Choose a desktop picture", "", "", false, DisplayServer.FILE_DIALOG_MODE_OPEN_FILE, filters,
			func(ok: bool, paths: PackedStringArray, _f: int):
				if ok and not paths.is_empty():
					set_wallpaper.call_deferred(Image.load_from_file(paths[0])))
	else:
		notify("This computer cannot open a file picker", false)


func _wallpaper(w: Control) -> void:
	var s := w.size
	if _wall_tex != null:
		var ts := _wall_tex.get_size()
		var k := maxf(s.x / ts.x, s.y / ts.y)
		w.draw_texture_rect_region(_wall_tex, Rect2(Vector2.ZERO, s), Rect2((ts - s / k) * 0.5, s / k))
		w.draw_rect(Rect2(Vector2.ZERO, s), Color(0.03, 0.05, 0.09, 0.42))       # keeps the text readable over any picture
		return
	w.draw_rect(Rect2(Vector2.ZERO, s), Color("0a121e"))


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
	_shell.visible = current != ""
	if is_instance_valid(_home):
		remove_child(_home)
		_home.queue_free()
		_home = null
	if current == "":
		OsUi.clear(_body)
		_desktop()
		return
	_app_theme(APPS[current][3])
	var at := 0
	var old := _find_scroll(_body)
	if old != null:
		at = old.scroll_vertical
	var tight := 4 if size.y < 340.0 else 10          # small windows: less padding, so the body is never taller than the screen
	for side in ["top", "bottom"]:
		_pad.add_theme_constant_override("margin_" + side, tight)
	_body.add_theme_constant_override("separation", 4 if size.y < 340.0 else 8)
	_fill_status()
	_fill_dock()
	OsUi.clear(_body)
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
	if current == "":
		refresh()
		return
	OsUi.clear(_status)
	var narrow := size.x < 940.0
	var logo := OsUi.button(_status, "HobbyOS", open.bind(""), "Ghost", true, "home")
	logo.add_theme_color_override("font_color", StudioHome.AQUA)
	logo.add_theme_font_size_override("font_size", 20)
	if not narrow:
		OsUi.label(_status, "  /  ", "Muted")
		OsUi.label(_status, APPS[current][0], "Accent").add_theme_font_override("font", OsUi.bold())
	OsUi.space(_status)
	_clock = OsUi.label(_status, clock_text(), "Muted")
	if Profile.sandbox():
		OsUi.label(_status, "Sandbox", "Accent")
	else:
		OsUi.label(_status, "$%d" % pc.hub.eco.money, "Money")
		OsUi.label(_status, "%d %s" % [pc.hub.eco.followers, "fans" if narrow else "followers"], "Muted")
	var unread := pc.hub.col.unread()
	OsUi.button(_status, str(unread) if unread > 0 else "", _toggle_notes, "Ghost", true, "bell").name = "Notes"
	OsUi.button(_status, String(pc.hub.col.social["name"]).left(8 if narrow else 18), func():
		(apps["live"] as AppLive).tab = "Dashboard"
		open("live"), "Ghost", true, "user")
	OsUi.button(_status, "Exit", pc.leave, "Ghost", true, "power").name = "Exit"


func _app_theme(tint: Color) -> void:
	theme.set_color("font_color", "Accent", tint)
	theme.set_color("font_color", "Muted", Color("a9bbce"))
	theme.set_color("font_color", "Money", StudioHome.GOLD)
	for kind in ["Primary", "Chip", "Button"]:
		for state in ["normal","hover","pressed","hover_pressed"]:
			var selected: bool = state.contains("pressed")
			var hot: bool = state.contains("hover")
			var bg := Color("233449")
			var fg := Color("eaf1fc")
			var line := Color("35465b")
			if kind == "Primary":
				bg = tint.lightened(0.15) if hot else tint
				line = bg
				fg = Color("0b1825")
			elif kind == "Chip":
				bg = Color(tint, 0.15) if selected else Color("152335")
				fg = tint if selected or hot else Color("b8cadc")
				line = Color(tint, 0.75 if selected else 0.1)
			if hot:
				line = tint
				bg = bg.lightened(0.06)
			var pad := 8 if kind == "Chip" else 10
			theme.set_stylebox(state, kind, OsUi.sb(bg, 8, pad, line, 1))
			theme.set_color("font_color" if state == "normal" else "font_" + state + "_color", kind, fg)
		theme.set_font_size("font_size", kind, 15 if kind == "Chip" else 16)


func _fill_dock() -> void:
	OsUi.clear(_dock)
	var wide := size.x >= 1100.0
	for id in ["","market","supply","collection","commissions","live","awards","settings"]:
		if Profile.sandbox() and id == "commissions":
			continue
		var spec: Array = ["Desktop","","home",StudioHome.AQUA] if id == "" else APPS[id]
		var tint: Color = spec[3]
		var b := OsUi.button(_dock, spec[0] if wide else "", open.bind(id), "Ghost")
		b.name = "Dock_" + (id if id != "" else "home")
		b.tooltip_text = spec[0]
		b.alignment = HORIZONTAL_ALIGNMENT_LEFT if wide else HORIZONTAL_ALIGNMENT_CENTER
		b.add_theme_constant_override("h_separation", 10)
		b.custom_minimum_size = Vector2(182 if wide else 40, clampf((size.y-105)/8.0, 24, 50))
		b.icon = OsIcon.texture(spec[2], tint, 21 if size.y >= 340 else 17)
		b.add_theme_font_size_override("font_size", 16)
		b.add_theme_stylebox_override("normal", OsUi.sb(Color(tint, 0.13 if id == current else 0.0), 9, 5))
		b.add_theme_stylebox_override("hover", OsUi.sb(Color(tint, 0.22), 9, 5))
		b.add_theme_color_override("font_color", tint if id == current else Color("b8c8d9"))


## The kit on the big card of the desktop.
static var FEATURE := "eclipse" if KitDefs.Demo.on() else "lion"


func _desktop() -> void:
	_home = StudioHome.new()
	add_child(_home)
	move_child(_home, _overlay.get_index())
	_home.populate({
		"time": clock_text(), "money": pc.hub.eco.money, "fans": pc.hub.eco.followers,
		"unread": pc.hub.col.unread(), "player": pc.hub.col.social["name"],
		"goal": Progress.goal(pc.hub.col, pc.hub.eco), "apps": APPS,
		"parts": StationComputer.pieces(FEATURE), "feature": FEATURE
	}, _launch)
	_clock = _home.clock


func _launch(id: String) -> void:
	match id:
		"Feature":
			(apps["market"] as AppMarket).detail = FEATURE
			open("market")
		"Notes":
			_toggle_notes()
		"Profile":
			(apps["live"] as AppLive).tab = "Dashboard"
			open("live")
		"Exit":
			pc.leave()
		_:
			open(id.trim_prefix("App_"))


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
