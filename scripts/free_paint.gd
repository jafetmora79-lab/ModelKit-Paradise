extends RefCounted
## "Free paint" at the booth: any colour, any size, on a finished model. The chosen part is the only one that takes paint (the
## others are masked, or put away). StationPaint owns the model and hands everything here while `on`. Paint is kept by itself:
## after a pause, and when the player leaves.

const PaintArt := preload("res://scripts/paint_art.gd")
const PaintCanvas := preload("res://scripts/paint_canvas.gd")
const SWATCHES := ["f2f2ee", "9aa0a8", "4a4f57", "15161a", "c8201c", "7a1218", "f07818", "f6c01c", "4f8a34", "1f4a2c", "18a8c4", "1c4fc0", "14204a", "6a2ca8", "e05a94", "8a5a34"]
const TOOLS := [["air", "Airbrush"], ["brush", "Brush"], ["erase", "Eraser"], ["fill", "Fill piece"], ["pick", "Pick colour"]]
const KEYS := {KEY_A: "air", KEY_B: "brush", KEY_E: "erase", KEY_G: "fill", KEY_I: "pick"}
const HINT := "Left: paint, or choose another piece\nRight-drag: turn   Wheel: zoom   Middle-drag: move\nCtrl + wheel or [ ]: brush size   Shift + click: straight line\nZ: undo   Y: redo   A B E G I: tools"

var hub: StationHub
var on := false
var part := ""
var tool_id := "air"
var size := 0.45                         # 0..1 on a curve: hair-fine to broad
var strength := 0.5
var ink := Color("c8201c")
var solo := false

var canvas: PaintCanvas
var _host: StationPaint
var _model: Node3D
var _rec := {}
var _tri := {}
var _long := 10.0                        # longest side of the model, bench units
var _yaw := 0.0
var _tilt := 0.0
var _home := Vector3.ZERO
var _mid := Vector3.ZERO
var _drag := false
var _mouse := Vector2(-99, -99)
var _last := Vector2.ZERO
var _joined := false
var _line_from := Vector2.INF
var _under := ""
var _hit := {}
var _flash := 0.0
var _idle := 0.0
var _saved_at := 0
var _dirty_look := false
var _cursor: Control
var _base_img: Image
var _picker: ColorPicker
var _undo_btn: Button
var _redo_btn: Button


static func supports(rec: Dictionary) -> bool:
	return not rec.is_empty() and PaintArt.supports(String(rec["kit"]))


# ------------------------------------------------------------------ opening and closing

func open(host: StationPaint, holder: Node3D, rec: Dictionary) -> void:
	_host = host
	_model = holder.get_child(0) as Node3D
	_rec = rec
	if not rec.has("art"):
		rec["art"] = {"rev": 0, "base": "factory"}
	on = true
	part = ""
	solo = false
	_tri.clear()
	for mi in ModelView.parts(_model):
		_tri[String((mi as Node).name)] = (mi as MeshInstance3D).mesh.generate_triangle_mesh()
	var bb: AABB = _model.get_meta("box")
	_mid = bb.get_center()
	_long = bb.get_longest_axis_size()
	_home = _model.position + _mid
	_yaw = _model.rotation.y
	_tilt = 0.0
	canvas = PaintCanvas.new()
	canvas.name = "FreePaintCanvas"
	hub.add_child(canvas)
	canvas.plain = (rec["art"].get("plain", {}) as Dictionary).duplicate(true)
	canvas.plain_changed.connect(func():
		_rec["art"]["plain"] = canvas.plain.duplicate(true)
		_look())
	canvas.setup(_model, PaintArt.images(rec, PaintArt.size()))
	_saved_at = 0
	_look()
	_cursor = Control.new()
	_cursor.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_cursor.set_anchors_preset(Control.PRESET_FULL_RECT)
	_cursor.draw.connect(_draw_cursor)
	hub.ui_root().add_child(_cursor)
	turn(_front() - _yaw, 0.0)
	hub._limits[0] = 5.0                                 # much closer than the booth's normal view
	_whole_view()
	hub.say("Click a piece to choose it, then paint")


