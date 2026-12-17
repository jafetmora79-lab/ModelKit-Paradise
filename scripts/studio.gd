class_name Studio
extends CanvasLayer
## Photo studio: backdrops, camera angles, turntable, filters, framing, a score for the shot, and posting to the feed.

signal closed
signal posted(post: Dictionary)

const PANEL_W := 236.0
const BACKDROPS := [
	{"name": "Workshop", "need": 0, "bg": Color(0.13, 0.15, 0.18), "floor": Color(0.2, 0.22, 0.26), "amb": Color(0.70, 0.72, 0.75), "amb_e": 0.62,
		"sun": Color(1, 0.99, 0.96), "sun_e": 0.6, "sun_rot": Vector3(-50, 150, 0), "rough": 0.9, "metal": 0.0},
	{"name": "Light studio", "need": 0, "bg": Color(0.86, 0.87, 0.9), "floor": Color(0.93, 0.93, 0.95), "amb": Color(1, 1, 1), "amb_e": 0.95,
		"sun": Color(1, 1, 1), "sun_e": 0.7, "sun_rot": Vector3(-60, 140, 0), "rough": 0.6, "metal": 0.0},
	{"name": "Sunset", "need": 25, "sky": [Color(0.16, 0.18, 0.42), Color(1.0, 0.58, 0.32), Color(0.42, 0.3, 0.25)], "floor": Color(0.5, 0.34, 0.26),
		"amb": Color(1.0, 0.7, 0.55), "amb_e": 0.55, "sun": Color(1.0, 0.62, 0.38), "sun_e": 1.35, "sun_rot": Vector3(-14, 118, 0), "rough": 0.95, "metal": 0.0},
	{"name": "Neon night", "need": 100, "bg": Color(0.04, 0.025, 0.09), "floor": Color(0.06, 0.05, 0.11), "amb": Color(0.35, 0.25, 0.6), "amb_e": 0.45,
		"sun": Color(0.55, 0.4, 1.0), "sun_e": 0.35, "sun_rot": Vector3(-40, 60, 0), "rough": 0.25, "metal": 0.35,
		"lights": [[Color(1, 0.1, 0.65), Vector3(-7, 4, 5)], [Color(0.1, 0.9, 1.0), Vector3(7, 4, -5)]]},
	{"name": "Arctic", "need": 250, "bg": Color(0.74, 0.85, 0.96), "floor": Color(0.95, 0.97, 1.0), "amb": Color(0.8, 0.9, 1.0), "amb_e": 0.95,
		"sun": Color(0.92, 0.96, 1.0), "sun_e": 1.0, "sun_rot": Vector3(-35, 200, 0), "rough": 0.7, "metal": 0.0},
]
const ANGLES := [
	{"name": "Hero 3/4", "yaw": 0.75, "pitch": 0.2, "dist": 1.0},
	{"name": "Side", "yaw": 0.0, "pitch": 0.1, "dist": 1.05},
	{"name": "Low hero", "yaw": 0.6, "pitch": -0.04, "dist": 0.9},
	{"name": "Front", "yaw": 1.45, "pitch": 0.15, "dist": 0.95},
	{"name": "Rear 3/4", "yaw": -0.85, "pitch": 0.25, "dist": 1.0},
	{"name": "Top down", "yaw": 0.2, "pitch": 1.2, "dist": 1.1},
]
const FILTERS := [
	{"name": "Natural", "sat": 1.0, "con": 1.0, "tint": Color(1, 1, 1), "vig": 0.12},
	{"name": "Warm", "sat": 1.1, "con": 1.02, "tint": Color(1.08, 1.0, 0.9), "vig": 0.2},
	{"name": "Cool", "sat": 1.0, "con": 1.0, "tint": Color(0.92, 0.98, 1.1), "vig": 0.2},
	{"name": "Mono", "sat": 0.0, "con": 1.18, "tint": Color(1, 1, 1), "vig": 0.35},
	{"name": "Vivid", "sat": 1.45, "con": 1.1, "tint": Color(1, 1, 1), "vig": 0.15},
	{"name": "Film", "sat": 0.85, "con": 1.15, "tint": Color(1.04, 1.0, 0.94), "vig": 0.5},
]
const FRAMES := [{"name": "Square"}, {"name": "Portrait"}, {"name": "Wide"}]
const FILTER_SHADER := """
shader_type canvas_item;
uniform sampler2D scr : hint_screen_texture, filter_linear;
uniform vec3 tint = vec3(1.0);
uniform float sat = 1.0;
uniform float con = 1.0;
uniform float vig = 0.15;
void fragment() {
	vec3 c = texture(scr, SCREEN_UV).rgb;
	float l = dot(c, vec3(0.299, 0.587, 0.114));
	c = mix(vec3(l), c, sat);
	c = (c - 0.5) * con + 0.5;
	c *= tint;
	vec2 d = SCREEN_UV - 0.5;
	c *= 1.0 - vig * dot(d, d) * 3.2;
	COLOR = vec4(c, 1.0);
}
"""

