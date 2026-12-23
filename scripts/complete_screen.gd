class_name CompleteScreen
extends Control
## The "model complete" reward card: a large turning preview of the finished model, the build grade, the score breakdown and one
## clear primary action. Only presents numbers the bench already computes (GateQuality); nothing here changes progression.
## Built by Workbench._show_panel; `actions` is [[label, Callable], ...] and the first entry is the primary button.

const GRADE_COL := {"S": Color(1.0, 0.80, 0.25), "A": Color(0.30, 0.85, 0.95), "B": Color(0.45, 0.85, 0.55), "C": Color(0.95, 0.65, 0.25), "D": Color(0.85, 0.40, 0.35)}
var PREVIEW := 360
var compact := false

var _pivot: Node3D
var _spin := 0.0
var _primary: Button
var _skip := Callable()
var _frame: Control
var _info := {}                             # style, date, first time (see Workbench._completion_info)


static func make(def: Dictionary, parts: int, secs: int, q: Dictionary, actions: Array, stream := {}, info := {}) -> CompleteScreen:
	var s := CompleteScreen.new()
	s.theme = UiStyle.make_theme()
	s.set_anchors_preset(Control.PRESET_FULL_RECT)
	s.mouse_filter = Control.MOUSE_FILTER_IGNORE
	s._info = info
	s._build(def, parts, secs, q, actions, stream)
	return s


## True while the pointer is over the card: the wheel must not zoom the 3D camera behind it.
func blocks(pos: Vector2) -> bool:
	return _frame != null and _frame.get_global_rect().has_point(pos)


func _process(delta: float) -> void:
	if _pivot != null:
		_spin += delta * 0.55
		_pivot.rotation.y = _spin


func _build(def: Dictionary, parts: int, secs: int, q: Dictionary, actions: Array, stream := {}) -> void:
	var vs: Vector2 = (Engine.get_main_loop() as SceneTree).root.get_visible_rect().size
	compact = vs.y < 640.0 or vs.x < 900.0
	var tight := not stream.is_empty() and vs.y < 900.0       # the stream results need the room that the detail lines used
	PREVIEW = 360 if not compact else clampi(int(vs.y * 0.45), 150, 260)
	var mid := CenterContainer.new()
	mid.set_anchors_preset(Control.PRESET_FULL_RECT)
	mid.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(mid)
	var frame := PanelContainer.new()
	frame.add_theme_stylebox_override("panel", UiStyle.reward_panel())

	mid.add_child(frame)
	_frame = frame
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 22)
	frame.add_child(row)
	var pv := PanelContainer.new()
	pv.theme_type_variation = "PanelGrid"
	pv.add_child(_preview(String(def["id"])))
	row.add_child(pv)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 8)
	v.custom_minimum_size = Vector2(360 if not compact else 300, 0)
	row.add_child(v)
	var head := Label.new()
	head.text = "MODEL COMPLETE"
	head.theme_type_variation = "Heading"
	head.add_theme_font_size_override("font_size", 16)
	v.add_child(head)
	var title := Label.new()
	title.text = String(def["title"])
	title.add_theme_font_size_override("font_size", 34)
	title.add_theme_font_override("font", UiStyle.F_HEAD)
	v.add_child(title)
	if not _info.is_empty():
		var about := Label.new()
		about.name = "About"
		var secs_ := int(_info.get("secs", secs))
		about.text = "%d pieces   |   %s   |   %s   |   %s\n%s" % [parts, "%d min %02d s building" % [secs_ / 60, secs_ % 60], _info.get("style", ""), _info.get("date", ""),
			"First %s you have completed!" % def["title"] if bool(_info.get("first", false)) else "%s number %d for your collection" % [def["title"], _info.get("number", 2)]]
		about.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		about.add_theme_font_size_override("font_size", 12)
		if bool(_info.get("first", false)):
			about.add_theme_color_override("font_color", UiStyle.AMBER)
		v.add_child(about)
	if String(_info.get("demo", "")) != "":
		var demo := Label.new()
		demo.name = "Demo"
		demo.text = _info["demo"]
		demo.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		demo.add_theme_font_size_override("font_size", 14)
		demo.add_theme_color_override("font_color", UiStyle.AMBER)
		v.add_child(demo)
	# the grade: big badge plus its name
	var gr := HBoxContainer.new()
	gr.add_theme_constant_override("separation", 14)
	v.add_child(gr)
	var letter := String(q["rating"])
	var col: Color = GRADE_COL.get(letter, UiStyle.BRASS)
	var badge := TextureRect.new()
	badge.name = "GradeBadge"
	badge.texture = UiStyle.sprite({"S": "grade_s", "A": "grade_a", "B": "grade_b"}.get(letter, "grade_c"))
	badge.custom_minimum_size = Vector2(120, 98) if not compact else Vector2(84, 68)
	badge.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	badge.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	var bl := Label.new()
	bl.set_anchors_preset(Control.PRESET_FULL_RECT)
	bl.text = letter
	bl.add_theme_font_size_override("font_size", 60 if not compact else 42)
	bl.add_theme_font_override("font", UiStyle.F_HEAD)
	bl.add_theme_color_override("font_color", col)
	bl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	bl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	badge.add_child(bl)
	gr.add_child(badge)
	var gt := VBoxContainer.new()
	gt.alignment = BoxContainer.ALIGNMENT_CENTER
	gr.add_child(gt)
	var gn := Label.new()
	gn.text = GateQuality.rating_name(letter)
	gn.add_theme_font_size_override("font_size", 24)
	gn.add_theme_color_override("font_color", col)
	gt.add_child(gn)
	var gs := Label.new()
	gs.text = "Build grade - %d / 100" % int(q["score"])
	gs.theme_type_variation = "Muted"
	gt.add_child(gs)
	# the score breakdown
	var ratings := VBoxContainer.new()
	ratings.name = "Ratings"
	ratings.add_theme_constant_override("separation", 5)
	v.add_child(ratings)
	for r in [["Cutting accuracy", int(q["cutting"])], ["Finish after cleanup", int(q["score"])], ["Assembly", 100]]:
		ratings.add_child(_score_row(String(r[0]), int(r[1]), col))
	var facts := Label.new()
	facts.text = "%d parts    %s    Gates: %d perfect, %d good, %d corrected, %d rough" % [parts, "%d min %02d s" % [secs / 60, secs % 60] if secs > 0 else "time not recorded", q["perfect"], q["good"], q["corrected"], q["rough"]]
	facts.theme_type_variation = "Muted"
	facts.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	facts.add_theme_font_size_override("font_size", 12)
	v.add_child(facts)
	facts.visible = not compact and not tight
	var marks := Label.new()
	marks.text = "Nubs left %d    Stress marks %d    Damage %d    Over-sanded %d" % [q["residue"], q["close"], q["damage"], q["blemish"]]
	marks.theme_type_variation = "Muted"
	marks.add_theme_font_size_override("font_size", 12)
	v.add_child(marks)
	marks.visible = not compact and not tight
	_stream_block(v, stream, secs)
	var gap := Control.new()
	gap.size_flags_vertical = Control.SIZE_EXPAND_FILL
	v.add_child(gap)
	if badge != null:
		badge.pivot_offset = badge.custom_minimum_size * 0.5
		badge.scale = Vector2(0.4, 0.4)
		create_tween().tween_property(badge, "scale", Vector2.ONE, 0.45).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT).set_delay(0.15)
	# the main action across the card, the rest two to a row so six choices still fit a short screen
	var gb := GridContainer.new()
	gb.columns = 2
	gb.add_theme_constant_override("h_separation", 6)
	gb.add_theme_constant_override("v_separation", 4)
	var btns: Container = v
	for i in actions.size():
		if i == 1:
			v.add_child(gb)
			btns = gb
		var b := Button.new()
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		b.text = String(actions[i][0])
		b.pressed.connect(actions[i][1])
		if i == 0:
			b.theme_type_variation = "Amber"
			b.custom_minimum_size = Vector2(0, 46 if not compact else 38)
			_primary = b
		if compact:
			b.add_theme_font_size_override("font_size", 14)
		btns.add_child(b)
	if not actions.is_empty():
		_skip = actions[-1][1]
	if _primary != null:
		_primary.grab_focus.call_deferred()      # Enter / Space takes the primary action; Tab and arrows reach the rest