func close() -> void:
	if not on:
		return
	if PaintArt.has_paint(_rec) and not _rec["art"].has("tones"):
		_tones()                                         # painted before orders counted free paint
		_dirty_look = true
	save()
	on = false
	_drag = false
	if is_instance_valid(_cursor):
		_cursor.queue_free()
	if is_instance_valid(canvas):
		canvas.queue_free()
	canvas = null
	_base_img = null
	hub.rig.enabled = true
	if int(_rec["art"].get("rev", 0)) == 0 and String(_rec["art"].get("base", "")) == "factory" and (_rec["art"].get("finish", {}) as Dictionary).is_empty():
		_rec.erase("art")                                # opened and closed without doing anything


func save() -> void:
	if canvas == null:
		return
	if canvas.version != _saved_at or canvas.busy() or _drag:
		var im := canvas.images()
		if canvas.version != _saved_at:
			if not PaintArt.store(_rec, im):
				hub.say("The paint could not be saved. Is the disk full?")
				return
			_saved_at = canvas.version
			_tones()
			_dirty_look = true
	if _dirty_look:
		_dirty_look = false
		hub.col.save()


## What the paint counts as when a customer or a sponsor asks for a colour.
func _tones() -> void:
	var fin: Dictionary = _rec["art"].get("finish", {})
	var tones := {}
	var by := canvas.main_colours()
	for part in by:
		if (by[part] as Color).a > 0.5:
			tones[part] = PaintShop.nearest(by[part], String(fin.get(part, "")) == "metal")
	_rec["art"]["tones"] = tones


func _look() -> void:
	PaintArt.apply(_model, _rec["art"], canvas.textures())


# ------------------------------------------------------------------ choosing a piece

func names() -> Array:
	return ModelView.parts(_model).map(func(n): return String((n as Node).name))


func choose(name: String) -> void:
	part = name
	_flash = 0.5 if name != "" else 0.0
	_line_from = Vector2.INF
	_show_solo()
	hub.say(("Painting: " + name.replace("_", " ")) if name != "" else "Click a piece to choose it, then paint")
	hub.refresh_panel()


func _show_solo() -> void:
	for mi in ModelView.parts(_model):
		(mi as Node3D).visible = not solo or part == "" or String((mi as Node).name) == part


## What is under a screen position: {part, at (part space), n, face, dist}. Hidden pieces do not count.
func ray(pos: Vector2) -> Dictionary:
	var cam := hub.rig.camera
	var o := cam.project_ray_origin(pos)
	var d := cam.project_ray_normal(pos)
	var best := {}
	var near := 1e18
	for mi in ModelView.parts(_model):
		var m := mi as MeshInstance3D
		if not m.visible:
			continue
		var inv := m.global_transform.affine_inverse()
		var lo := inv * o
		var ld := (inv.basis * d).normalized()
		if m.mesh.get_aabb().grow(0.01).intersects_ray(lo, ld) == null:
			continue
		var h: Dictionary = (_tri[String(m.name)] as TriangleMesh).intersect_ray(lo, ld)
		if h.is_empty():
			continue
		var dist := o.distance_to(m.global_transform * (h["position"] as Vector3))
		if dist < near:
			near = dist
			best = {"part": String(m.name), "at": h["position"], "face": int(h.get("face_index", -1)), "dist": dist, "node": m}
	return best


# ------------------------------------------------------------------ the brush

## Radius on the model, bench units: from a hair (about one texel) to a tenth of the model.
func radius() -> float:
	return _long * pow(10.0, lerpf(-3.05, -0.95, size))


func _px(dist: float) -> float:
	var vp := hub.get_viewport().get_visible_rect().size
	return radius() / maxf(dist * tan(deg_to_rad(hub.rig.camera.fov) * 0.5), 0.001) * vp.y * 0.5


