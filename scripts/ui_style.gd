class_name UiStyle
extends RefCounted
## ModelKit Paradise visual identity, shared with HobbyOS: graphite and navy, satin white, a cyan accent (the constant
## names are from the first palette: MOSS is the surface, BRASS the accent). One Theme for every screen, plus small
## procedural icons (no emoji, no font glyph dependence, ASCII text only). Apply with `control.theme = UiStyle.make_theme()`.
## Button states: normal / hover / pressed (also toggled-on) / disabled. Variations: KitCard, KitCardOwned, KitCardLocked,
## TitleButton, Danger; Label variations: Title, Heading, Muted, Money.

const MOSS := Color(0.12, 0.17, 0.25)
const MOSS_LIGHT := Color(0.16, 0.22, 0.32)
const SAGE := Color(0.35, 0.56, 0.66)
const CREAM := Color(0.93, 0.945, 0.955)
const CREAM_DIM := Color(0.62, 0.68, 0.76)
const CHARCOAL := Color(0.062, 0.088, 0.135)
const CHAR_LIGHT := Color(0.11, 0.14, 0.20)
const BRASS := Color(0.22, 0.775, 0.85)
const BRASS_DARK := Color(0.11, 0.42, 0.47)
const DANGER := Color(0.72, 0.28, 0.22)

const SPR := "res://assets/ui/sprites/"
const F_HEAD := preload("res://assets/ui/fonts/Rajdhani-Bold.ttf")
const F_BODY := preload("res://assets/ui/fonts/Inter.ttf")
const F_MONO := preload("res://assets/ui/fonts/IBMPlexMono-Medium.ttf")
const AMBER := Color(1.0, 0.72, 0.15)

static var _theme: Theme
static var _icons := {}


## Nine-patch from a supplied sprite (assets/ui/sprites, cut from the supplied UI sheets by tools/ui_extract.py + ui_pack.py).
## `m` = texture margins [left, top, right, bottom] in sprite pixels, `cm` = content margins (default = m).
static func tex_box(sprite: String, m: Array, cm := [], tint := Color.WHITE) -> StyleBoxTexture:
	var sb := StyleBoxTexture.new()
	sb.texture = load(SPR + sprite + ".png")
	sb.texture_margin_left = m[0]
	sb.texture_margin_top = m[1]
	sb.texture_margin_right = m[2]
	sb.texture_margin_bottom = m[3]
	var c: Array = cm if not cm.is_empty() else m
	sb.content_margin_left = c[0]
	sb.content_margin_top = c[1]
	sb.content_margin_right = c[2]
	sb.content_margin_bottom = c[3]
	sb.modulate_color = tint
	sb.axis_stretch_horizontal = StyleBoxTexture.AXIS_STRETCH_MODE_STRETCH
	sb.axis_stretch_vertical = StyleBoxTexture.AXIS_STRETCH_MODE_STRETCH
	return sb


static func sprite(name: String) -> Texture2D:
	return load(SPR + name + ".png")


## An icon tile from the sheet (home, kitmarket, paint, photo, collection, commissions, settings, tools, sanding, heart, comment, trophy, brush, cabinet).
static func tile(name: String, size := 64) -> TextureRect:
	var r := TextureRect.new()
	r.texture = load(SPR + "icon_" + name + ".png")
	r.custom_minimum_size = Vector2(size, size)
	r.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	r.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	r.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return r


static func box(bg: Color, radius := 8, margin := 10, border := Color(0, 0, 0, 0), bw := 0) -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.bg_color = bg
	sb.set_corner_radius_all(radius)
	sb.content_margin_left = margin + 2
	sb.content_margin_right = margin + 2
	sb.content_margin_top = margin * 0.6
	sb.content_margin_bottom = margin * 0.6
	if bw > 0:
		sb.border_color = border
		sb.set_border_width_all(bw)
	return sb


