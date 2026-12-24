class_name StationPaintStudio
extends Station
## The painting station of the "Paint It Myself" workflow. The tray of finished modules arrives from the workbench; one module at
## a time stands on the circular platform of the real spray booth, where it is airbrushed with the original textured finish
## showing through the mask (PaintCoat). StationPaint delegates to this class while the build is in its "paint" stage.
##
## Spraying works on a "pick map": a second camera, identical to the booth camera, renders the module in a private world with
## every visible texel encoded as a colour. Reading it back tells which texel is under every pixel, so the brush only ever paints
## what the player can actually see (no leaking to the far side, no painting through the model).

const CENTRE := Vector3(-285.0, 0.0, 52.0)       # same as StationPaint (room cm)
const PICK_MAX_W := 1280.0
const HOME_YAW := 0.38
const HOME_TILT := 0.0
const START_YAW := 2.8
const START_TILT := 0.16

var cur := ""                                    # module on the platform
var active := 0                                  # bottle in use
var guide := false
var radius := 70                                 # screen pixels
var yaw := START_YAW
var tilt := START_TILT
var status := ""

var _stand: Node3D
var _unit: Node3D
var _tray_top := 3.0                             # cm above the floor
var _hood_top := 60.0
var _tray_d := 40.0
var _ring_d := 0.0
var _tray_c := Vector2(CENTRE.x, CENTRE.z)         # centre of the platform, room cm
var _debug := OS.has_environment("MKP_PAINT_DEBUG")
var _unit_mat: ShaderMaterial
var _rough := 0.49
var _metal := 0.0
var _bounds := AABB()
var _mag := 1.0
var _pick: SubViewport
var _twin: Node3D
var _pick_cam: Camera3D
var _holder: Node
var _lookup := PackedInt32Array()
var _lw := 0
var _lh := 0
var _ps := 1.0
var _dirty := true
var _pose_frame := -1
var _pending: Array = []
var _drag := false
var _mouse := Vector2(400, 300)
var _last_sp := Vector2(400, 300)
var _touch := false
var _decode := 0                                 # 0 raw, 1 sRGB -> linear, 2 linear -> sRGB (calibrated on the first map)
var _calibrated := false
var _thumbs := {}                                # module -> SubViewport
var _thumb_mats := {}
var _blank: ImageTexture
var _cursor: Control
var _save_t := 0.0
var _buttons: Array = []
var _meter: Label
var _hint: Label
var _stat: Label
var _cards := {}
var _return_btn: Button
var _guide_btn: Button
var _awaiting := false
var _req_frame := 0
const DONE_SECONDS := 1.6                        # how long a finished part rests under its "completed" message
var _done_t := -1.0                              # >= 0 while a finished part is being put down
var _done_from := Vector2.ZERO
var _banner: Control
var _all_done: Control


var _find_for := ""                  # the module and colour "find" is looking for, and the views it has shown
var _find_tried := {}


func title() -> String:
	return "Painting station"


func view() -> Array:
	return [Vector3(_tray_c.x, _tray_top + 9.0, _tray_c.y), 34.0, PI, 0.42, 22.0, 120.0]


func panel_width() -> float:
	return 320.0


func _st() -> PaintStudio:
	return hub.wf.studio


func active_now() -> bool:
	return hub != null and hub.wf != null and hub.wf.studio != null and hub.wf.studio.stage == "paint"


# ------------------------------------------------------------------ entering and leaving

func enter(_arg: Variant) -> void:
	_measure_booth()
	if _holder == null:
		_holder = Node.new()
		_holder.name = "PaintStudio"
		hub.add_child(_holder)
	_make_blank()
	_read_surface()
	_build_pick()
	_make_cursor()
	if cur == "" or not _st().module_names().has(cur):
		cur = _first_open()
	_load_module(cur)
	_refresh_thumbs()
	if _st().all_finished():
		_show_all_done()


func exit() -> void:
	_clear_done()
	if _st() != null:
		_st().selected = cur
	_save_now()
	_free_unit()
	if is_instance_valid(_cursor):
		_cursor.queue_free()
	_cursor = null
	for n in _thumbs:
		if is_instance_valid(_thumbs[n]):
			_thumbs[n].queue_free()
	_thumbs.clear()
	_thumb_mats.clear()
	if is_instance_valid(_pick):
		_pick.queue_free()
	_pick = null
	_drag = false
	_pending.clear()
	hub.rig.enabled = true


func _first_open() -> String:
	var st := _st()
	if st.selected != "" and st.module_names().has(st.selected) and not st.module_finished(st.selected):
		return st.selected
	for n in st.module_names():
		if not st.module_finished(n):
			return n
	return st.module_names()[0]


