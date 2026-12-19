class_name CompleteScreen
extends Control
## The "model complete" reward card: a large turning preview of the finished model, the build grade, the score breakdown and one
## clear primary action. Only presents numbers the bench already computes (GateQuality); nothing here changes progression.
## Built by Workbench._show_panel; `actions` is [[label, Callable], ...] and the first entry is the primary button.

const GRADE_COL := {"S": Color(1.0, 0.80, 0.25), "A": Color(0.30, 0.85, 0.95), "B": Color(0.45, 0.85, 0.55), "C": Color(0.95, 0.65, 0.25), "D": Color(0.85, 0.40, 0.35)}
const PREVIEW := 360

var _pivot: Node3D
var _spin := 0.0
var _primary: Button


static func make(def: Dictionary, parts: int, secs: int, q: Dictionary, actions: Array) -> CompleteScreen:
	var s := CompleteScreen.new()
	s.theme = UiStyle.make_theme()
	s.set_anchors_preset(Control.PRESET_FULL_RECT)
	s.mouse_filter = Control.MOUSE_FILTER_IGNORE
	s._build(def, parts, secs, q, actions)
	return s


func _process(delta: float) -> void:
	if _pivot != null:
		_spin += delta * 0.55
		_pivot.rotation.y = _spin


func _build(def: Dictionary, parts: int, secs: int, q: Dictionary, actions: Array) -> void:
	var mid := CenterContainer.new()
	mid.set_anchors_preset(Control.PRESET_FULL_RECT)
	mid.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(mid)
	var frame := PanelContainer.new()
	frame.add_theme_stylebox_override("panel", UiStyle.reward_panel())
	mid.add_child(frame)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 22)
	frame.add_child(row)
	row.add_child(_preview(String(def["id"])))
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 8)
	v.custom_minimum_size = Vector2(360, 0)
	row.add_child(v)
	var head := Label.new()
	head.text = "MODEL COMPLETE"
	head.theme_type_variation = "Heading"
	head.add_theme_font_size_override("font_size", 16)
	v.add_child(head)
	var title := Label.new()
	title.text = String(def["title"])
	title.add_theme_font_size_override("font_size", 28)
	v.add_child(title)
	# the grade: big badge plus its name
	var gr := HBoxContainer.new()
	gr.add_theme_constant_override("separation", 14)
	v.add_child(gr)
	var letter := String(q["rating"])
	var col: Color = GRADE_COL.get(letter, UiStyle.BRASS)
	var badge := PanelContainer.new()
	badge.name = "GradeBadge"
	badge.custom_minimum_size = Vector2(84, 84)
	badge.add_theme_stylebox_override("panel", UiStyle.badge(col))
	var bl := Label.new()
	bl.text = letter
	bl.add_theme_font_size_override("font_size", 56)
	bl.add_theme_color_override("font_color", Color(0.06, 0.08, 0.13))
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
	var marks := Label.new()
	marks.text = "Nubs left %d    Stress marks %d    Damage %d    Over-sanded %d" % [q["residue"], q["close"], q["damage"], q["blemish"]]
	marks.theme_type_variation = "Muted"
	marks.add_theme_font_size_override("font_size", 12)
	v.add_child(marks)
	var gap := Control.new()
	gap.size_flags_vertical = Control.SIZE_EXPAND_FILL
	v.add_child(gap)
	for i in actions.size():
		var b := Button.new()
		b.text = String(actions[i][0])
		b.pressed.connect(actions[i][1])
		if i == 0:
			b.theme_type_variation = "Primary"
			b.custom_minimum_size = Vector2(0, 46)
			_primary = b
		v.add_child(b)
	if _primary != null:
		_primary.grab_focus.call_deferred()      # Enter / Space takes the primary action; Tab and arrows reach the rest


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
	bar.custom_minimum_size = Vector2(120, 12)
	bar.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	bar.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	bar.add_theme_stylebox_override("fill", UiStyle.box(col, 5, 0))
	h.add_child(bar)
	var n := Label.new()
	n.text = str(value)
	n.custom_minimum_size = Vector2(34, 0)
	n.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	h.add_child(n)
	return h


## A small private 3D world with the kit's assembled model, turning slowly. Costs one extra viewport only while this card is open.
func _preview(id: String) -> Control:
	var svc := SubViewportContainer.new()
	svc.stretch = true
	svc.custom_minimum_size = Vector2(PREVIEW, PREVIEW)
	svc.add_theme_stylebox_override("panel", UiStyle.box(Color(0.04, 0.06, 0.10), 10, 0))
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
		cam.position = Vector3(0, radius * 0.30, dist)
		cam.look_at(Vector3(0, -radius * 0.28, 0))
	return svc