var active := false

var _env: Environment
var _sun: DirectionalLight3D
var _floor_mat: StandardMaterial3D
var bench: Node3D
var floor_tex: Texture2D
var _rig: OrbitCamera
var _kit: Kit
var _eco: Economy
var _center: Vector3
var _dist: float
var _hud: CanvasLayer
var _tray_board: Node3D
var _kit_title: String
var _painted := false

var _filter_layer: CanvasLayer
var _filter_mat: ShaderMaterial
var _ui: Control
var _frame_ctl: Control
var _bd_i := 0
var _ang_i := 0
var _flt_i := 0
var _frm_i := 0
var _turn := false
var _extra: Array = []
var _btn_groups: Dictionary = {}
var _toast: Label
var _result: Control
var _shot: Image
var _shot_score: Dictionary
var _caption: LineEdit
var _turn_btn: Button


func setup(env: Environment, sun: DirectionalLight3D, floor_mat: StandardMaterial3D, rig: OrbitCamera, kit: Kit, eco: Economy,
		center: Vector3, dist: float, hud: CanvasLayer, tray_board: Node3D, title: String) -> void:
	_env = env; _sun = sun; _floor_mat = floor_mat; _rig = rig; _kit = kit; _eco = eco
	_center = center; _dist = dist; _hud = hud; _tray_board = tray_board; _kit_title = title
	layer = 10
	visible = false
	_filter_layer = CanvasLayer.new()
	_filter_layer.layer = 5
	_filter_layer.visible = false
	var fr := ColorRect.new()
	fr.set_anchors_preset(Control.PRESET_FULL_RECT)
	fr.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var sh := Shader.new()
	sh.code = FILTER_SHADER
	_filter_mat = ShaderMaterial.new()
	_filter_mat.shader = sh
	fr.material = _filter_mat
	_filter_layer.add_child(fr)
	add_child(_filter_layer)
	_build_ui()


# ---------------------------------------------------------------- open / close

func open(painted: bool) -> void:
	active = true
	_painted = painted
	visible = true
	_filter_layer.visible = true
	_hud.visible = false
	_tray_board.visible = false
	if bench != null:
		bench.visible = false
		_floor_mat.albedo_texture = null
	_kit.set_studio(true)
	_refresh_buttons()
	_set_backdrop(_bd_i if _unlocked(_bd_i) else 0)
	_set_filter(_flt_i)
	_set_angle(_ang_i)
	_layout_frame()


func close() -> void:
	active = false
	visible = false
	_filter_layer.visible = false
	_result.visible = false
	_hud.visible = true
	_tray_board.visible = true
	_kit.set_studio(false)
	_apply_backdrop(0)
	if bench != null:
		bench.visible = true
		_floor_mat.albedo_texture = floor_tex
		_floor_mat.albedo_color = Color.WHITE
	_rig.target = _center
	closed.emit()


func _unlocked(i: int) -> bool:
	return _eco.followers >= int(BACKDROPS[i]["need"])