func _measure_booth() -> void:
	var booth := hub.room.placed.get("spray_booth") as Node3D
	var k := Workbench.KIT_SCALE
	if booth == null:
		return
	var tray := booth.find_child("Tray", true, false) as MeshInstance3D
	var whole := AABB()
	var first := true
	for m in booth.find_children("*", "MeshInstance3D", true, false):
		var a: AABB = (m as MeshInstance3D).global_transform * (m as MeshInstance3D).get_aabb()
		whole = a if first else whole.merge(a)
		first = false
	if tray != null:
		var t: AABB = tray.global_transform * tray.get_aabb()
		_tray_top = clampf(t.end.y * k, 0.5, 14.0)           # derived from the imported Tray node
		_tray_d = minf(t.size.x, t.size.z) * k
		_tray_c = Vector2(t.get_center().x, t.get_center().z) * k
		# the circular platform is the smallest roughly square surface of the tray mesh: centre the module over it
		if tray.mesh != null and tray.mesh.get_surface_count() > 1:
			var best := INF
			for i in tray.mesh.get_surface_count():
				var v = tray.mesh.surface_get_arrays(i)[Mesh.ARRAY_VERTEX]
				if not (v is PackedVector3Array) or (v as PackedVector3Array).is_empty():
					continue
				var lo := Vector3(INF, INF, INF)
				var hi := Vector3(-INF, -INF, -INF)
				for p in (v as PackedVector3Array):
					lo = lo.min(p)
					hi = hi.max(p)
				var sz := hi - lo
				if sz.x > 5.0 and sz.z > 5.0 and absf(sz.x - sz.z) < 0.15 * maxf(sz.x, sz.z) and sz.x * sz.z < best and sz.x < 0.85 * (t.size.x / maxf(absf(tray.global_transform.basis.x.x), 0.001)):
					best = sz.x * sz.z
					var gc: Vector3 = tray.global_transform * ((lo + hi) * 0.5)
					_tray_c = Vector2(gc.x, gc.z) * k
					_ring_d = sz.x * absf(tray.global_transform.basis.x.length()) * k
	if not first:
		_hood_top = whole.end.y * k


## The original finish's roughness / metalness, so the coat looks like the final surface.
func _read_surface() -> void:
	for k in hub.kit.parts:
		var mat := ((hub.kit.parts[k] as MeshInstance3D).mesh as Mesh).surface_get_material(0)
		if mat is BaseMaterial3D:
			_rough = (mat as BaseMaterial3D).roughness
			_metal = (mat as BaseMaterial3D).metallic
		break


func _make_blank() -> void:
	if _blank == null:
		var im := Image.create(PaintData.SIZE, PaintData.SIZE, false, Image.FORMAT_RG8)
		_blank = ImageTexture.create_from_image(im)


func _make_cursor() -> void:
	_cursor = Control.new()
	_cursor.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_cursor.set_anchors_preset(Control.PRESET_FULL_RECT)
	_cursor.draw.connect(_draw_cursor)
	hub.ui_root().add_child(_cursor)


func _draw_cursor() -> void:
	if not is_instance_valid(_cursor) or cur == "" or hub.over_panel(_mouse) or _done_t >= 0.0 or is_instance_valid(_all_done):
		return
	_cursor.draw_arc(_mouse, radius, 0, TAU, 72, Color.BLACK, 4.0, true)
	_cursor.draw_arc(_mouse, radius, 0, TAU, 72, Color.WHITE, 2.0, true)
	var c := Color.WHITE if _touch else Color(String(_st().data.colors[active]))
	_cursor.draw_circle(_mouse, 5.0, c)


# ------------------------------------------------------------------ the module on the platform

func _free_unit() -> void:
	if is_instance_valid(_stand):
		_stand.free()
	_stand = null
	_unit = null
	if is_instance_valid(_twin):
		_twin.free()
	_twin = null


func _build_pick() -> void:
	if is_instance_valid(_pick):
		_pick.queue_free()
	_pick = SubViewport.new()
	_pick.own_world_3d = true
	_pick.world_3d = World3D.new()
	var env := Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = Color.BLACK
	_pick.world_3d.environment = env
	_pick.transparent_bg = false
	_pick.msaa_3d = Viewport.MSAA_DISABLED
	_pick.screen_space_aa = Viewport.SCREEN_SPACE_AA_DISABLED
	_pick.render_target_update_mode = SubViewport.UPDATE_DISABLED
	_pick_cam = Camera3D.new()
	_pick.add_child(_pick_cam)
	_resize_pick()
	_holder.add_child(_pick)


func _resize_pick() -> void:
	var vp := hub.get_viewport().get_visible_rect().size
	_ps = minf(1.0, PICK_MAX_W / maxf(vp.x, 1.0))
	_pick.size = Vector2i(maxi(64, int(vp.x * _ps)), maxi(64, int(vp.y * _ps)))
	_lw = _pick.size.x
	_lh = _pick.size.y
	_dirty = true


