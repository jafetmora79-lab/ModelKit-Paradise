class_name OsUi
extends RefCounted
## HobbyOS design system: graphite and navy surfaces, satin white text, a restrained cyan accent. Shared by the computer
## and the station panels so the whole studio speaks one language.

const BG := Color("#0f1622")
const SURFACE := Color("#172131")
const SURFACE_2 := Color("#1f2b3f")
const SURFACE_3 := Color("#29374f")
const LINE := Color("#2f3f59")
const TEXT := Color("#eef1f4")
const MUTED := Color("#93a1b5")
const ACCENT := Color("#38c6d9")
const ACCENT_DIM := Color("#1d6b78")
const OK := Color("#57c08a")
const WARN := Color("#e0b25a")
const BAD := Color("#e0705f")

static var _theme: Theme
static var _bold: FontVariation


static func sb(bg: Color, radius := 10, pad := 10, border := Color(0, 0, 0, 0), bw := 0, shadow := 0) -> StyleBoxFlat:
	var s := StyleBoxFlat.new()
	s.bg_color = bg
	s.set_corner_radius_all(radius)
	s.content_margin_left = pad
	s.content_margin_right = pad
	s.content_margin_top = pad * 0.6
	s.content_margin_bottom = pad * 0.6
	if bw > 0:
		s.border_color = border
		s.set_border_width_all(bw)
	if shadow > 0:
		s.shadow_color = Color(0, 0, 0, 0.35)
		s.shadow_size = shadow
		s.shadow_offset = Vector2(0, shadow * 0.4)
	return s


static func bold() -> Font:
	return UiStyle.F_HEAD


static func _button(t: Theme, type: String, bg: Color, hover: Color, press: Color, text: Color, border := Color(0, 0, 0, 0)) -> void:
	if type != "Button":
		t.set_type_variation(type, "Button")
	var bw := 1 if border.a > 0.0 else 0
	t.set_stylebox("normal", type, sb(bg, 8, 11, border, bw))
	t.set_stylebox("hover", type, sb(hover, 8, 11, ACCENT, 1))
	t.set_stylebox("pressed", type, sb(press, 8, 11, ACCENT, 1))
	t.set_stylebox("hover_pressed", type, sb(press, 8, 11, ACCENT, 1))
	t.set_stylebox("disabled", type, sb(Color(SURFACE, 0.7), 8, 11, Color(LINE, 0.6), 1))
	t.set_stylebox("focus", type, StyleBoxEmpty.new())
	for c in ["font_color", "font_hover_color", "font_pressed_color", "font_hover_pressed_color"]:
		t.set_color(c, type, text)
	t.set_color("font_disabled_color", type, Color(MUTED, 0.6))


## Sprite button (supplied UI sheets, nine-patch). Compact content margins: the desktop is dense.
static func _sprite_button(t: Theme, type: String, n: String, h: String, pr: String, text: Color, press_text: Color, cm := [12, 5, 12, 5]) -> void:
	if type != "Button":
		t.set_type_variation(type, "Button")
	var m := [13, 10, 13, 10]
	t.set_stylebox("normal", type, UiStyle.tex_box(n + "_s", m, cm))
	t.set_stylebox("hover", type, UiStyle.tex_box(h + "_s", m, cm, Color(1.1, 1.1, 1.1)))
	t.set_stylebox("pressed", type, UiStyle.tex_box(pr + "_s", m, cm, Color(0.9, 0.9, 0.9)))
	t.set_stylebox("hover_pressed", type, UiStyle.tex_box(pr + "_s", m, cm, Color(1.1, 1.1, 1.1)))
	t.set_stylebox("disabled", type, UiStyle.tex_box("btn_disabled_s", m, cm))
	var ring := sb(Color(0, 0, 0, 0), 4, 6, Color(0.9, 0.98, 1.0), 2)
	ring.draw_center = false
	t.set_stylebox("focus", type, ring)
	t.set_color("font_color", type, text)
	t.set_color("font_hover_color", type, text if text.get_luminance() < 0.3 else Color.WHITE)
	t.set_color("font_pressed_color", type, press_text)
	t.set_color("font_hover_pressed_color", type, press_text)
	t.set_color("font_disabled_color", type, Color(0.72, 0.76, 0.82))
	t.set_font("font", type, UiStyle.F_HEAD)
	t.set_font_size("font_size", type, 16)