# ---------------------------------------------------------------- effects

func _set_backdrop(i: int) -> void:
	if not _unlocked(i):
		_say("Locked: reach %d followers to unlock %s" % [BACKDROPS[i]["need"], BACKDROPS[i]["name"]])
		return
	_bd_i = i
	_apply_backdrop(i)
	_refresh_buttons()


func _apply_backdrop(i: int) -> void:
	var b: Dictionary = BACKDROPS[i]
	if b.has("sky"):
		var sky := Sky.new()
		var m := ProceduralSkyMaterial.new()
		m.sky_top_color = b["sky"][0]
		m.sky_horizon_color = b["sky"][1]
		m.ground_horizon_color = b["sky"][1]
		m.ground_bottom_color = b["sky"][2]
		sky.sky_material = m
		_env.sky = sky
		_env.background_mode = Environment.BG_SKY
	else:
		_env.background_mode = Environment.BG_COLOR
		_env.background_color = b["bg"]
	_env.ambient_light_color = b["amb"]
	_env.ambient_light_energy = b["amb_e"]
	_sun.light_color = b["sun"]
	_sun.light_energy = b["sun_e"]
	_sun.rotation_degrees = b["sun_rot"]
	_floor_mat.albedo_color = b["floor"]
	_floor_mat.roughness = b["rough"]
	_floor_mat.metallic = b["metal"]
	for l in _extra:
		l.queue_free()
	_extra.clear()
	for spec in b.get("lights", []):
		var o := OmniLight3D.new()
		o.light_color = spec[0]
		o.light_energy = 3.5
		o.omni_range = 26.0
		_kit.get_parent().add_child(o)
		o.position = _center + spec[1]
		_extra.append(o)


func _set_filter(i: int) -> void:
	_flt_i = i
	var f: Dictionary = FILTERS[i]
	_filter_mat.set_shader_parameter("sat", f["sat"])
	_filter_mat.set_shader_parameter("con", f["con"])
	_filter_mat.set_shader_parameter("tint", Vector3(f["tint"].r, f["tint"].g, f["tint"].b))
	_filter_mat.set_shader_parameter("vig", f["vig"])
	_refresh_buttons()


func _set_angle(i: int) -> void:
	_ang_i = i
	var a: Dictionary = ANGLES[i]
	_rig.go(_center, _dist * a["dist"], PI + a["yaw"], a["pitch"])
	_refresh_buttons()


func _set_frame(i: int) -> void:
	_frm_i = i
	_layout_frame()
	_refresh_buttons()


func _wpp() -> float:
	return 2.0 * _rig.distance * tan(deg_to_rad(_rig.camera.fov) * 0.5) / maxf(get_viewport().get_visible_rect().size.y, 1.0)


func _process(delta: float) -> void:
	if not active:
		return
	if _turn and not _result.visible:
		_rig.yaw += delta * 0.45
	# the controls sit on the left: shift the camera so the subject is centred in the free area
	_rig.target = _center - _rig.camera.global_transform.basis.x * (PANEL_W * 0.5 * _wpp())


func _frame_rect() -> Rect2:
	var vp := get_viewport().get_visible_rect().size
	var free_w := vp.x - PANEL_W
	var cx := PANEL_W + free_w * 0.5
	var w: float
	var h: float
	match _frm_i:
		0:
			h = minf(vp.y * 0.9, free_w * 0.94); w = h
		1:
			h = minf(vp.y * 0.92, free_w * 0.94 * 1.25); w = h * 0.8
		_:
			w = free_w * 0.95; h = w * 9.0 / 16.0
			if h > vp.y * 0.9:
				h = vp.y * 0.9; w = h * 16.0 / 9.0
	return Rect2(Vector2(cx - w * 0.5, vp.y * 0.5 - h * 0.5), Vector2(w, h))


func _layout_frame() -> void:
	_frame_ctl.queue_redraw()


# ---------------------------------------------------------------- UI

