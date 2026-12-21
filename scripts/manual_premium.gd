class_name ManualPremium
extends VBoxContainer
## Page viewer of the illustrated assembly manual (generated offline by tools/manuals, one WebP per page in
## assets/manuals/<kit>/, loaded one page at a time). Shows the page, clickable runner inventory and step chips, zoom and pan,
## the live state of the page's parts, and the "step complete" stamp. It changes nothing in the build: browsing is free.

signal page_requested(page_index: int)
signal view_changed

const PAGE := Vector2(1000, 640)
const ZOOM_MAX := 4.0
const GREEN := Color(0.55, 0.85, 0.55)
const AMBER := Color(1.0, 0.72, 0.35)

var manual: Manual
var _dir := ""
var _chips: HFlowContainer
var _stage: Control
var _canvas: Control
var _tex: TextureRect
var _hl: Control
var _state: HFlowContainer
var _stamp: Label
var _page: Dictionary = {}
var _file := ""
var _zoom := 1.0
var _pan := Vector2.ZERO            # canvas offset from the stage's top-left when zoomed in
var _cache: Dictionary = {}         # file -> Texture2D (current page and neighbours only)
var _hover := -1
var _press := Vector2.ZERO
var _dragging := false
var _pressed := false


func setup(m: Manual, kit_id: String) -> void:
	manual = m
	_dir = "res://assets/manuals/%s/" % kit_id
	add_theme_constant_override("separation", 4)
	size_flags_vertical = Control.SIZE_EXPAND_FILL
	size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_chips = HFlowContainer.new()
	_chips.add_theme_constant_override("h_separation", 3)
	_chips.add_theme_constant_override("v_separation", 2)
	add_child(_chips)
	_stage = Control.new()
	_stage.clip_contents = true
	_stage.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_stage.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_stage.custom_minimum_size = Vector2(300, 160)
	_stage.mouse_filter = Control.MOUSE_FILTER_STOP
	_stage.gui_input.connect(_stage_input)
	_stage.resized.connect(_apply_view)
	add_child(_stage)
	_canvas = Control.new()
	_canvas.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_stage.add_child(_canvas)
	_tex = TextureRect.new()
	_tex.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_tex.stretch_mode = TextureRect.STRETCH_SCALE
	_tex.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
	_tex.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_canvas.add_child(_tex)
	_hl = Control.new()
	_hl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_hl.draw.connect(_draw_hover)
	_canvas.add_child(_hl)
	var low := HBoxContainer.new()
	add_child(low)
	_state = HFlowContainer.new()
	_state.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_state.add_theme_constant_override("h_separation", 4)
	low.add_child(_state)
	_stamp = Label.new()
	_stamp.add_theme_color_override("font_color", Color(0.45, 1.0, 0.55))
	_stamp.add_theme_font_size_override("font_size", 15)
	low.add_child(_stamp)


# ---------------------------------------------------------------- page

func show_page(pg: Dictionary) -> void:
	var same := String(pg["file"]) == _file
	_page = pg
	if not same:
		_file = String(pg["file"])
		_hover = -1
		_tex.texture = _texture(_file)
		_zoom = 1.0
		_pan = Vector2.ZERO
		_apply_view()
		_prefetch.call_deferred()
	refresh_state()


func _prefetch() -> void:
	var idx := manual.index
	var keep := {_file: true}
	for d in [-1, 1]:
		var n: int = idx + d
		if n >= 0 and n < manual.pages.size() and manual.pages[n].has("file"):
			var f := String(manual.pages[n]["file"])
			keep[f] = true
			_texture(f)
	for f in _cache.keys():
		if not keep.has(f):
			_cache.erase(f)


func _texture(file: String) -> Texture2D:
	if _cache.has(file):
		return _cache[file]
	var bytes := FileAccess.get_file_as_bytes(_dir + file)
	var img := Image.new()
	if bytes.is_empty() or img.load_webp_from_buffer(bytes) != OK:
		push_warning("manual page missing or unreadable: " + _dir + file)
		return null
	img.generate_mipmaps()
	var t := ImageTexture.create_from_image(img)
	_cache[file] = t
	return t