## Paint along a screen path; the points between are found on the surface, so fast strokes stay whole.
func _stroke(from: Vector2, to: Vector2, dt: float) -> void:
	var gap := maxf(_px(float(_hit.get("dist", 30.0))) * 0.5, 3.0)
	var n := clampi(ceili(from.distance_to(to) / gap), 1, 240)
	var pts := []
	var node: MeshInstance3D
	for i in range(1, n + 1):
		var h := ray(from.lerp(to, float(i) / n))
		if String(h.get("part", "")) != part:
			_joined = false
			continue
		node = h["node"]
		var flat := canvas.plain_at(part, int(h["face"]))
		if flat >= 0:                                    # no picture there: that surface takes the colour as a whole
			canvas.touch_plain(part, flat, Color(ink, 0.0 if tool_id == "erase" else 1.0))
			_joined = false
			continue
		var at: Vector3 = h["at"]
		var join := _joined
		if join and not pts.is_empty() and Vector3(pts[-1].x, pts[-1].y, pts[-1].z).distance_to(at) > radius() * 6.0 + _long * 0.03:
			join = false                                 # over an edge to another level: no smear between them
		if pts.is_empty() and join:
			pts.append(Vector4(_prev.x, _prev.y, _prev.z, 0.0))
		pts.append(Vector4(at.x, at.y, at.z, 1.0 if join else 0.0))
		_prev = at
		_joined = true
		if pts.size() == PaintCanvas.MAX_PTS:
			_dab(node, pts, dt)
			pts = [Vector4(at.x, at.y, at.z, 0.0)]
	if not pts.is_empty() and node != null:
		_dab(node, pts, dt)

var _prev := Vector3.ZERO


func _dab(node: MeshInstance3D, pts: Array, dt: float) -> void:
	var s := absf(node.global_basis.get_scale().x)       # mirrored pieces (the wolf's right pod) have a negative scale
	var eye := node.global_transform.affine_inverse() * hub.rig.camera.global_position
	var c := ink
	c.a = 0.0 if tool_id == "erase" else 1.0
	var flow := 1.0 - exp(-dt * lerpf(1.5, 22.0, strength * strength))
	canvas.dab(part, pts, eye, radius() / s, 0.0 if tool_id == "air" else 0.8, flow, c)


func _press(pos: Vector2, shift: bool) -> void:
	if not canvas.ready_to_paint:
		return
	_hit = ray(pos)
	var on_part := String(_hit.get("part", ""))
	if on_part == "" and (part == "" or tool_id in ["pick", "fill"]):
		return
	if tool_id == "pick":
		_pick()
		return
	if tool_id == "fill":
		if on_part != part:
			choose(on_part)
		fill([part])
		return
	_other = on_part if on_part != part else ""
	_from = pos
	if part == "":
		return
	_drag = true
	_joined = false
	_idle = 0.0
	if tool_id == "air":
		AudioManager.get_or_create(hub.get_tree()).cue("spray", -12.0)
	if shift and _line_from != Vector2.INF:
		_stroke(_line_from, pos, 0.25)
	else:
		_stroke(pos, pos, 0.05)
	_last = pos


## A click on another piece chooses it. A drag that starts there (or beside the model) paints the chosen piece from its edge on.
var _other := ""
var _from := Vector2.ZERO


func _release() -> void:
	var other := _other
	_other = ""
	if other != "":
		_drag = false
		choose(other)
		return
	if not _drag:
		return
	_drag = false
	_line_from = _last
	if tool_id != "erase":
		_remember()
	canvas.commit_soon()


func fill(which: Array) -> void:
	canvas.fill(which, Color(ink, 1.0))
	_remember()
	_idle = 0.0
	AudioManager.get_or_create(hub.get_tree()).cue("spray", -8.0)


func strip(which: Array) -> void:
	canvas.fill(which, Color(0, 0, 0, 0))
	_idle = 0.0