static func panel_style(alpha := 0.94) -> StyleBoxFlat:
	var sb := box(Color(CHARCOAL.r, CHARCOAL.g, CHARCOAL.b, alpha), 12, 14, Color(SAGE.r, SAGE.g, SAGE.b, 0.35), 1)
	sb.set_content_margin_all(16)
	sb.shadow_color = Color(0, 0, 0, 0.35)
	sb.shadow_size = 8
	return sb


## The big reward / completion card (sprite nine-patch).
static func reward_panel() -> StyleBox:
	return tex_box("panel_blue", [28, 26, 28, 26], [26, 24, 26, 24])


static func _btn(theme: Theme, type: String, base: String, bg: Color, border: Color, hover_bg: Color, press_bg: Color, text: Color, press_text: Color, margin := 10) -> void:
	if type != base:
		theme.set_type_variation(type, base)
	theme.set_stylebox("normal", type, box(bg, 8, margin, border, 1))
	theme.set_stylebox("hover", type, box(hover_bg, 8, margin, BRASS, 2))
	theme.set_stylebox("pressed", type, box(press_bg, 8, margin, BRASS, 1))
	theme.set_stylebox("hover_pressed", type, box(press_bg.lightened(0.08), 8, margin, BRASS, 2))
	theme.set_stylebox("disabled", type, box(CHAR_LIGHT, 8, margin, Color(0.22, 0.23, 0.23), 1))
	var ring := box(Color(0, 0, 0, 0), 8, margin, Color(0.85, 0.97, 1.0), 2)      # keyboard focus: a clear light ring
	ring.draw_center = false
	theme.set_stylebox("focus", type, ring)
	theme.set_color("font_color", type, text)
	theme.set_color("font_hover_color", type, Color.WHITE)
	theme.set_color("font_pressed_color", type, press_text)
	theme.set_color("font_hover_pressed_color", type, press_text)
	theme.set_color("font_disabled_color", type, Color(0.45, 0.46, 0.45))


## Button states drawn from the sprite sheets: normal / hover / pressed (also selected) / disabled, plus a keyboard-focus ring.
static func _sbtn(theme: Theme, type: String, base: String, n: String, h: String, p: String, d: String, text: Color, press_text: Color) -> void:
	if type != base:
		theme.set_type_variation(type, base)
	var m := [18, 13, 18, 13]
	var cm := [16, 9, 16, 9]
	theme.set_stylebox("normal", type, tex_box(n, m, cm))
	theme.set_stylebox("hover", type, tex_box(h, m, cm, Color(1.08, 1.08, 1.08)))
	theme.set_stylebox("pressed", type, tex_box(p, m, cm, Color(0.88, 0.88, 0.88)))
	theme.set_stylebox("hover_pressed", type, tex_box(p, m, cm, Color(1.12, 1.12, 1.12)))
	theme.set_stylebox("disabled", type, tex_box(d, m, cm))
	var ring := box(Color(0, 0, 0, 0), 4, 8, Color(0.9, 0.98, 1.0), 2)
	ring.draw_center = false
	theme.set_stylebox("focus", type, ring)
	theme.set_color("font_color", type, text)
	theme.set_color("font_hover_color", type, Color.WHITE if text != Color(0.04, 0.09, 0.12) else text)
	theme.set_color("font_pressed_color", type, press_text)
	theme.set_color("font_hover_pressed_color", type, press_text)
	theme.set_color("font_disabled_color", type, Color(0.55, 0.58, 0.62))
	theme.set_font("font", type, F_HEAD)
	theme.set_font_size("font_size", type, 18)