## Escape skips the card: it is the last action (back to the workshop).
func _unhandled_key_input(event: InputEvent) -> void:
	if _skip.is_valid() and is_visible_in_tree() and event.is_action_pressed("ui_cancel"):
		get_viewport().set_input_as_handled()
		_skip.call()


func _score_row(label: String, value: int, col: Color) -> Control:
	var h := HBoxContainer.new()
	h.add_theme_constant_override("separation", 8)
	var l := Label.new()
	l.text = label
	l.custom_minimum_size = Vector2(150, 0)
	l.add_theme_font_size_override("font_size", 14)
	h.add_child(l)
	var bar := ProgressBar.new()
	bar.min_value = 0
	bar.max_value = 100
	bar.value = value
	bar.show_percentage = false
	bar.custom_minimum_size = Vector2(120, 18)
	bar.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	bar.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	var fl := UiStyle.flat_panel(UiStyle.AMBER if value >= 95 else UiStyle.BRASS, Color(0, 0, 0, 0), [0, 0], 4)
	fl.set_border_width_all(0)
	bar.add_theme_stylebox_override("fill", fl)
	h.add_child(bar)
	var n := Label.new()
	n.text = str(value)
	n.custom_minimum_size = Vector2(34, 0)
	n.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	n.theme_type_variation = "Mono"
	h.add_child(n)
	return h