static func theme() -> Theme:
	if _theme != null:
		return _theme
	var t := Theme.new()
	t.default_font_size = 14
	_button(t, "Button", SURFACE_2, SURFACE_3, SURFACE_3, TEXT, LINE)
	_button(t, "Primary", ACCENT, ACCENT.lightened(0.15), ACCENT_DIM, Color("#06222a"))
	_button(t, "Ghost", Color(0, 0, 0, 0), SURFACE_2, SURFACE_3, TEXT)
	_button(t, "Chip", Color(0, 0, 0, 0), SURFACE_2, ACCENT_DIM, TEXT, LINE)
	_button(t, "Card", SURFACE, SURFACE_2, SURFACE_2, TEXT, LINE)
	t.default_font = UiStyle.F_BODY
	t.set_type_variation("AppCard", "Button")
	for st in ["normal", "hover", "pressed", "hover_pressed", "disabled"]:
		t.set_stylebox(st, "AppCard", UiStyle.flat_panel(SURFACE_2 if st.begins_with("hover") else SURFACE, Color(ACCENT, 0.7) if st.begins_with("hover") else Color(1, 1, 1, 0.09), [10, 8], 8))
	t.set_stylebox("focus", "AppCard", UiStyle.flat_panel(Color(0, 0, 0, 0), ACCENT, [10, 8], 8))
	UiStyle.flat_button(t, "Button", "Button", SURFACE_2, Color(1, 1, 1, 0.12), SURFACE_3, ACCENT_DIM, TEXT, Color.WHITE, 15, [11, 5])
	UiStyle.flat_button(t, "Primary", "Button", ACCENT, ACCENT, ACCENT.lightened(0.15), ACCENT_DIM, Color("#06222a"), Color.WHITE, 15, [11, 5])
	UiStyle.flat_button(t, "Amber", "Button", UiStyle.AMBER, UiStyle.AMBER, UiStyle.AMBER.lightened(0.15), Color(0.7, 0.45, 0.05), Color("#2a1700"), Color("#2a1700"), 15, [11, 5])
	UiStyle.flat_button(t, "Danger", "Button", Color("#3a1b1d"), Color(0.8, 0.3, 0.3, 0.6), Color("#522427"), Color("#7a2c2c"), TEXT, TEXT, 15, [11, 5])
	UiStyle.flat_button(t, "Chip", "Button", Color(0, 0, 0, 0), Color(1, 1, 1, 0.14), SURFACE_2, ACCENT_DIM, TEXT, Color.WHITE, 14, [10, 3])
	UiStyle.flat_button(t, "Ghost", "Button", Color(0, 0, 0, 0), Color(0, 0, 0, 0), SURFACE_2, SURFACE_3, TEXT, TEXT, 15, [10, 5])
	t.set_color("font_color", "Label", TEXT)
	for v in [["Heading", 19, TEXT], ["Display", 28, TEXT], ["Muted", 12, MUTED], ["Accent", 14, ACCENT], ["Money", 15, ACCENT]]:
		t.set_type_variation(v[0], "Label")
		t.set_font_size("font_size", v[0], v[1])
		t.set_color("font_color", v[0], v[2])
	t.set_font("font", "Heading", UiStyle.F_HEAD)
	t.set_font("font", "Display", UiStyle.F_HEAD)
	t.set_font_size("font_size", "Heading", 24)
	t.set_font_size("font_size", "Display", 34)
	t.set_font("font", "Money", UiStyle.F_MONO)
	t.set_color("font_color", "Money", UiStyle.AMBER)
	t.set_stylebox("panel", "PanelContainer", UiStyle.flat_panel(SURFACE, Color(1, 1, 1, 0.08), [14, 12], 8))
	for s in ["normal", "focus"]:
		t.set_stylebox(s, "LineEdit", sb(BG, 8, 10, ACCENT if s == "focus" else LINE, 1))
	t.set_color("font_color", "LineEdit", TEXT)
	t.set_color("font_placeholder_color", "LineEdit", MUTED)
	t.set_color("caret_color", "LineEdit", ACCENT)
	var track := sb(SURFACE_3, 3, 0)
	track.content_margin_top = 2
	track.content_margin_bottom = 2
	t.set_stylebox("slider", "HSlider", track)
	t.set_stylebox("grabber_area", "HSlider", sb(ACCENT_DIM, 3, 0))
	t.set_stylebox("grabber_area_highlight", "HSlider", sb(ACCENT, 3, 0))
	UiStyle.flat_bar(t, ACCENT)
	for bar in ["VScrollBar", "HScrollBar"]:
		t.set_stylebox("scroll", bar, sb(Color(0, 0, 0, 0), 4, 3))
		for g in ["grabber", "grabber_highlight", "grabber_pressed"]:
			t.set_stylebox(g, bar, sb(SURFACE_3 if g == "grabber" else ACCENT_DIM, 4, 3))
	t.set_stylebox("panel", "PopupMenu", sb(SURFACE, 8, 6, LINE, 1))
	t.set_stylebox("hover", "PopupMenu", sb(SURFACE_3, 6, 6))
	t.set_color("font_color", "PopupMenu", TEXT)
	_theme = t
	return t