## Flat button (the house style): graphite fill, thin border, small radius, cyan only on hover / selection.
static func flat_button(theme: Theme, type: String, base: String, bg: Color, border: Color, hover_bg: Color, press_bg: Color, text: Color, press_text: Color, size := 15, pad := [12, 6]) -> void:
	if type != base:
		theme.set_type_variation(type, base)
	var mk := func(c: Color, b: Color, bw := 1) -> StyleBoxFlat:
		var sb := StyleBoxFlat.new()
		sb.bg_color = c
		sb.set_corner_radius_all(5)
		sb.set_border_width_all(bw)
		sb.border_color = b
		sb.content_margin_left = pad[0]
		sb.content_margin_right = pad[0]
		sb.content_margin_top = pad[1]
		sb.content_margin_bottom = pad[1]
		return sb
	theme.set_stylebox("normal", type, mk.call(bg, border))
	theme.set_stylebox("hover", type, mk.call(hover_bg, Color(BRASS.r, BRASS.g, BRASS.b, 0.75)))
	theme.set_stylebox("pressed", type, mk.call(press_bg, BRASS))
	theme.set_stylebox("hover_pressed", type, mk.call(press_bg.lightened(0.08), BRASS))
	theme.set_stylebox("disabled", type, mk.call(Color(bg.r, bg.g, bg.b, 0.5), Color(1, 1, 1, 0.05)))
	var ring := mk.call(Color(0, 0, 0, 0), Color(0.9, 0.98, 1.0), 2) as StyleBoxFlat
	ring.draw_center = false
	theme.set_stylebox("focus", type, ring)
	theme.set_color("font_color", type, text)
	theme.set_color("font_hover_color", type, text if text.get_luminance() < 0.3 else Color.WHITE)
	theme.set_color("font_pressed_color", type, press_text)
	theme.set_color("font_hover_pressed_color", type, press_text)
	theme.set_color("font_disabled_color", type, Color(0.5, 0.54, 0.6))
	theme.set_font("font", type, F_HEAD)
	theme.set_font_size("font_size", type, size)


## Flat panel: dark navy surface, 1 px hairline, 6 px corners.
static func flat_panel(bg := Color(0.075, 0.10, 0.15, 0.96), border := Color(1, 1, 1, 0.09), pad := [14, 12], radius := 6) -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.bg_color = bg
	sb.set_corner_radius_all(radius)
	sb.set_border_width_all(1)
	sb.border_color = border
	sb.content_margin_left = pad[0]
	sb.content_margin_right = pad[0]
	sb.content_margin_top = pad[1]
	sb.content_margin_bottom = pad[1]
	return sb


## One stationary track and one fill that grows (no frame, no second bar). Used by every ProgressBar through the theme.
static func flat_bar(theme: Theme, fill := BRASS) -> void:
	var bg := flat_panel(Color(0.04, 0.06, 0.09), Color(1, 1, 1, 0.10), [0, 0], 4)
	var fl := flat_panel(fill, Color(0, 0, 0, 0), [0, 0], 4)
	fl.set_border_width_all(0)
	theme.set_stylebox("background", "ProgressBar", bg)
	theme.set_stylebox("fill", "ProgressBar", fl)
	theme.set_constant("outline_size", "ProgressBar", 0)


## Eased value change for a ProgressBar (kills the previous tween).
static func ease_bar(bar: ProgressBar, v: float) -> void:
	if not bar.is_inside_tree() or absf(bar.value - v) < 0.001:
		bar.value = v
		return
	if bar.has_meta("tw"):
		var old = bar.get_meta("tw")
		if old is Tween and (old as Tween).is_valid():
			(old as Tween).kill()
	var tw := bar.create_tween()
	tw.tween_property(bar, "value", v, 0.35).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	bar.set_meta("tw", tw)


## Line icon cut from the supplied HUD sheet (white on transparent: tint it with modulate). Null when the name is unknown.
static func glyph(name: String) -> Texture2D:
	var path := "res://assets/ui/icons/%s.png" % name
	return load(path) as Texture2D if ResourceLoader.exists(path) else null


## A TextureRect showing glyph(name) at px size, tinted.
static func glyph_rect(name: String, px: float, tint := Color.WHITE) -> TextureRect:
	var r := TextureRect.new()
	r.texture = glyph(name)
	r.custom_minimum_size = Vector2(px, px)
	r.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	r.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	r.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	r.modulate = tint
	r.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return r