func _btn(parent: Control, text: String, cb: Callable) -> Button:
	var b := Button.new()
	b.text = text
	b.focus_mode = Control.FOCUS_NONE
	b.pressed.connect(cb)
	parent.add_child(b)
	return b


func _group(box: VBoxContainer, key: String, title: String, labels: Array, cb: Callable, cols := 2) -> void:
	var t := Label.new()
	t.text = title
	t.add_theme_font_size_override("font_size", 12)
	t.modulate = Color(1, 1, 1, 0.6)
	box.add_child(t)
	var g := GridContainer.new()
	g.columns = cols
	g.add_theme_constant_override("h_separation", 4)
	g.add_theme_constant_override("v_separation", 4)
	box.add_child(g)
	var arr: Array = []
	for i in labels.size():
		var b := _btn(g, String(labels[i]), cb.bind(i))
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		b.custom_minimum_size = Vector2(0, 28)
		arr.append(b)
	_btn_groups[key] = arr


func _build_ui() -> void:
	_ui = Control.new()
	_ui.set_anchors_preset(Control.PRESET_FULL_RECT)
	_ui.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_ui)
	_frame_ctl = Control.new()
	_frame_ctl.set_anchors_preset(Control.PRESET_FULL_RECT)
	_frame_ctl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_frame_ctl.draw.connect(_draw_frame)
	_ui.add_child(_frame_ctl)

	var panel := PanelContainer.new()
	panel.set_anchors_preset(Control.PRESET_LEFT_WIDE)
	panel.custom_minimum_size = Vector2(PANEL_W, 0)
	panel.offset_right = PANEL_W
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.09, 0.1, 0.13, 0.96)
	sb.set_content_margin_all(10)
	panel.add_theme_stylebox_override("panel", sb)
	_ui.add_child(panel)
	var scroll := ScrollContainer.new()
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	panel.add_child(scroll)
	var box := VBoxContainer.new()
	box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	box.add_theme_constant_override("separation", 5)
	scroll.add_child(box)
	var title := Label.new()
	title.text = "PHOTO STUDIO"
	title.add_theme_font_size_override("font_size", 18)
	box.add_child(title)
	var bn: Array = []
	for b in BACKDROPS:
		bn.append(b["name"])
	_group(box, "bd", "BACKDROP", bn, _set_backdrop)
	var an: Array = []
	for a in ANGLES:
		an.append(a["name"])
	_group(box, "ang", "CAMERA ANGLE  (right-drag / wheel to fine-tune)", an, _set_angle)
	_turn_btn = _btn(box, "Turntable: OFF", func():
		_turn = not _turn
		_refresh_buttons())
	var fn: Array = []
	for f in FILTERS:
		fn.append(f["name"])
	_group(box, "flt", "FILTER", fn, _set_filter)
	var frn: Array = []
	for f in FRAMES:
		frn.append(f["name"])
	_group(box, "frm", "FRAME", frn, _set_frame, 3)
	var sp := Control.new()
	sp.custom_minimum_size = Vector2(0, 6)
	box.add_child(sp)
	var shoot := _btn(box, "SHOOT  (Space)", _shoot)
	shoot.custom_minimum_size = Vector2(0, 40)
	_btn(box, "Back to the workshop", close)
	_toast = Label.new()
	_toast.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_toast.modulate = Color(1.0, 0.85, 0.4)
	box.add_child(_toast)
	_build_result()


func _say(t: String) -> void:
	_toast.text = t