## The last colours used stay at hand, on this model.
func _remember() -> void:
	var list: Array = (_rec["art"] as Dictionary).get("swatches", [])
	var h := ink.to_html(false)
	if list.has(h) or SWATCHES.has(h):
		return
	list.push_front(h)
	_rec["art"]["swatches"] = list.slice(0, 8)
	_dirty_look = true
	hub.refresh_panel.call_deferred()


## Take the colour under the pointer: the player's paint, or the kit's own where it is bare.
func _pick() -> void:
	var m := _hit["node"] as MeshInstance3D
	var uv := _uv(m.mesh, int(_hit["face"]), _hit["at"])
	if uv.x < 0.0:
		return
	var c := canvas.at(String(m.name), uv)
	var flat := canvas.plain_at(String(m.name), int(_hit["face"]))
	if flat >= 0:
		var own := String((canvas.plain.get(String(m.name), {}) as Dictionary).get(str(flat), ""))
		c = Color(own) if own != "" else Color(0, 0, 0, 0)
	if c.a < 0.98:
		if _base_img == null:
			_base_img = ModelView.albedo(String(_rec["kit"])).get_image()
			if _base_img.is_compressed():
				_base_img.decompress()
		var b := _base_img.get_pixelv(Vector2i((uv * Vector2(_base_img.get_size())).clamp(Vector2.ZERO, Vector2(_base_img.get_size()) - Vector2.ONE)))
		if String(_rec["art"].get("base", "")) == "primer":
			b = Color("90979f")
		c = b.lerp(Color(c, 1.0), c.a)
	ink = Color(c, 1.0)
	tool_id = "brush"
	hub.refresh_panel()


static func _uv(mesh: Mesh, face: int, at: Vector3) -> Vector2:
	if face < 0:
		return Vector2(-1, -1)
	for s in mesh.get_surface_count():
		var a := mesh.surface_get_arrays(s)
		var ix: PackedInt32Array = a[Mesh.ARRAY_INDEX]
		if face * 3 + 2 >= ix.size():
			face -= ix.size() / 3
			continue
		var v: PackedVector3Array = a[Mesh.ARRAY_VERTEX]
		var u: PackedVector2Array = a[Mesh.ARRAY_TEX_UV]
		var i := [ix[face * 3], ix[face * 3 + 1], ix[face * 3 + 2]]
		var w := Geometry3D.get_triangle_barycentric_coords(at, v[i[0]], v[i[1]], v[i[2]])
		return u[i[0]] * w.x + u[i[1]] * w.y + u[i[2]] * w.z
	return Vector2(-1, -1)


func undo() -> void:
	hub.say("Undone" if canvas.undo() else "Nothing to undo")
	_idle = 0.0


func redo() -> void:
	hub.say("Done again" if canvas.redo() else "Nothing to redo")
	_idle = 0.0


# ------------------------------------------------------------------ looking around

## Turns the model about its own middle; the camera's aim goes with it, so the spot being painted stays in the picture.
func turn(dx: float, dy: float) -> void:
	var was := _model.global_transform
	_yaw += dx
	_tilt = clampf(_tilt + dy, -1.55, 1.55)
	var cam_right := Vector3(cos(hub.rig.yaw), 0, -sin(hub.rig.yaw))
	var b := Basis(cam_right, _tilt) * Basis(Vector3.UP, _yaw)
	var lift := absf(sin(_tilt)) * _long * 0.5
	_model.transform = Transform3D(b, _home + Vector3(0, lift, 0) - b * _mid)
	hub.rig.target = _model.global_transform * (was.affine_inverse() * hub.rig.target)


func zoom(k: float) -> void:
	hub.rig.stop_flight()
	var before := hub.rig.distance
	hub.rig.distance = clampf(before * k, hub._limits[0] / Workbench.KIT_SCALE, hub._limits[1] / Workbench.KIT_SCALE)
	var h := ray(_mouse)
	if k < 1.0 and not h.is_empty():                     # closer to what the pointer is on
		var at: Vector3 = (h["node"] as Node3D).global_transform * (h["at"] as Vector3)
		hub.rig.target = hub.rig.target.lerp(at, (1.0 - hub.rig.distance / before) * 1.4)