static func make_theme() -> Theme:
	if _theme != null:
		return _theme
	var t := Theme.new()
	t.default_font_size = 14
	_btn(t, "Button", "Button", MOSS, Color(SAGE.r, SAGE.g, SAGE.b, 0.5), MOSS_LIGHT, BRASS, CREAM, CHARCOAL)
	_btn(t, "Danger", "Button", Color(0.30, 0.15, 0.13), DANGER, Color(0.45, 0.20, 0.16), DANGER, CREAM, CREAM)
	_btn(t, "TitleButton", "Button", MOSS, SAGE, MOSS_LIGHT, BRASS, CREAM, CHARCOAL, 16)
	t.set_font_size("font_size", "TitleButton", 20)
	_btn(t, "KitCard", "Button", Color(0.13, 0.17, 0.15), Color(SAGE.r, SAGE.g, SAGE.b, 0.45), MOSS, BRASS, CREAM, CHARCOAL, 12)
	_btn(t, "KitCardOwned", "Button", Color(0.16, 0.25, 0.20), SAGE, MOSS_LIGHT, BRASS, CREAM, CHARCOAL, 12)
	_btn(t, "KitCardLocked", "Button", Color(0.12, 0.12, 0.12), Color(0.28, 0.28, 0.27), Color(0.17, 0.16, 0.15), Color(0.17, 0.16, 0.15), CREAM_DIM, CREAM_DIM, 12)
	for card in ["KitCard", "KitCardOwned", "KitCardLocked"]:
		t.set_constant("h_separation", card, 8)
	var gb := Color("#151d2b")
	var gh := Color("#1e2938")
	var line := Color(1, 1, 1, 0.12)
	flat_button(t, "Button", "Button", gb, line, gh, Color("#0f6f80"), CREAM, Color.WHITE)
	flat_button(t, "Primary", "Button", BRASS, BRASS, BRASS.lightened(0.15), BRASS_DARK, Color(0.03, 0.08, 0.11), Color.WHITE, 17)
	flat_button(t, "Amber", "Button", AMBER, AMBER, AMBER.lightened(0.15), Color(0.7, 0.45, 0.05), Color(0.12, 0.07, 0.0), Color(0.12, 0.07, 0.0), 17)
	flat_button(t, "Danger", "Button", Color("#3a1b1d"), Color(0.8, 0.3, 0.3, 0.6), Color("#522427"), Color("#7a2c2c"), CREAM, CREAM)
	flat_button(t, "TitleButton", "Button", gb, line, gh, Color("#0f6f80"), CREAM, Color.WHITE, 22, [18, 10])
	t.set_font("font", "KitCard", F_BODY)
	t.set_font("font", "KitCardOwned", F_BODY)
	t.set_font("font", "KitCardLocked", F_BODY)
	t.default_font = F_BODY
	t.set_color("font_color", "Label", CREAM)
	t.set_font("font", "Heading", F_HEAD)
	t.set_font("font", "Title", F_HEAD)
	t.set_font("font", "Money", F_MONO)
	t.set_type_variation("Mono", "Label")
	t.set_font("font", "Mono", F_MONO)
	t.set_color("font_color", "Mono", AMBER)
	t.set_type_variation("Title", "Label")
	t.set_font_size("font_size", "Title", 40)
	t.set_color("font_color", "Title", CREAM)
	t.set_type_variation("Heading", "Label")
	t.set_font_size("font_size", "Heading", 20)
	t.set_color("font_color", "Heading", BRASS)
	t.set_type_variation("Muted", "Label")
	t.set_color("font_color", "Muted", CREAM_DIM)
	t.set_type_variation("Money", "Label")
	t.set_color("font_color", "Money", BRASS)
	t.set_stylebox("panel", "PanelContainer", flat_panel())
	t.set_stylebox("panel", "Panel", flat_panel(Color(0.075, 0.10, 0.15, 0.96), Color(1, 1, 1, 0.09), [0, 0]))
	t.set_type_variation("PanelBlue", "PanelContainer")
	t.set_stylebox("panel", "PanelBlue", flat_panel(Color(0.06, 0.12, 0.19, 0.96), Color(BRASS.r, BRASS.g, BRASS.b, 0.35)))
	t.set_type_variation("PanelGold", "PanelContainer")
	t.set_stylebox("panel", "PanelGold", flat_panel(Color(0.13, 0.10, 0.05, 0.96), Color(AMBER.r, AMBER.g, AMBER.b, 0.55)))
	t.set_type_variation("PanelGrid", "PanelContainer")
	t.set_stylebox("panel", "PanelGrid", flat_panel(Color(0.09, 0.12, 0.18, 0.96), Color(1, 1, 1, 0.07), [12, 10]))
	t.set_type_variation("Chip", "PanelContainer")
	t.set_stylebox("panel", "Chip", flat_panel(Color(0.11, 0.15, 0.22), Color(1, 1, 1, 0.10), [10, 3], 11))
	flat_bar(t)
	# sliders: thin track, brass fill, round knob
	var track := box(Color(0.06, 0.07, 0.07), 3, 0)
	track.content_margin_top = 2
	track.content_margin_bottom = 2
	t.set_stylebox("slider", "HSlider", track)
	t.set_stylebox("grabber_area", "HSlider", box(BRASS_DARK, 3, 0))
	t.set_stylebox("grabber_area_highlight", "HSlider", box(BRASS, 3, 0))
	t.set_icon("grabber", "HSlider", icon("knob"))
	t.set_icon("grabber_highlight", "HSlider", icon("knob_hi"))
	t.set_icon("grabber_disabled", "HSlider", icon("knob"))
	t.set_color("font_color", "CheckBox", CREAM)
	t.set_color("font_hover_color", "CheckBox", Color.WHITE)
	t.set_stylebox("normal", "LineEdit", box(Color(0.07, 0.08, 0.08), 6, 8, Color(SAGE.r, SAGE.g, SAGE.b, 0.5), 1))
	t.set_stylebox("focus", "LineEdit", box(Color(0.07, 0.08, 0.08), 6, 8, BRASS, 1))
	t.set_color("font_color", "LineEdit", CREAM)
	return t