## chips of the steps (done / current / viewing) and the live state of this page's parts
func refresh_state() -> void:
	for c in _chips.get_children():
		c.queue_free()
	for c in _state.get_children():
		c.queue_free()
	_stamp.text = ""
	var kit := manual.kit
	var cur := manual.current_step()
	var viewing := int(_page.get("step", -1))
	_chip("Index", func(): manual.goto_kind("inventory"), Color(0.82, 0.86, 0.92), "Part index")
	for i in kit.steps().size():
		var st: Dictionary = manual.wf.step_state(i)
		var col := Color(0.88, 0.9, 0.94)
		if bool(st.get("done", false)):
			col = GREEN
		elif i == cur:
			col = AMBER
		var m: Kit.Mod = kit.steps()[i]
		_chip(str(i + 1), func(): manual.goto_step(i), col, "Step %d: %s%s" % [i + 1, m.name, "  (done)" if bool(st.get("done", false)) else ("  (now)" if i == cur else "")], i == viewing)
	for kind in [["station", "Paint"], ["paint", "Paint"], ["final", "Final"], ["inspect", "Check"]]:
		if manual.has_kind(kind[0]):
			_chip(kind[1], func(): manual.goto_kind(kind[0]), Color(0.82, 0.86, 0.92), kind[1], String(_page.get("kind", "")) == kind[0])
	if _page.get("kind", "") == "step":
		for k in _page.get("parts", []):
			if not kit.parts.has(k):
				continue
			var id: String = kit.def["numbers"].get(k, k)
			var s := "ok" if kit.placed[k] else ("clipped" if kit.cut[k] else "on runner")
			var chip := PanelContainer.new()
			var csb := StyleBoxFlat.new()
			csb.bg_color = Color(0.82, 0.93, 0.82) if kit.placed[k] else (Color(1.0, 0.9, 0.7) if kit.cut[k] else Color(0.9, 0.9, 0.92))
			csb.set_content_margin_all(3)
			csb.set_corner_radius_all(4)
			chip.add_theme_stylebox_override("panel", csb)
			var l := Label.new()
			l.text = "%s  %s" % [id, s]
			l.add_theme_font_size_override("font_size", 12)
			l.add_theme_color_override("font_color", Manual.INK)
			chip.add_child(l)
			_state.add_child(chip)
		var last: bool = int(_page.get("sub", 0)) == int(_page.get("subs", 1)) - 1
		if last and viewing >= 0 and bool(manual.wf.step_state(viewing).get("done", false)):
			_stamp.text = "STEP COMPLETE  -  turn the page"


func _chip(text: String, cb: Callable, col: Color, tip: String, viewing := false) -> void:
	var b := Button.new()
	b.text = text
	b.tooltip_text = tip
	b.focus_mode = Control.FOCUS_NONE
	b.custom_minimum_size = Vector2(26, 22)
	b.add_theme_font_size_override("font_size", 12)
	b.add_theme_color_override("font_color", Manual.INK)
	b.add_theme_color_override("font_hover_color", Manual.INK)
	b.add_theme_color_override("font_pressed_color", Manual.INK)
	for st in ["normal", "hover", "pressed"]:
		var sb := StyleBoxFlat.new()
		sb.bg_color = col.lightened(0.15) if st == "hover" else col
		sb.set_corner_radius_all(3)
		sb.set_content_margin_all(2)
		sb.content_margin_left = 6
		sb.content_margin_right = 6
		if viewing:
			sb.border_color = Color(0.98, 0.42, 0.13)
			sb.set_border_width_all(3)
		b.add_theme_stylebox_override(st, sb)
	b.pressed.connect(cb)
	_chips.add_child(b)


# ---------------------------------------------------------------- zoom and pan

func _fit_scale() -> float:
	return minf(_stage.size.x / PAGE.x, _stage.size.y / PAGE.y)