# ------------------------------------------------------------------ widgets

static func label(parent: Node, text: String, variation := "", wrap := false) -> Label:
	var l := Label.new()
	l.text = text
	if variation != "":
		l.theme_type_variation = variation
	if wrap:
		l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		l.custom_minimum_size = Vector2(40, 0)
		l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	parent.add_child(l)
	return l


static func button(parent: Node, text: String, cb: Callable, variation := "", enabled := true, icon := "") -> Button:
	var b := Button.new()
	b.text = text
	b.focus_mode = Control.FOCUS_NONE
	b.disabled = not enabled
	if variation != "":
		b.theme_type_variation = variation
	if icon != "":
		b.icon = OsIcon.texture(icon, TEXT if variation != "Primary" else Color("#06222a"), 18)
	b.pressed.connect(cb)
	parent.add_child(b)
	return b


static func chip(parent: Node, text: String, on: bool, cb: Callable) -> Button:
	var b := button(parent, text, cb, "Chip")
	b.toggle_mode = true
	b.button_pressed = on
	return b


static func hbox(parent: Node, sep := 8) -> HBoxContainer:
	var h := HBoxContainer.new()
	h.add_theme_constant_override("separation", sep)
	parent.add_child(h)
	return h


static func vbox(parent: Node, sep := 8) -> VBoxContainer:
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", sep)
	parent.add_child(v)
	return v


static func flow(parent: Node, sep := 6) -> HFlowContainer:
	var f := HFlowContainer.new()
	f.add_theme_constant_override("h_separation", sep)
	f.add_theme_constant_override("v_separation", sep)
	parent.add_child(f)
	return f


static func grid(parent: Node, cols: int, sep := 12) -> GridContainer:
	var g := GridContainer.new()
	g.columns = cols
	g.add_theme_constant_override("h_separation", sep)
	g.add_theme_constant_override("v_separation", sep)
	g.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	parent.add_child(g)
	return g


static func space(parent: Node) -> Control:
	var c := Control.new()
	c.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	c.size_flags_vertical = Control.SIZE_EXPAND_FILL
	c.mouse_filter = Control.MOUSE_FILTER_IGNORE
	parent.add_child(c)
	return c


## A raised surface; returns the column inside it.
static func card(parent: Node, bg := SURFACE, pad := 10, expand := true) -> VBoxContainer:
	var p := PanelContainer.new()
	var m := maxi(pad, 8)
	p.add_theme_stylebox_override("panel", UiStyle.flat_panel(SURFACE_2 if bg == SURFACE_2 else SURFACE, Color(1, 1, 1, 0.08), [m + 4, m + 2], 8))
	p.mouse_filter = Control.MOUSE_FILTER_PASS
	if expand:
		p.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	parent.add_child(p)
	return vbox(p, 5)


static func picture(parent: Node, tex: Texture2D, size: Vector2, cover := true) -> TextureRect:
	var r := TextureRect.new()
	r.texture = tex
	r.custom_minimum_size = size
	r.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	r.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED if cover else TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	r.clip_contents = true
	r.mouse_filter = Control.MOUSE_FILTER_IGNORE
	parent.add_child(r)
	return r


## A vertically scrolling column that fills what is left of its parent.
static func scroll(parent: Node, sep := 12) -> VBoxContainer:
	var s := ScrollContainer.new()
	s.size_flags_vertical = Control.SIZE_EXPAND_FILL
	s.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	s.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	parent.add_child(s)
	var v := vbox(s, sep)
	v.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	return v


static func clear(n: Node) -> void:
	for c in n.get_children():
		n.remove_child(c)
		c.queue_free()