## Small procedural icons, 20 px: coin, followers, star, rank, knob, knob_hi.
static func icon(name: String) -> ImageTexture:
	if _icons.has(name):
		return _icons[name]
	var s := 20
	var img := Image.create(s, s, false, Image.FORMAT_RGBA8)
	img.fill(Color(0, 0, 0, 0))
	var c := Vector2(9.5, 9.5)
	for y in s:
		for x in s:
			var p := Vector2(x, y)
			var d := p.distance_to(c)
			var col := Color(0, 0, 0, 0)
			match name:
				"coin":
					if d < 8.5:
						col = BRASS_DARK if d > 7.0 else BRASS
					if absf(p.x - 9.5) < 1.2 and absf(p.y - 9.5) < 4.0:
						col = BRASS_DARK
				"followers":
					if p.distance_to(Vector2(9.5, 6.0)) < 3.6 or (p.y > 11.0 and p.y < 17.0 and absf(p.x - 9.5) < 6.0 - (p.y - 11.0) * 0.35):
						col = SAGE
				"star":
					var a := atan2(p.y - c.y, p.x - c.x)
					var r := 8.8 * (0.55 + 0.45 * absf(cos(2.5 * a + 1.2566)))
					if d < r * 0.95:
						col = BRASS
				"rank":
					if (p.y > 3.0 and p.y < 17.0 and absf(p.x - 9.5) < (p.y - 3.0) * 0.55 + 0.5):
						col = CREAM_DIM
				"knob", "knob_hi":
					if d < 8.0:
						col = BRASS if name == "knob_hi" else CREAM
			img.set_pixel(x, y, col)
	var tex := ImageTexture.create_from_image(img)
	_icons[name] = tex
	return tex


static func icon_rect(name: String) -> TextureRect:
	var r := TextureRect.new()
	r.texture = glyph(name)
	r.custom_minimum_size = Vector2(20, 20)
	r.stretch_mode = TextureRect.STRETCH_KEEP_CENTERED
	r.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return r