func _load_module(name: String) -> void:
	_free_unit()
	cur = name
	var st := _st()
	if name == "" or st.data == null:
		return
	var coat := st.coat(name)
	_stand = Node3D.new()
	_stand.name = "StudioStand"
	hub.room.add_child(_stand)
	_stand.scale = Vector3.ONE * Workbench.KIT_SCALE
	_stand.position = Vector3(_tray_c.x, _tray_top, _tray_c.y)
	_unit = Node3D.new()
	_stand.add_child(_unit)
	_unit_mat = _make_mat(coat.texture(), st.module_finished(name))
	var pm := ShaderMaterial.new()
	pm.shader = load("res://assets/shaders/paint_pick.gdshader")
	_twin = Node3D.new()
	_pick.add_child(_twin)
	_bounds = AABB()
	var first := true
	var plain: Dictionary = st.data.info.get("plain", {})
	for k in st.parts_of(name):
		var src := hub.kit.parts[k] as MeshInstance3D
		var xf: Transform3D = hub.kit.targets[k]
		var a := MeshInstance3D.new()
		a.mesh = src.mesh
		a.transform = xf
		a.material_override = _plain_mat(String(plain[k])) if plain.has(k) else _unit_mat
		_unit.add_child(a)
		var b := MeshInstance3D.new()
		b.mesh = src.mesh
		b.transform = xf
		b.material_override = _occluder() if plain.has(k) else pm
		_twin.add_child(b)
		var box: AABB = xf * src.get_aabb()
		_bounds = box if first else _bounds.merge(box)
		first = false
	# fit: no orientation of the module may leave the platform or touch the hood
	var room_h := maxf(_hood_top - _tray_top, 10.0)
	var target := minf(maxf(_ring_d * 1.15, _tray_d * 0.62), room_h * 0.72)
	_mag = clampf(target / maxf(_bounds.size.length() * Workbench.KIT_SCALE, 0.001), 0.25, 4.0)
	active = _first_color(coat)
	guide = false
	yaw = START_YAW
	tilt = START_TILT
	status = ""
	_pose()
	_update_ui()


## Structural parts that have no texture of the kit's own (generated internals) are not painted: they keep one plain colour.
func _plain_mat(hex: String) -> Material:
	var m := StandardMaterial3D.new()
	m.albedo_color = Color(hex)
	m.roughness = 0.6
	m.cull_mode = BaseMaterial3D.CULL_DISABLED
	return m


func _occluder() -> Material:
	var m := ShaderMaterial.new()
	m.shader = Shader.new()
	m.shader.code = "shader_type spatial;\nrender_mode unshaded, cull_disabled;\nvoid fragment() { ALBEDO = vec3(0.0); }\n"
	return m


func _make_mat(tex: Texture2D, finished: bool) -> ShaderMaterial:
	var m := ShaderMaterial.new()
	m.shader = load("res://assets/shaders/paint_coat.gdshader")
	m.set_shader_parameter("art", load("res://assets/kits/%s/%s_albedo.png" % [_st().kit_id, _st().kit_id]))
	m.set_shader_parameter("coat", tex)
	m.set_shader_parameter("finished", finished)
	m.set_shader_parameter("rough", _rough)
	m.set_shader_parameter("metal", _metal)
	return m


func _first_color(coat: PaintCoat) -> int:
	for j in coat.required():
		if not coat.complete[j]:
			return j
	var r := coat.required()
	return r[0] if not r.is_empty() else 0


## Turn / tilt the module on the platform: bounds-centre pivot, resting on the tray, centred over the circle.
func _pose() -> void:
	if _unit == null:
		return
	var b := Basis(Vector3.UP, PI) * Basis(Vector3.RIGHT, tilt) * Basis(Vector3.UP, yaw)
	b = b.scaled(Vector3.ONE * _mag)
	var c := _bounds.get_center()
	var low := INF
	for i in 8:
		var p := b * (_bounds.get_endpoint(i) - c)
		low = minf(low, p.y)
	var origin := Vector3(0.0, -low + 0.05, 0.0)         # stand units: lowest point just above the tray
	_unit.transform = Transform3D(b, origin - b * c)
	_mark_dirty()


func _mark_dirty() -> void:
	_dirty = true
	_pose_frame = Engine.get_frames_drawn()