## A small private 3D world with the kit's assembled model, turning slowly. Costs one extra viewport only while this card is open.
func _preview(id: String) -> Control:
	var svc := SubViewportContainer.new()
	svc.stretch = true
	svc.custom_minimum_size = Vector2(PREVIEW, PREVIEW)
	
	var vp := SubViewport.new()
	vp.size = Vector2i(PREVIEW, PREVIEW)
	vp.own_world_3d = true
	vp.transparent_bg = false
	vp.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	svc.add_child(vp)
	var env := Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = Color(0.07, 0.10, 0.16)
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color(0.62, 0.68, 0.8)
	env.ambient_light_energy = 0.65
	var cam := Camera3D.new()
	cam.environment = env
	cam.fov = 32.0
	vp.add_child(cam)
	var key := DirectionalLight3D.new()
	key.rotation_degrees = Vector3(-40, 35, 0)
	key.light_energy = 1.1
	vp.add_child(key)
	var rim := DirectionalLight3D.new()
	rim.rotation_degrees = Vector3(-20, -150, 0)
	rim.light_color = Color(0.5, 0.8, 1.0)
	rim.light_energy = 0.6
	vp.add_child(rim)
	_pivot = Node3D.new()
	vp.add_child(_pivot)
	ModelView.KitPacks.need(id)
	if ResourceLoader.exists("res://assets/kits/%s/%s_blockout.glb" % [id, id]):
		var model := ModelView.build({"kit": id})
		_pivot.add_child(model)
		var bb := AABB()
		var first := true
		for n in model.find_children("*", "MeshInstance3D", true, false):
			var mi := n as MeshInstance3D
			var xf := Transform3D()
			var p: Node = mi
			while p != null and p != model:
				xf = (p as Node3D).transform * xf
				p = p.get_parent()
			var a: AABB = xf * mi.get_aabb()
			bb = a if first else bb.merge(a)
			first = false
		model.position = -bb.get_center()
		var radius := maxf(bb.size.length() * 0.5, 0.01)
		var dist := radius / tan(deg_to_rad(cam.fov * 0.5)) * 1.12
		cam.keep_aspect = Camera3D.KEEP_WIDTH
		var cp := Vector3(0, radius * 0.25, dist * 0.8)
		cam.transform = Transform3D(Basis.looking_at(-cp, Vector3.UP), cp)     # (look_at needs the node in the tree)
	return svc


## HobbyLive results: numbers count up one after another. `stream` is {} (nothing), {"offline": $} or the manager's summary.
func _stream_block(v: VBoxContainer, stream: Dictionary, secs: int) -> void:
	if stream.is_empty():
		return
	if stream.has("offline"):
		var l := Label.new()
		l.text = "Finished without a stream: +$%d. Go live next time to earn far more." % int(stream["offline"])
		l.theme_type_variation = "Muted"
		l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		l.add_theme_font_size_override("font_size", 12)
		v.add_child(l)
		return
	var box := PanelContainer.new()
	box.name = "StreamResults"
	box.theme_type_variation = "PanelBlue"
	v.add_child(box)
	var inner := VBoxContainer.new()
	inner.add_theme_constant_override("separation", 4)
	box.add_child(inner)
	var head := Label.new()
	head.text = "STREAM RESULTS"
	head.theme_type_variation = "Heading"
	head.add_theme_font_size_override("font_size", 13)
	inner.add_child(head)
	var g := GridContainer.new()
	g.columns = 3
	head.visible = not compact
	g.add_theme_constant_override("h_separation", 14)
	g.add_theme_constant_override("v_separation", 3)
	inner.add_child(g)
	var cells := [
		["Total earned", float(stream.get("money", 0.0)), "$%.2f", true],
		["New followers", float(stream.get("followers", 0)), "+%d", false],
		["Peak viewers", float(stream.get("peak", 0)), "%d", false],
		["Best streak", float(stream.get("best", 0)), "%d", false],
		["Donations", float(stream.get("donations", 0.0)), "$%.2f", false],
		["Completion bonus", float(stream.get("payout", 0.0)), "$%.2f", false]]
	if not compact:
		cells.append(["Build time", float(secs), "", false])
	if Profile.sandbox():                       # no money in Sandbox
		cells = cells.filter(func(c): return String(c[0]) in ["Peak viewers", "Build time"])
	var i := 0
	for c in cells:
		var cell := VBoxContainer.new()
		cell.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		g.add_child(cell)
		var n := Label.new()
		n.text = String(c[0])
		n.theme_type_variation = "Muted"
		n.add_theme_font_size_override("font_size", 11)
		cell.add_child(n)
		var val := Label.new()
		val.add_theme_font_override("font", UiStyle.F_MONO)
		val.add_theme_font_size_override("font_size", 15 if not compact else 13)
		if bool(c[3]):
			val.add_theme_color_override("font_color", UiStyle.AMBER)
		cell.add_child(val)
		var fmt := String(c[2])
		var target := float(c[1])
		val.text = (fmt % 0.0) if fmt != "" else "0:00"
		var upd := func(f: float):
			if fmt == "":
				var t := int(target * f)
				val.text = "%d:%02d" % [t / 60, t % 60]
			else:
				val.text = fmt % (target * f if "$" in fmt else roundf(target * f))
		create_tween().tween_method(upd, 0.0, 1.0, 0.9).set_delay(0.35 + 0.18 * i).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
		i += 1