func focus() -> void:
	for mi in ModelView.parts(_model):
		if String((mi as Node).name) == part:
			var a := (mi as MeshInstance3D).get_aabb()
			hub.rig.focus((mi as Node3D).global_transform * a.get_center(), maxf(a.size.length() * 0.95, 4.0))


## The humanoids are modelled facing the wall: they are turned round to be painted.
func _front() -> float:
	return PI + ModelView.cabinet_yaw(String(_rec["kit"]))


func home_view() -> void:
	turn(_front() - _yaw, -_tilt)
	_whole_view()


## The whole model fills the picture beside the panel.
func _whole_view() -> void:
	hub.rig.go(_model.get_parent_node_3d().global_transform * _home, _long * 1.15, PI, 0.2)


func handle(event: InputEvent) -> bool:
	if not on or canvas == null:
		return false
	if event is InputEventKey and event.pressed:
		var f := hub.get_viewport().gui_get_focus_owner()
		if f is LineEdit or f is TextEdit:
			return false
		match event.keycode:
			KEY_BRACKETLEFT: _resize(-0.03)
			KEY_BRACKETRIGHT: _resize(0.03)
			KEY_Z:
				if event.shift_pressed:
					redo()
				else:
					undo()
			KEY_Y: redo()
			_:
				if event.echo or not KEYS.has(event.keycode):
					return false
				tool_id = KEYS[event.keycode]
				hub.refresh_panel()
		return true
	if event is InputEventMouseMotion:
		_mouse = event.position
		if _other != "" and _from.distance_to(_mouse) > 6.0:
			_other = ""                                      # a drag, not a click
		if (event.button_mask & MOUSE_BUTTON_MASK_RIGHT) != 0 and not hub.over_panel(event.position):
			turn(event.relative.x * 0.008, -event.relative.y * 0.008)
			return true
		if (event.button_mask & MOUSE_BUTTON_MASK_MIDDLE) != 0:
			var b := hub.rig.camera.global_basis
			var wpp := 2.0 * hub.rig.distance * tan(deg_to_rad(hub.rig.camera.fov) * 0.5) / hub.get_viewport().get_visible_rect().size.y
			hub.rig.target += (b.y * event.relative.y - b.x * event.relative.x) * wpp
			return true
		return _drag
	if event is InputEventMouseButton:
		_mouse = event.position
		if event.button_index == MOUSE_BUTTON_LEFT and not event.pressed and (_drag or _other != ""):
			_release()
			return true
		if hub.over_panel(event.position):
			return false
		match event.button_index:
			MOUSE_BUTTON_LEFT:
				if event.pressed:
					_press(event.position, event.shift_pressed)
				return true
			MOUSE_BUTTON_WHEEL_UP, MOUSE_BUTTON_WHEEL_DOWN:
				if event.pressed:
					var up: bool = event.button_index == MOUSE_BUTTON_WHEEL_UP
					if event.ctrl_pressed:
						_resize(0.03 if up else -0.03)
					else:
						zoom(0.88 if up else 1.0 / 0.88)
				return true
			MOUSE_BUTTON_RIGHT, MOUSE_BUTTON_MIDDLE:
				if event.pressed:
					hub.rig.stop_flight()
				return true
	return false


var _size_slider: HSlider


func _resize(by: float) -> void:
	size = clampf(size + by, 0.0, 1.0)
	if is_instance_valid(_size_slider):
		_size_slider.set_value_no_signal(size)