func _sync_pick_camera() -> void:
	var cam := hub.rig.camera
	_pick_cam.global_transform = Transform3D(cam.global_basis, cam.global_position)
	_pick_cam.fov = cam.fov
	_pick_cam.near = cam.near
	_pick_cam.far = cam.far
	_pick_cam.h_offset = cam.h_offset
	_pick_cam.v_offset = cam.v_offset
	_pick_cam.keep_aspect = cam.keep_aspect
	_pick_cam.current = true
	_twin.transform = _unit.global_transform if _unit.is_inside_tree() else Transform3D.IDENTITY


# ------------------------------------------------------------------ the pick map

func _request_pick() -> void:
	if _pick == null or _unit == null:
		return
	if _pick.size != Vector2i(maxi(64, int(hub.get_viewport().get_visible_rect().size.x * _ps)), maxi(64, int(hub.get_viewport().get_visible_rect().size.y * _ps))):
		_resize_pick()
	_sync_pick_camera()
	_pick.render_target_update_mode = SubViewport.UPDATE_ONCE


func _grab() -> void:
	var t0 := Time.get_ticks_msec()
	var img := _pick.get_texture().get_image()
	img.convert(Image.FORMAT_RGB8)
	var raw := img.get_data()
	var n := _lw * _lh
	if raw.size() < n * 3:
		return
	if not _calibrated:
		_calibrate(raw, n)
	_lookup.resize(n)
	_lookup.fill(-1)
	var ln := _table()
	for i in n:
		var b: int = ln[raw[i * 3 + 2]]
		if b < 25:
			continue
		var t := roundi((b - 40) / 45.0)
		var u: int = ln[raw[i * 3]] + 256 * (t & 1)
		var v: int = ln[raw[i * 3 + 1]] + 256 * ((t >> 1) & 1)
		_lookup[i] = v * PaintData.SIZE + u
	_dirty = _pose_frame > _req_frame
	if _debug:
		var valid := 0
		for v in _lookup:
			if v >= 0:
				valid += 1
		print("pick map ", _lw, "x", _lh, " valid pixels ", valid, " decode ", _decode, " ms ", Time.get_ticks_msec() - t0)


func _table() -> PackedByteArray:
	var t := PackedByteArray()
	t.resize(256)
	for i in 256:
		var f := i / 255.0
		match _decode:
			1: t[i] = clampi(roundi(pow(f, 2.2) * 255.0), 0, 255)
			2: t[i] = clampi(roundi(pow(f, 1.0 / 2.2) * 255.0), 0, 255)
			_: t[i] = i
	return t


## The encoded blue channel is 40 / 85 / 130 / 175 (quadrants of the texture). If the renderer changed the colours, pick the
## decoding that puts the most pixels back on those four values.
func _calibrate(raw: PackedByteArray, n: int) -> void:
	var best := 0
	var best_hits := -1
	for mode in 3:
		_decode = mode
		var t := _table()
		var hits := 0
		var seen := 0
		for i in range(0, n, 7):
			var b: int = t[raw[i * 3 + 2]]
			if b < 25:
				continue
			seen += 1
			if absi(b - 40) <= 3 or absi(b - 85) <= 3 or absi(b - 130) <= 3 or absi(b - 175) <= 3:
				hits += 1
		if hits > best_hits:
			best_hits = hits
			best = mode
	_decode = best
	_calibrated = true


func _texel_at(p: Vector2) -> int:
	var x := int(p.x * _ps)
	var y := int(p.y * _ps)
	if _dirty or x < 0 or y < 0 or x >= _lw or y >= _lh or _lookup.size() < _lw * _lh:
		return -1
	return _lookup[y * _lw + x]


# ------------------------------------------------------------------ painting

func _coat() -> PaintCoat:
	return _st().coat(cur)


func _spray(p: Vector2, force: int, all: bool) -> void:
	if _dirty or cur == "":
		return
	var coat := _coat()
	var was_done := coat.is_finished()
	var r := maxi(4, int(radius * _ps))
	if coat.spray(_lookup, _lw, _lh, p * _ps, r, force, active, all):
		_after_change(was_done)


func _after_change(was_done: bool) -> void:
	var coat := _coat()
	if coat.is_finished() and not was_done:
		_unit_mat.set_shader_parameter("finished", true)
		status = "%s is fully painted" % cur
		var sm: StreamManager = hub.main.stream
		var req := coat.required()
		if sm != null and not req.is_empty():
			sm.on_paint(cur, cur, String(_st().data.names[active]).to_lower() + " paint", req.size())
		_update_thumb(cur)
		_rebuild_later()
		_part_completed()
	_update_ui()
	_save_t = 1.5


func _rebuild_later() -> void:
	hub.refresh_panel()


# ------------------------------------------------------------------ a finished part moves the work on by itself