func _draw_frame() -> void:
	var r := _frame_rect()
	var vp := get_viewport().get_visible_rect().size
	var dim := Color(0, 0, 0, 0.55)
	_frame_ctl.draw_rect(Rect2(0, 0, vp.x, r.position.y), dim)
	_frame_ctl.draw_rect(Rect2(0, r.end.y, vp.x, vp.y - r.end.y), dim)
	_frame_ctl.draw_rect(Rect2(0, r.position.y, r.position.x, r.size.y), dim)
	_frame_ctl.draw_rect(Rect2(r.end.x, r.position.y, vp.x - r.end.x, r.size.y), dim)
	_frame_ctl.draw_rect(r, Color(1, 1, 1, 0.85), false, 2.0)
	for k in [1, 2]:
		_frame_ctl.draw_line(Vector2(r.position.x + r.size.x * k / 3.0, r.position.y), Vector2(r.position.x + r.size.x * k / 3.0, r.end.y), Color(1, 1, 1, 0.18))
		_frame_ctl.draw_line(Vector2(r.position.x, r.position.y + r.size.y * k / 3.0), Vector2(r.end.x, r.position.y + r.size.y * k / 3.0), Color(1, 1, 1, 0.18))


func _refresh_buttons() -> void:
	for i in _btn_groups["bd"].size():
		var b: Button = _btn_groups["bd"][i]
		var need: int = BACKDROPS[i]["need"]
		b.text = BACKDROPS[i]["name"] + ("" if _unlocked(i) else "\n(%d followers)" % need)
		b.modulate = Color(1, 1, 1) if _unlocked(i) else Color(1, 1, 1, 0.5)
		b.button_pressed = false
		b.theme_type_variation = ""
		b.add_theme_color_override("font_color", Color(0.4, 1, 0.6) if i == _bd_i else Color(1, 1, 1))
	for key in ["ang", "flt", "frm"]:
		var cur: int = {"ang": _ang_i, "flt": _flt_i, "frm": _frm_i}[key]
		for i in _btn_groups[key].size():
			_btn_groups[key][i].add_theme_color_override("font_color", Color(0.4, 1, 0.6) if i == cur else Color(1, 1, 1))
	_turn_btn.text = "Turntable: " + ("ON" if _turn else "OFF")


func _unhandled_key_input(event: InputEvent) -> void:
	if active and event is InputEventKey and event.pressed and not event.echo:
		if event.keycode == KEY_SPACE and not _result.visible:
			_shoot()
		elif event.keycode == KEY_ESCAPE:
			if _result.visible:
				_result.visible = false
			else:
				close()


# ---------------------------------------------------------------- shooting and scoring

func _shoot() -> void:
	_ui.visible = false
	await RenderingServer.frame_post_draw
	await RenderingServer.frame_post_draw
	AudioManager.get_or_create(get_tree()).cue("shutter")
	var img := get_viewport().get_texture().get_image()
	var vp := get_viewport().get_visible_rect().size
	var k := float(img.get_width()) / vp.x
	var r := _frame_rect()
	_shot = img.get_region(Rect2i(Vector2i(r.position * k), Vector2i(r.size * k)))
	_ui.visible = true
	_shot_score = _score(r)
	_show_result()


func _score(r: Rect2) -> Dictionary:
	var rows: Array = []
	var total := 0
	var build := 40
	rows.append(["Build", build, 40]); total += build
	var fin := (15 if _painted else 0) + (5 if _kit.stickers_enabled else 0)
	rows.append(["Finish (paint / stickers)", fin, 20]); total += fin
	# composition: is the whole kit in the frame, and does it fill a good part of it?
	var sr := _kit.screen_rect(_rig.camera)
	var comp := 0
	var note := ""
	if sr.size.x > 0.0:
		var inside := r.grow(-r.size.x * 0.01).encloses(sr)
		var fill := maxf(sr.size.x / r.size.x, sr.size.y / r.size.y)
		if not inside:
			comp = 4
			note = "kit cut off"
		elif fill >= 0.45 and fill <= 0.9:
			comp = 20
		elif fill >= 0.3:
			comp = 13
			note = "a bit small" if fill < 0.45 else "very tight"
		else:
			comp = 7
			note = "too far away"
	rows.append(["Composition" + ((" (%s)" % note) if note != "" else ""), comp, 20]); total += comp
	var last: Dictionary = _eco.posts[0] if not _eco.posts.is_empty() else {}
	var bd := 10 if (last.is_empty() or int(last.get("backdrop", -1)) != _bd_i) else 4
	var ag := 10 if (last.is_empty() or int(last.get("angle", -1)) != _ang_i) else 4
	rows.append(["Backdrop variety", bd, 10]); total += bd
	rows.append(["Angle variety", ag, 10]); total += ag
	var fl := 0 if _flt_i == 0 else 5
	rows.append(["Filter", fl, 5]); total += fl
	return {"total": total, "stars": clampi(1 + int(round(total / 25.0)), 1, 5), "rows": rows}