func process(dt: float) -> void:
	hub.rig.enabled = false                              # the booth owns the mouse
	if canvas == null:
		return
	if _drag:
		if not Input.is_mouse_button_pressed(MOUSE_BUTTON_LEFT) and DisplayServer.get_name() != "headless" and not driven:
			_release()                                   # let go outside the window
		elif _mouse != _last or tool_id == "air":
			_hit = ray(_mouse)
			_stroke(_last, _mouse, minf(dt, 0.05))
			_last = _mouse
	else:
		_hit = ray(_mouse) if not hub.over_panel(_mouse) else {}
		if canvas.version != _saved_at or _dirty_look:
			_idle += dt
			if _idle > 6.0:                              # a pause: keep the work
				_idle = 0.0
				save()
	_under = String(_hit.get("part", ""))
	if _flash > 0.0:
		_flash = maxf(_flash - dt, 0.0)
		ModelView.set_param(_model, "picked", 0.0)
		ModelView.set_param(_model, "picked", sin(_flash / 0.5 * PI) * 1.4, part)
	if is_instance_valid(_undo_btn):
		_undo_btn.disabled = canvas.history.is_empty() and not canvas.busy()
		_redo_btn.disabled = canvas.ahead.is_empty()
	_cursor.queue_redraw()

var driven := false                      # tests and films press without a real mouse button


func _draw_cursor() -> void:
	if hub.over_panel(_mouse) or _under == "" or canvas == null:
		return
	var other := _under != part
	if other or tool_id in ["fill", "pick"]:
		var text := _under.replace("_", " ") if other or tool_id == "fill" else "Pick this colour"
		_cursor.draw_circle(_mouse, 4.0, Color(ink, 1.0) if not other else Color.WHITE)
		var f := _cursor.get_theme_default_font()
		_cursor.draw_string_outline(f, _mouse + Vector2(14, -10), text, HORIZONTAL_ALIGNMENT_LEFT, -1, 14, 5, Color.BLACK)
		_cursor.draw_string(f, _mouse + Vector2(14, -10), text, HORIZONTAL_ALIGNMENT_LEFT, -1, 14)
		return
	var r := maxf(_px(float(_hit["dist"])), 1.5)
	_cursor.draw_arc(_mouse, r, 0, TAU, 64, Color.BLACK, 3.0, true)
	_cursor.draw_arc(_mouse, r, 0, TAU, 64, Color.WHITE if tool_id != "erase" else Color(1.0, 0.75, 0.75), 1.5, true)


# ------------------------------------------------------------------ the side panel