func _part_completed() -> void:
	_drag = false
	_pending.clear()
	_done_t = 0.0
	_done_from = Vector2(yaw, tilt)
	if is_instance_valid(_banner):
		_banner.free()
	_banner = CenterContainer.new()
	_banner.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_banner.set_anchors_preset(Control.PRESET_TOP_WIDE)
	_banner.offset_top = 90.0
	_banner.offset_right = -panel_width()
	var card := PanelContainer.new()
	card.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_banner.add_child(card)
	var l := Label.new()
	l.text = "%s completed!" % cur
	l.add_theme_font_size_override("font_size", 26)
	l.add_theme_color_override("font_color", Color(0.55, 1.0, 0.88))
	card.add_child(l)
	hub.ui_root().add_child(_banner)
	if is_instance_valid(_cursor):
		_cursor.queue_redraw()


func _tick_done(dt: float) -> void:
	_done_t += dt
	var k := smoothstep(0.0, 1.0, clampf(_done_t / 0.6, 0.0, 1.0))
	yaw = lerp_angle(_done_from.x, HOME_YAW, k)
	tilt = lerpf(_done_from.y, HOME_TILT, k)
	_pose()
	if _done_t < DONE_SECONDS:
		return
	_clear_done()
	_save_now()
	if _st().all_finished():
		_show_all_done()
	else:
		select_module(_next_open())


func _next_open() -> String:
	var names := _st().module_names()
	var from := names.find(cur)
	for i in range(1, names.size() + 1):
		var n: String = names[(from + i) % names.size()]
		if not _st().module_finished(n):
			return n
	return cur


func _show_all_done() -> void:
	if is_instance_valid(_all_done):
		return
	_drag = false
	_all_done = ColorRect.new()
	(_all_done as ColorRect).color = Color(0, 0, 0, 0.45)
	_all_done.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var centre := CenterContainer.new()
	centre.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_all_done.add_child(centre)
	var card := PanelContainer.new()
	centre.add_child(card)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 12)
	card.add_child(v)
	var l := Label.new()
	l.text = "All parts painted!\nGoing back to the bench to finish assembly."
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	v.add_child(l)
	var ok := Button.new()
	ok.name = "AllPaintedOk"
	ok.text = "OK"
	ok.custom_minimum_size = Vector2(160, 40)
	ok.focus_mode = Control.FOCUS_NONE
	ok.pressed.connect(func(): _return.call_deferred())
	v.add_child(ok)
	hub.ui_root().add_child(_all_done)


func _clear_done() -> void:
	_done_t = -1.0
	for n in [_banner, _all_done]:
		if is_instance_valid(n):
			n.queue_free()
	_banner = null
	_all_done = null


func choose(j: int) -> void:
	if cur == "" or _coat().total[j] == 0:
		return
	active = j
	_update_ui()


func toggle_guide() -> void:
	guide = not guide
	_update_ui()


func undo() -> void:
	if cur == "":
		return
	var coat := _coat()
	var was := coat.is_finished()
	if coat.undo():
		if was:
			_unit_mat.set_shader_parameter("finished", false)
			hub.refresh_panel()
		_update_thumb(cur)
		_update_ui()
		_save_t = 0.5


func reset_colour() -> void:
	if cur == "":
		return
	var coat := _coat()
	var was := coat.is_finished()
	coat.reset_color(active)
	if was and not coat.is_finished():
		_unit_mat.set_shader_parameter("finished", false)
		hub.refresh_panel()
	_update_thumb(cur)
	_update_ui()
	_save_t = 0.5


func home_view() -> void:
	yaw = HOME_YAW
	tilt = HOME_TILT
	_pose()


## F: turn the module to the angle that shows the most unpainted area of the bottle in use.
func find_area() -> void:
	if cur == "" or _drag:
		return
	var coat := _coat()
	if coat.is_finished():
		return
	if coat.complete[active]:
		for j in coat.required():
			if not coat.complete[j]:
				active = j
				break
	# every press shows another view: a view can keep a few spots the spray does not reach from there
	var what := "%s %d" % [cur, active]
	if what != _find_for:
		_find_for = what
		_find_tried = {}
	var idx := coat.best_angle(active, _find_tried)
	if idx < 0 and not _find_tried.is_empty():
		_find_tried = {}
		idx = coat.best_angle(active)
	if idx < 0:
		status = "Nothing left to find for this colour"
		_update_ui()
		return
	_find_tried[idx] = true
	var pose := PaintData.angle_pose(idx)
	yaw = pose.x
	tilt = pose.y
	guide = true
	_pose()
	_update_ui()


func select_module(name: String) -> void:
	if name == cur or not _st().module_names().has(name):
		return
	if _done_t >= 0.0:
		_clear_done()                                 # the player picked for themselves
	if cur != "":
		_save_now()
		_update_thumb(cur)
	_load_module(name)
	_st().selected = name
	hub.refresh_panel()


# ------------------------------------------------------------------ input