func _apply_view() -> void:
	if _stage == null or _stage.size.x < 8.0:
		return
	var sz := PAGE * _fit_scale() * _zoom
	_canvas.size = sz
	_tex.size = sz
	_hl.size = sz
	var room := _stage.size - sz
	var p := _pan
	p.x = room.x * 0.5 if room.x >= 0.0 else clampf(p.x, room.x, 0.0)
	p.y = room.y * 0.5 if room.y >= 0.0 else clampf(p.y, room.y, 0.0)
	_pan = p
	_canvas.position = p
	_hl.queue_redraw()
	view_changed.emit()


func zoom() -> float:
	return _zoom


func zoom_to(z: float, at := Vector2(-1, -1)) -> void:
	z = clampf(z, 1.0, ZOOM_MAX)
	if at.x < 0.0:
		at = _stage.size * 0.5
	var old := Vector2(maxf(_canvas.size.x, 1.0), maxf(_canvas.size.y, 1.0))
	var frac := (at - _canvas.position) / old            # which point of the page stays under `at`
	_zoom = z
	_pan = at - frac * (PAGE * _fit_scale() * _zoom)
	_apply_view()


func zoom_by(f: float, at := Vector2(-1, -1)) -> void:
	zoom_to(_zoom * f, at)


func fit() -> void:
	_zoom = 1.0
	_pan = Vector2.ZERO
	_apply_view()


## move the view by a share of the visible area (the arrow buttons)
func pan_by(share: Vector2) -> void:
	_pan -= share * _stage.size
	_apply_view()


# ---------------------------------------------------------------- mouse

func _page_point(stage_pos: Vector2) -> Vector2:
	return (stage_pos - _canvas.position) / maxf(_canvas.size.x, 1.0) * PAGE.x


func _link_at(stage_pos: Vector2) -> int:
	var p := _page_point(stage_pos)
	var links: Array = _page.get("links", [])
	for i in links.size():
		var r: Array = links[i]["rect"]
		if Rect2(r[0], r[1], r[2], r[3]).has_point(p):
			return i
	return -1


func _stage_input(event: InputEvent) -> void:
	if event is InputEventMouseMotion:
		var h := _link_at(event.position)
		if h != _hover:
			_hover = h
			_stage.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND if h >= 0 else Control.CURSOR_ARROW
			_hl.queue_redraw()
		if _pressed and _zoom > 1.001:
			if (event.position - _press).length() > 5.0:
				_dragging = true
			if _dragging:
				_pan += event.relative
				_apply_view()
	elif event is InputEventMouseButton:
		var e := event as InputEventMouseButton
		if e.button_index == MOUSE_BUTTON_WHEEL_UP and e.pressed:
			zoom_by(1.2, e.position)
			_stage.accept_event()
		elif e.button_index == MOUSE_BUTTON_WHEEL_DOWN and e.pressed:
			zoom_by(1.0 / 1.2, e.position)
			_stage.accept_event()
		elif e.button_index == MOUSE_BUTTON_LEFT:
			if e.pressed:
				_pressed = true
				_dragging = false
				_press = e.position
			else:
				_pressed = false
				if not _dragging:
					_click(e.position)
				_dragging = false


func _click(pos: Vector2) -> void:
	var li := _link_at(pos)
	if li >= 0:
		var target := String(_page["links"][li]["page"])
		for i in manual.pages.size():
			if String(manual.pages[i].get("id", "")) == target:
				page_requested.emit(i)
				return
		return
	if _zoom < 1.5:
		zoom_to(2.2, pos)       # click the page to look closer, click again to see the whole page
	else:
		fit()


func _draw_hover() -> void:
	if _hover < 0:
		return
	var links: Array = _page.get("links", [])
	if _hover >= links.size():
		return
	var r: Array = links[_hover]["rect"]
	var k := _canvas.size.x / PAGE.x
	var rect := Rect2(r[0] * k, r[1] * k, r[2] * k, r[3] * k)
	_hl.draw_rect(rect, Color(0.98, 0.42, 0.13, 0.16), true)
	_hl.draw_rect(rect, Color(0.98, 0.42, 0.13, 0.95), false, 3.0)