func _build_result() -> void:
	_result = Control.new()
	_result.set_anchors_preset(Control.PRESET_FULL_RECT)
	_result.visible = false
	add_child(_result)
	var dim := ColorRect.new()
	dim.color = Color(0, 0, 0, 0.78)
	dim.set_anchors_preset(Control.PRESET_FULL_RECT)
	_result.add_child(dim)
	var cc := CenterContainer.new()
	cc.set_anchors_preset(Control.PRESET_FULL_RECT)
	_result.add_child(cc)
	var pc := PanelContainer.new()
	pc.name = "Card"
	cc.add_child(pc)
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.12, 0.13, 0.17)
	sb.set_corner_radius_all(10)
	sb.set_content_margin_all(14)
	pc.add_theme_stylebox_override("panel", sb)
	var row := HBoxContainer.new()
	row.name = "Row"
	row.add_theme_constant_override("separation", 16)
	pc.add_child(row)
	var tr := TextureRect.new()
	tr.name = "Photo"
	tr.custom_minimum_size = Vector2(380, 380)
	tr.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	tr.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	row.add_child(tr)
	var col := VBoxContainer.new()
	col.name = "Info"
	col.custom_minimum_size = Vector2(300, 0)
	col.add_theme_constant_override("separation", 8)
	row.add_child(col)
	var stars := Label.new()
	stars.name = "Stars"
	stars.add_theme_font_size_override("font_size", 24)
	stars.modulate = Color(1.0, 0.82, 0.3)
	col.add_child(stars)
	var rb := RichTextLabel.new()
	rb.name = "Rows"
	rb.bbcode_enabled = true
	rb.fit_content = true
	rb.scroll_active = false
	col.add_child(rb)
	_caption = LineEdit.new()
	_caption.max_length = 90
	col.add_child(_caption)
	var btns := HBoxContainer.new()
	col.add_child(btns)
	var post := _btn(btns, "Post it", _post)
	post.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_btn(btns, "Retake", func(): _result.visible = false)


func _show_result() -> void:
	var card := _result.find_child("Card", true, false)
	var row := card.get_node("Row")
	row.get_node("Photo").texture = ImageTexture.create_from_image(_shot)
	var info := row.get_node("Info")
	var st: int = _shot_score["stars"]
	info.get_node("Stars").text = "Rating: " + "*".repeat(st) + "-".repeat(5 - st) + "   %d/100" % _shot_score["total"]
	var t := ""
	for r in _shot_score["rows"]:
		t += "%s  [b]%d[/b] / %d\n" % [r[0], r[1], r[2]]
	info.get_node("Rows").text = t
	_caption.text = "Finished my %s! %s backdrop, %s." % [_kit_title, BACKDROPS[_bd_i]["name"], ANGLES[_ang_i]["name"].to_lower()]
	_result.visible = true
	card.reset_size()


func _post() -> void:
	var th := _shot.duplicate() as Image
	var s := 420.0 / float(maxi(th.get_width(), th.get_height()))
	th.resize(int(th.get_width() * s), int(th.get_height() * s), Image.INTERPOLATE_LANCZOS)
	var b64 := Marshalls.raw_to_base64(th.save_jpg_to_buffer(0.82))
	var post := _eco.add_post({"kit": _kit_title, "caption": _caption.text, "stars": _shot_score["stars"], "score": _shot_score["total"],
		"breakdown": _shot_score["rows"], "backdrop": _bd_i, "angle": _ang_i, "thumb": b64, "painted": _painted})
	_result.visible = false
	posted.emit(post)
	close()