## Mouse and keys while the booth is open (called by the hub before the UI sees them). Returns true when used.
func handle(event: InputEvent) -> bool:
	if cur == "" or _unit == null or is_instance_valid(_all_done):
		return false
	if _done_t >= 0.0:                                # the part is being put down: nothing sprays or turns it
		return event is InputEventMouseButton and not hub.over_panel((event as InputEventMouseButton).position)
	if event is InputEventKey and event.pressed and not event.echo:
		var f := hub.get_viewport().gui_get_focus_owner()
		if f is LineEdit or f is TextEdit:
			return false
		if event.keycode >= KEY_1 and event.keycode <= KEY_6:
			choose(event.keycode - KEY_1)
			return true
		match event.keycode:
			KEY_F:
				find_area()
				return true
			KEY_H:
				toggle_guide()
				return true
			KEY_Z:
				undo()
				return true
		return false
	if event is InputEventMouseMotion:
		_mouse = event.position
		_touch = Input.is_key_pressed(KEY_SHIFT)
		if is_instance_valid(_cursor):
			_cursor.queue_redraw()
		if (event.button_mask & MOUSE_BUTTON_MASK_RIGHT) != 0 and not hub.over_panel(event.position):
			yaw += event.relative.x * 0.009
			tilt = clampf(tilt + event.relative.y * 0.009, -1.4, 1.4)
			_pose()
			return true
		return false
	if event is InputEventMouseButton:
		_mouse = event.position
		if hub.over_panel(event.position):
			if not event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
				_end_stroke()
			return false
		if event.button_index == MOUSE_BUTTON_LEFT:
			if event.pressed:
				_begin_stroke(event.shift_pressed)
			else:
				_end_stroke()
			return true
		if event.button_index == MOUSE_BUTTON_RIGHT:
			if not event.pressed:
				_mark_dirty()
			return true
		if not event.pressed:
			return false
		if event.button_index == MOUSE_BUTTON_MIDDLE:
			var k := _texel_at(event.position)
			if k >= 0:
				choose(_st().data.labels[k])
			return true
		if event.button_index == MOUSE_BUTTON_WHEEL_UP or event.button_index == MOUSE_BUTTON_WHEEL_DOWN:
			radius = clampi(radius + (5 if event.button_index == MOUSE_BUTTON_WHEEL_UP else -5), 10, 145)
			_update_ui()
			if is_instance_valid(_cursor):
				_cursor.queue_redraw()
			return true
	return false


func _begin_stroke(all: bool) -> void:
	_drag = true
	_last_sp = _mouse
	AudioManager.get_or_create(hub.get_tree()).cue("spray", -10.0)
	_coat().snapshot()
	if _dirty:
		_pending = [_mouse, all, active]               # clicks are queued while the pick map refreshes
	else:
		_spray(_mouse, 255, all)


func _end_stroke() -> void:
	if not _drag:
		return
	_drag = false
	_update_thumb(cur)
	_save_t = 0.2


func process(dt: float) -> void:
	if hub.rig.enabled:
		hub.rig.enabled = false                         # the booth owns right-drag and the wheel
	if _unit == null or _pick == null:
		return
	if _done_t >= 0.0:
		_tick_done(dt)
		return
	if _awaiting:
		if Engine.get_frames_drawn() >= _req_frame + 2:
			_awaiting = false
			_grab()
			if not _pending.is_empty() and not _dirty:
				var prev := active
				active = _pending[2]
				_spray(_pending[0], 255, _pending[1])
				_pending.clear()
				active = prev
	elif _dirty:
		if Engine.get_frames_drawn() > _pose_frame and not Input.is_mouse_button_pressed(MOUSE_BUTTON_RIGHT) and not hub.is_flying():
			_request_pick()
			_awaiting = true
			_req_frame = Engine.get_frames_drawn()
	elif _drag and not hub.over_panel(_mouse):
		# the brush follows the pointer along a continuous path: the points between two frames are sprayed too
		var f := clampi(int(dt * 1550.0), 6, 255)
		var n := clampi(ceili(_mouse.distance_to(_last_sp) / maxf(4.0, radius * 0.4)), 1, 14)
		for s in range(1, n + 1):
			_spray(_last_sp.lerp(_mouse, float(s) / n), maxi(6, f / n), Input.is_key_pressed(KEY_SHIFT))
		_last_sp = _mouse
	var shift := Input.is_key_pressed(KEY_SHIFT)
	if shift != _touch:
		_touch = shift
		if is_instance_valid(_cursor):
			_cursor.queue_redraw()
	if _save_t > 0.0:
		_save_t -= dt
		if _save_t <= 0.0:
			_save_now()
	_hover_status()