func panel(box: VBoxContainer) -> void:
	var art: Dictionary = _rec["art"]
	StationHub.label(box, "%s - free paint" % hub.col.label(_rec))
	var pick := OptionButton.new()
	pick.focus_mode = Control.FOCUS_NONE
	pick.add_item("Click a piece, or choose it here")
	var all := names()
	for n in all:
		pick.add_item(String(n).replace("_", " "))
	pick.selected = all.find(part) + 1
	pick.item_selected.connect(func(i): choose(all[i - 1] if i > 0 else ""))
	box.add_child(pick)
	var r0 := StationHub.row(box)
	StationHub.button(r0, "Show all pieces" if solo else "Only this piece", func():
		solo = not solo
		_show_solo()
		hub.refresh_panel(), part != "")
	StationHub.button(r0, "Go closer", focus, part != "")
	StationHub.button(r0, "Home view", home_view)
	box.add_child(HSeparator.new())
	var r1 := StationHub.row(box)
	for t in TOOLS:
		var b := StationHub.button(r1, t[1], func():
			tool_id = t[0]
			hub.refresh_panel())
		b.toggle_mode = true
		b.set_pressed_no_signal(tool_id == t[0])
		if tool_id == t[0]:
			b.modulate = Color(0.55, 1.0, 0.88)
	_size_slider = StationHub.slider(box, "Brush size", size, 0.0, 1.0, func(v): size = v)
	if tool_id == "air":
		StationHub.slider(box, "Paint flow", strength, 0.0, 1.0, func(v): strength = v)
	var r2 := StationHub.row(box)
	_undo_btn = StationHub.button(r2, "Undo", undo)
	_redo_btn = StationHub.button(r2, "Redo", redo)
	box.add_child(HSeparator.new())
	_picker = ColorPicker.new()
	_picker.color = ink
	_picker.edit_alpha = false
	_picker.can_add_swatches = false
	_picker.presets_visible = false
	_picker.sampler_visible = false
	_picker.color_modes_visible = false
	_picker.sliders_visible = false
	_picker.hex_visible = false
	_picker.picker_shape = ColorPicker.SHAPE_HSV_RECTANGLE
	_picker.add_theme_constant_override("sv_width", 200)
	_picker.add_theme_constant_override("sv_height", 140)
	_picker.add_theme_constant_override("h_width", 26)
	_picker.color_changed.connect(func(c): ink = Color(c, 1.0))
	box.add_child(_picker)
	var grid := GridContainer.new()
	grid.columns = 8
	box.add_child(grid)
	var metallic := hub.col.paints.filter(func(id): return PaintShop.PAINTS.has(id) and float(PaintShop.PAINTS[id][2]) > 0.0)
	for h in (art.get("swatches", []) as Array) + SWATCHES + metallic.map(func(id): return PaintShop.colour(id).to_html(false)):
		var c := Color(String(h))
		var sw := Button.new()
		sw.focus_mode = Control.FOCUS_NONE
		var like := PaintShop.nearest(c)
		sw.tooltip_text = "Counts as %s in orders" % PaintShop.PAINTS[like][0] if like != "" else ""
		sw.custom_minimum_size = Vector2(28, 28)
		for st in ["normal", "hover", "pressed", "hover_pressed"]:
			sw.add_theme_stylebox_override(st, UiStyle.box(c, 4, 0, Color(0.78, 0.84, 0.92) if st != "normal" else Color(0.3, 0.34, 0.4), 2))
		sw.pressed.connect(func():
			ink = c
			_picker.color = c
			if tool_id in ["erase", "pick"]:
				tool_id = "brush"
				hub.refresh_panel())
		grid.add_child(sw)
	var r3 := StationHub.row(box)
	StationHub.button(r3, "Fill whole model", func(): fill(names()))
	StationHub.button(r3, "Strip this piece", func(): strip([part]), part != "")
	StationHub.button(r3, "Strip everything", func(): strip(names()))
	box.add_child(HSeparator.new())
	StationHub.label(box, "Finish of this piece" if part != "" else "Finish of the whole model", true)
	var fin: Dictionary = art.get("finish", {})
	var metals := PaintShop.has_metallic(hub.col) or Profile.sandbox()
	var now := String(fin.get(part if part != "" else all[0], ""))
	_choices(box, [["matte", "Matte"], ["", "Satin"], ["gloss", "Gloss"], ["metal", "Metal"]], now, func(id):
		for n in ([part] if part != "" else all):
			if id == "":
				fin.erase(n)
			else:
				fin[n] = id
		art["finish"] = fin, "" if metals else "metal")
	if not metals:
		StationHub.label(box, "Metal finish: buy any metallic paint at HobbySupply on the computer.", true)
	StationHub.label(box, "Under the paint", true)
	_choices(box, [["factory", "Factory colours"], ["primer", "Grey primer"]], String(art.get("base", "factory")), func(id): art["base"] = id)
	StationHub.label(box, HINT, true)
	var done := StationHub.button(box, "Done", func():
		_host.leave_free())
	done.theme_type_variation = "Primary"
	done.custom_minimum_size = Vector2(0, 40)
	StationHub.label(box, "Your paint is saved by itself.", true)


func _choices(box: Control, list: Array, now: String, cb: Callable, locked := "") -> void:
	var r := StationHub.row(box)
	for c in list:
		var b := StationHub.button(r, c[1], func():
			cb.call(c[0])
			if _rec["art"].has("tones"):
				_tones()                                 # metal or not decides which shop paint it counts as
			_dirty_look = true
			_look()
			hub.refresh_panel())
		b.disabled = c[0] == locked and locked != ""
		if c[0] == now:
			b.modulate = Color(0.55, 1.0, 0.88)