func _hover_status() -> void:
	if _stat == null or not is_instance_valid(_stat):
		return
	var k := _texel_at(_mouse)
	if _touch:
		_stat.text = "Touch-up: all colours under the brush"
	elif k >= 0 and not hub.over_panel(_mouse):
		var j := int(_st().data.labels[k])
		_stat.text = "Under the brush: %s%s" % [_st().data.names[j], "  (done)" if _coat().complete[j] else ""]
	elif status != "":
		_stat.text = status
	else:
		_stat.text = "Middle click picks a colour"


func _save_now() -> void:
	_save_t = 0.0
	if hub.wf != null and _st() != null:
		_st().selected = cur
		hub.wf.save()


# ------------------------------------------------------------------ the side panel

func panel(box: VBoxContainer) -> void:
	var st := _st()
	_buttons.clear()
	_cards.clear()
	StationHub.label(box, "%s - painting station" % String(hub.kit.def.get("title", "Kit")))
	StationHub.label(box, "%d of %d modules painted. Pick one from the tray; you can switch, pause and come back at any time." % [st.finished_count(), st.module_names().size()], true)
	box.add_child(HSeparator.new())
	if cur != "":
		_meter = StationHub.label(box, "")
		for j in PaintData.COLORS:
			var b := Button.new()
			b.focus_mode = Control.FOCUS_NONE
			b.alignment = HORIZONTAL_ALIGNMENT_LEFT
			b.custom_minimum_size = Vector2(0, 34)
			b.pressed.connect(choose.bind(j))
			var sw := ColorRect.new()
			sw.color = Color(String(st.data.colors[j]))
			sw.custom_minimum_size = Vector2(22, 22)
			sw.size = Vector2(22, 22)
			sw.position = Vector2(8, 6)
			sw.mouse_filter = Control.MOUSE_FILTER_IGNORE
			b.add_child(sw)
			box.add_child(b)
			_buttons.append(b)
		var r1 := StationHub.row(box)
		StationHub.button(r1, "Find [F]", find_area)
		_guide_btn = StationHub.button(r1, "Guide [H]", toggle_guide)
		StationHub.button(r1, "Undo [Z]", undo)
		var r2 := StationHub.row(box)
		StationHub.button(r2, "Home view", home_view)
		StationHub.button(r2, "Reset colour", reset_colour)
		_stat = StationHub.label(box, "", true)
		_hint = StationHub.label(box, "Left: spray   Right-drag: turn and tilt   Wheel: brush size   Middle: pick colour   1-6: bottles   Shift: touch up every colour", true)
	var grid := GridContainer.new()
	grid.columns = 3
	grid.add_theme_constant_override("h_separation", 6)
	grid.add_theme_constant_override("v_separation", 6)
	box.add_child(grid)
	for n in st.module_names():
		grid.add_child(_card(n))
	box.add_child(HSeparator.new())
	if ModelView.PaintArt.supports(st.kit_id) and not st.all_finished() and not KitDefs.Demo.on():
		StationHub.button(box, "Skip this: paint it my own way", func():
			st.own_way = true
			_return())
		StationHub.label(box, "Finish building it in grey, then use Free paint at this booth: any colour, airbrush, brush and eraser.", true)
	var done := st.all_finished()
	_return_btn = StationHub.button(box, "Return to workbench" if done else "Paint every module first", _return, done)
	_return_btn.theme_type_variation = "Primary"
	_return_btn.custom_minimum_size = Vector2(0, 40)
	StationHub.label(box, "Colours with very little area on a module fill in by themselves; every other colour finishes at 60% coverage. The factory palette is free.", true)
	_update_ui()


func _card(n: String) -> Control:
	var st := _st()
	var v := VBoxContainer.new()
	v.custom_minimum_size = Vector2(90, 0)
	var tr := TextureRect.new()
	tr.custom_minimum_size = Vector2(90, 56)
	tr.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	tr.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	tr.mouse_filter = Control.MOUSE_FILTER_PASS
	tr.texture = _thumb(n).get_texture()
	tr.gui_input.connect(func(e):
		if e is InputEventMouseButton and e.pressed and e.button_index == MOUSE_BUTTON_LEFT:
			select_module.call_deferred(n))
	v.add_child(tr)
	var pct := int(100.0 * st.module_progress(n))
	var b := Button.new()
	b.focus_mode = Control.FOCUS_NONE
	b.add_theme_font_size_override("font_size", 11)
	b.text = "%s%s\n%s" % ["> " if n == cur else "", n, "DONE" if st.module_finished(n) else "%d%%" % pct]
	b.pressed.connect(select_module.bind(n))
	v.add_child(b)
	_cards[n] = b
	return v


func _return() -> void:
	if not _st().all_finished():
		return
	_save_now()
	if hub.wf.studio_return():
		exit()                                       # the stage has changed: the station no longer tears the booth down itself
		hub.to_bench()


func _update_ui() -> void:
	if cur == "" or _st() == null or not is_instance_valid(_meter if _meter != null else null):
		_update_cards()
		return
	var coat := _coat()
	var st := _st()
	if _unit_mat != null:
		_unit_mat.set_shader_parameter("active", active)
		_unit_mat.set_shader_parameter("guide", guide)
	for j in _buttons.size():
		var b := _buttons[j] as Button
		if not is_instance_valid(b):
			continue
		var t := "          %d  %s   %s" % [j + 1, String(st.data.names[j]), "-" if coat.total[j] == 0 else ("done" if coat.complete[j] else "%d%%" % int(100.0 * coat.percent(j)))]
		b.text = t
		b.disabled = coat.total[j] == 0
		b.modulate = Color(0.55, 1.0, 0.88) if active == j else Color.WHITE
	var req := coat.required()
	var n_done := req.filter(func(j): return coat.complete[j]).size()
	_meter.text = "%s    %d / %d colours    %s" % [cur.to_upper(), n_done, req.size(), "MODULE COMPLETE" if coat.is_finished() else "60% fills a colour"]
	if is_instance_valid(_guide_btn):
		_guide_btn.text = "Guide ON [H]" if guide else "Guide [H]"
	_update_cards()


func _update_cards() -> void:
	var st := _st()
	if st == null:
		return
	for n in _cards:
		var b := _cards[n] as Button
		if is_instance_valid(b):
			var pct := int(100.0 * st.module_progress(n))
			b.text = "%s%s\n%s" % ["> " if n == cur else "", n, "DONE" if st.module_finished(n) else "%d%%" % pct]


# ------------------------------------------------------------------ thumbnails of the tray

func _thumb(n: String) -> SubViewport:
	if _thumbs.has(n) and is_instance_valid(_thumbs[n]):
		return _thumbs[n]
	var st := _st()
	var vp := SubViewport.new()
	vp.size = Vector2i(300, 188)
	vp.own_world_3d = true
	vp.world_3d = World3D.new()
	vp.transparent_bg = true
	vp.msaa_3d = Viewport.MSAA_2X
	vp.render_target_update_mode = SubViewport.UPDATE_ONCE
	var env := Environment.new()
	env.background_mode = Environment.BG_CLEAR_COLOR
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color(0.82, 0.86, 0.92)
	env.ambient_light_energy = 0.9
	vp.world_3d.environment = env
	var unit := Node3D.new()
	vp.add_child(unit)
	var m := _make_mat(_thumb_texture(n), st.module_finished(n))
	_thumb_mats[n] = m
	var box := AABB()
	var first := true
	var plain: Dictionary = st.data.info.get("plain", {})
	for k in st.parts_of(n):
		var src := hub.kit.parts[k] as MeshInstance3D
		var a := MeshInstance3D.new()
		a.mesh = src.mesh
		a.transform = hub.kit.targets[k]
		a.material_override = _plain_mat(String(plain[k])) if plain.has(k) else m
		unit.add_child(a)
		var bb: AABB = (hub.kit.targets[k] as Transform3D) * src.get_aabb()
		box = bb if first else box.merge(bb)
		first = false
	var mag := 6.4 / maxf(box.size.length(), 0.001)
	var rot := Basis(Vector3.UP, 2.5) * Basis(Vector3.RIGHT, 0.0)
	var bas := (Basis(Vector3.RIGHT, 0.3) * rot).scaled(Vector3.ONE * mag)
	unit.transform = Transform3D(bas, -(bas * box.get_center()))
	var cam := Camera3D.new()
	vp.add_child(cam)
	cam.fov = 34.0
	cam.position = Vector3(0, 0, 9.0)
	var l := DirectionalLight3D.new()
	l.rotation = Vector3(-0.8, 0.6, 0)
	l.light_energy = 1.1
	vp.add_child(l)
	_holder.add_child(vp)
	_thumbs[n] = vp
	return vp


func _thumb_texture(n: String) -> Texture2D:
	var st := _st()
	if st.module_finished(n) or st.record(n).is_empty():
		return _blank
	return st.coat(n).texture()


func _update_thumb(n: String) -> void:
	if not _thumbs.has(n) or not is_instance_valid(_thumbs[n]):
		return
	var st := _st()
	var m := _thumb_mats[n] as ShaderMaterial
	m.set_shader_parameter("coat", _thumb_texture(n))
	m.set_shader_parameter("finished", st.module_finished(n))
	(_thumbs[n] as SubViewport).render_target_update_mode = SubViewport.UPDATE_ONCE


func _refresh_thumbs() -> void:
	for n in _st().module_names():
		_thumb(n)
		_update_thumb(n)
