class_name CinematicIntro
extends Node
## The first-person walk into the hobby room that opens a new game: hallway, door, a look round, sitting down at the
## bench. Everything it shows is temporary (its own camera, hallway and copy of the door) or restored by finish(); it
## never touches money, inventory, progress or any save. The whole sequence is a function of the time `t`.
## Positions are room centimetres (desk plane y 0, floor y -76), the same as HobbyRoom.

signal finished

const LENGTH := 12.0
const HOLD_TO_SKIP := 0.8
const WHITE := Color(0.97, 0.94, 0.88)
const ORANGE := Color(1.0, 0.48, 0.10)
## [time, camera position]. Eye height is about 1.7 m over the floor (y -76). Inside the door the route keeps to the
## clear lane along the near wall, behind the photography set.
const PATH := [
	[0.0, Vector3(625, 90, -300)], [1.9, Vector3(505, 90, -301)], [3.6, Vector3(494, 90, -302)],
	[4.9, Vector3(372, 92, -313)], [5.8, Vector3(304, 94, -362)], [6.8, Vector3(176, 94, -365)],
	[7.9, Vector3(62, 92, -275)], [9.0, Vector3(10, 89, -158)], [9.9, Vector3(3, 85, -114)],
	[10.9, Vector3(0, 72, -58)]]        # the last key is the gameplay camera itself
## [time, yaw, pitch] in degrees: yaw -90 looks from the door into the room, 0 looks at the window wall.
const LOOK := [
	[0.0, -90.0, -4.0], [3.7, -90.0, -3.0], [5.0, -36.0, -9.0], [5.7, -11.0, -12.0], [6.8, -46.0, -13.0],
	[7.9, -14.0, -12.0], [9.0, -3.0, -19.0], [10.0, 0.0, -29.0]]

var t := 0.0
var playing := false
var main: Node3D
var camera: Camera3D
var _room: HobbyRoom
var _temp: Array[Node] = []             # everything to delete afterwards
var _hidden: Array = []                 # [node, was visible]
var _paused_nodes: Array = []           # [node, previous process mode]
var _door: Node3D                       # pivot of the moving leaf
var _lever: Node3D
var _lamp: SpotLight3D
var _lamp_energy := 0.0
var _layer: CanvasLayer
var _black: ColorRect
var _title: Control
var _skip: Label
var _skip_bar: ColorRect
var _held := 0.0
var _keys: Array = []                   # position keys, with the gameplay camera appended
var _looks: Array = []
var _end: Transform3D
var _end_fov := 75.0
var _cues: Array = []                   # [time, key, volume, played]
var _step_phase := 0.0
var _audio: AudioManager


static func play(m: Node3D) -> CinematicIntro:
	var c := CinematicIntro.new()
	c.name = "CinematicIntro"
	c.main = m
	m.add_child(c)
	c._begin()
	return c


func _begin() -> void:
	var ws := main.get("bench_node") as Workshop
	var rig: OrbitCamera = main.get("rig")
	var wf: Workbench = main.get("wf")
	if ws == null or ws.room == null or rig == null or wf == null:
		finished.emit()
		queue_free()
		return
	_room = ws.room
	playing = true
	_audio = AudioManager.get_or_create(get_tree())

	# the gameplay camera, exactly where control is handed back
	var view: Array = wf.home_view()
	rig.stop_flight()
	rig.target = view[0]
	rig.distance = view[1]
	rig.yaw = Workbench.HOME[1]
	rig.pitch = Workbench.HOME[2]
	rig._apply()
	_end = rig.camera.global_transform
	_end_fov = rig.camera.fov
	_keys = PATH.duplicate()
	_keys.append([LENGTH, _end.origin * Workbench.KIT_SCALE])
	var f := -_end.basis.z
	_looks = LOOK.duplicate()
	_looks.append([LENGTH, rad_to_deg(atan2(f.x, f.z)), rad_to_deg(asin(f.y))])

	# nothing is played with, ticked or clicked while this runs
	for n in [main.get("wf"), main.get("hub"), main.get("stream")]:
		if n != null:
			_paused_nodes.append([n, (n as Node).process_mode])
			(n as Node).process_mode = Node.PROCESS_MODE_DISABLED
	for n in main.find_children("*", "CanvasLayer", true, false):
		_hide(n)

	_build_hallway()
	_build_door()
	_lamp = ws.lamp_spot
	if is_instance_valid(_lamp):
		_lamp_energy = _lamp.light_energy
		_lamp.light_energy = 0.0
	_build_overlay()
	camera = Camera3D.new()
	camera.name = "CinematicCamera"
	camera.near = 0.8
	camera.far = 1800.0
	main.add_child(camera)
	_temp.append(camera)
	camera.current = true
	_cues = [[0.35, "footstep", -8.0], [0.9, "footstep", -7.0], [1.45, "footstep", -7.0],
		[2.05, "door_handle", -6.0], [2.45, "door_open", -7.0], [5.3, "title_accent", -10.0],
		[8.55, "lamp_switch", -6.0], [10.25, "chair", -8.0]]
	_apply(0.0)


func _hide(n: Node) -> void:
	_hidden.append([n, n.get("visible")])
	n.set("visible", false)


func _box(parent: Node3D, size: Vector3, at: Vector3, color: Color, rough := 0.9) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var b := BoxMesh.new()
	b.size = size
	mi.mesh = b
	var m := StandardMaterial3D.new()
	m.albedo_color = color
	m.roughness = rough
	mi.material_override = m
	mi.position = at
	parent.add_child(mi)
	return mi


## The right wall is solid (the door is decoration), so for the walk in it is swapped for the same wall with an opening,
## and a short closed hallway stands behind it.
func _build_hallway() -> void:
	for n in ["RightWall", "RightSkirt", "RightShade0", "RightShade1"]:
		var node := _room.get_node_or_null(n)
		if node != null:
			_hide(node)
	var set_ := Node3D.new()
	set_.name = "IntroHallway"
	_room.add_child(set_)
	_temp.append(set_)
	var wall := Color(0.84, 0.82, 0.78)
	var floor_y := HobbyRoom.FLOOR
	var h := HobbyRoom.CEIL - floor_y
	var x := HobbyRoom.X1 + 0.5
	var z_a := -346.0                    # the opening, inside the door frame
	var z_b := -254.0
	var top := floor_y + 208.0
	_box(set_, Vector3(1.0, h, z_a - HobbyRoom.Z0), Vector3(x, floor_y + h / 2.0, (HobbyRoom.Z0 + z_a) / 2.0), wall)
	_box(set_, Vector3(1.0, h, HobbyRoom.Z1 - z_b), Vector3(x, floor_y + h / 2.0, (z_b + HobbyRoom.Z1) / 2.0), wall)
	_box(set_, Vector3(1.0, HobbyRoom.CEIL - top, z_b - z_a), Vector3(x, (top + HobbyRoom.CEIL) / 2.0, (z_a + z_b) / 2.0), wall)
	for jamb in [z_a - 2.5, z_b + 2.5]:  # close the slim gap between the frame and the wall
		_box(set_, Vector3(6.0, top - floor_y, 5.0), Vector3(373.0, floor_y + (top - floor_y) / 2.0, jamb), Color(0.85, 0.82, 0.74))
	_box(set_, Vector3(6.0, 6.0, z_b - z_a + 10.0), Vector3(373.0, top + 3.0, (z_a + z_b) / 2.0), Color(0.85, 0.82, 0.74))
	var hall := Color(0.30, 0.29, 0.31)
	var x1 := 690.0
	var cx := (x + x1) / 2.0
	var w := x1 - x
	_box(set_, Vector3(w, 1.0, 170.0), Vector3(cx, floor_y - 0.5, -300.0), Color(0.22, 0.17, 0.13), 0.7)
	_box(set_, Vector3(w, 1.0, 170.0), Vector3(cx, floor_y + 250.0, -300.0), hall)
	for z in [-385.0, -215.0]:
		_box(set_, Vector3(w, 252.0, 1.0), Vector3(cx, floor_y + 125.0, z), hall)
		_box(set_, Vector3(w, 9.0, 2.0), Vector3(cx, floor_y + 4.5, z + (1.0 if z < -300.0 else -1.0)), Color(0.62, 0.60, 0.57))
	_box(set_, Vector3(1.0, 252.0, 171.0), Vector3(x1, floor_y + 125.0, -300.0), hall)
	var lamp := OmniLight3D.new()
	lamp.position = Vector3(500.0, floor_y + 225.0, -300.0)
	lamp.light_color = Color(1.0, 0.82, 0.6)
	lamp.light_energy = 0.45
	lamp.omni_range = 330.0 / Workbench.KIT_SCALE
	set_.add_child(lamp)


## A copy of the door with its leaf on a hinge. It opens into the hallway: inwards it would sweep through the softbox.
func _build_door() -> void:
	var real := _room.placed.get("interior_door") as Node3D
	if real == null:
		return
	_hide(real)
	var copy := (load("res://storage/interior_door.tscn") as PackedScene).instantiate() as Node3D
	var holder := Node3D.new()
	holder.position = real.position
	holder.rotation = real.rotation
	_room.add_child(holder)
	_temp.append(holder)
	holder.add_child(copy)
	var reveal := copy.get_node_or_null("Reveal0") as Node3D
	if reveal != null:
		reveal.visible = false
	_door = Node3D.new()
	_door.position = Vector3(43.5, 0.0, 2.0)
	copy.add_child(_door)
	for n in ["Leaf1", "Panel8", "Panel9"]:
		var part := copy.get_node_or_null(n) as Node3D
		if part != null:
			copy.remove_child(part)
			part.position -= _door.position
			_door.add_child(part)
	for n in ["Plate3", "Latch5"]:
		var part := copy.get_node_or_null(n) as Node3D
		if part != null:
			copy.remove_child(part)
			part.position -= _door.position
			_door.add_child(part)
	# the handle on the hallway side, the one that turns
	var brass := Color(0.62, 0.55, 0.40)
	var plate := _box(_door, Vector3(5.0, 18.0, 1.0), Vector3(-36.0, 99.0, -0.4) - _door.position, brass, 0.35)
	(plate.material_override as StandardMaterial3D).metallic = 0.7
	_lever = Node3D.new()
	_lever.position = Vector3(-36.0, 100.0, -3.0) - _door.position
	_door.add_child(_lever)
	var grip := _box(_lever, Vector3(15.0, 2.6, 2.6), Vector3(6.5, 0.0, -0.8), brass, 0.3)
	(grip.material_override as StandardMaterial3D).metallic = 0.7
	_box(_lever, Vector3(3.0, 3.0, 4.0), Vector3(0.0, 0.0, 1.0), brass, 0.35)
	var inside := copy.get_node_or_null("Lever4") as Node3D
	if inside != null:
		copy.remove_child(inside)
		inside.position -= _door.position
		_door.add_child(inside)


func _build_overlay() -> void:
	_layer = CanvasLayer.new()
	_layer.layer = 90
	add_child(_layer)
	var root := Control.new()
	root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.theme = UiStyle.make_theme()
	_layer.add_child(root)

	var box := VBoxContainer.new()
	box.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	box.anchor_bottom = 0.34
	box.alignment = BoxContainer.ALIGNMENT_CENTER
	box.add_theme_constant_override("separation", -8)
	box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(box)
	var brand := HBoxContainer.new()
	brand.alignment = BoxContainer.ALIGNMENT_CENTER
	brand.add_theme_constant_override("separation", 18)
	box.add_child(brand)
	_words(brand, "MODELKIT", UiStyle.F_HEAD, 66, WHITE)
	_words(brand, "PARADISE", UiStyle.F_HEAD, 66, ORANGE)
	var sub := _words(box, "Your workshop. Your rules." if Profile.sandbox() else "Every masterpiece starts with a single piece.", UiStyle.F_BODY, 23, WHITE)
	sub.name = "Subtitle"
	sub.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_title = box
	_title.modulate.a = 0.0

	_black = ColorRect.new()
	_black.color = Color.BLACK
	_black.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_black.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(_black)

	_skip = Label.new()
	_skip.text = "Hold Space to skip  (Esc)"
	_skip.add_theme_font_size_override("font_size", 14)
	_skip.add_theme_color_override("font_color", Color(1, 1, 1, 0.65))
	_skip.add_theme_color_override("font_shadow_color", Color(0, 0, 0, 0.8))
	_skip.set_anchors_preset(Control.PRESET_BOTTOM_RIGHT)
	_skip.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	_skip.grow_vertical = Control.GROW_DIRECTION_BEGIN
	_skip.offset_left = -20.0
	_skip.offset_right = -20.0
	_skip.offset_top = -22.0
	_skip.offset_bottom = -22.0
	root.add_child(_skip)
	_skip_bar = ColorRect.new()
	_skip_bar.color = ORANGE
	_skip_bar.position = Vector2(0, 20)
	_skip_bar.size = Vector2(0, 2)
	_skip.add_child(_skip_bar)


func _words(parent: Node, text: String, font: Font, size: int, color: Color) -> Label:
	var l := Label.new()
	l.text = text
	l.add_theme_font_override("font", font)
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_color", color)
	l.add_theme_color_override("font_shadow_color", Color(0, 0, 0, 0.75))
	l.add_theme_constant_override("shadow_offset_y", 3)
	l.add_theme_constant_override("shadow_outline_size", 8)
	l.add_theme_color_override("font_outline_color", Color(0.04, 0.05, 0.08, 0.85))
	l.add_theme_constant_override("outline_size", 6)
	parent.add_child(l)
	return l


# ------------------------------------------------------------------ playback

## Smooth, never overshooting interpolation through [time, a, b, ...] keys: at a pause or a reversal the speed is zero.
static func _sample(keys: Array, at: float, i_value: int) -> Variant:
	var n := keys.size()
	var i := 0
	while i < n - 2 and at > float(keys[i + 1][0]):
		i += 1
	var t0 := float(keys[i][0])
	var t1 := float(keys[i + 1][0])
	var u := clampf((at - t0) / (t1 - t0), 0.0, 1.0)
	var p0: Variant = keys[i][i_value]
	var p1: Variant = keys[i + 1][i_value]
	var m0: Variant = _slope(keys, i, i_value) * (t1 - t0)
	var m1: Variant = _slope(keys, i + 1, i_value) * (t1 - t0)
	var u2 := u * u
	var u3 := u2 * u
	return p0 * (2.0 * u3 - 3.0 * u2 + 1.0) + m0 * (u3 - 2.0 * u2 + u) + p1 * (-2.0 * u3 + 3.0 * u2) + m1 * (u3 - u2)


static func _slope(keys: Array, i: int, i_value: int) -> Variant:
	var v: Variant = keys[i][i_value]
	if i == 0 or i == keys.size() - 1:
		return v * 0.0
	var a: Variant = (v - keys[i - 1][i_value]) / (float(keys[i][0]) - float(keys[i - 1][0]))
	var b: Variant = (keys[i + 1][i_value] - v) / (float(keys[i + 1][0]) - float(keys[i][0]))
	if v is Vector3:
		return Vector3(_tangent(a.x, b.x), _tangent(a.y, b.y), _tangent(a.z, b.z))
	return _tangent(a, b)


static func _tangent(a: float, b: float) -> float:
	return 0.0 if a * b <= 0.0 else 2.0 * a * b / (a + b)


static func position_at(keys: Array, at: float) -> Vector3:
	return _sample(keys, at, 1)


static func _ramp(at: float, from: float, to: float) -> float:
	return smoothstep(0.0, 1.0, clampf((at - from) / (to - from), 0.0, 1.0))


func _apply(at: float) -> void:
	var pos := position_at(_keys, at)
	var speed := (position_at(_keys, at + 0.05) - position_at(_keys, at - 0.05)).length() / 0.1
	var walking := clampf(speed / 90.0, 0.0, 1.0) * (1.0 - _ramp(at, 9.6, 10.4))
	var bob := sin(_step_phase * TAU) * 0.9 * walking
	camera.global_position = (pos + Vector3(0, bob, 0)) / Workbench.KIT_SCALE
	var yaw := deg_to_rad(float(_sample(_looks, at, 1)))
	var pitch := deg_to_rad(float(_sample(_looks, at, 2)))
	var dir := Vector3(sin(yaw) * cos(pitch), sin(pitch), cos(yaw) * cos(pitch))
	camera.global_basis = Basis.looking_at(dir, Vector3.UP)
	camera.fov = lerpf(64.0, _end_fov, _ramp(at, 3.8, LENGTH))
	var settle := _ramp(at, 10.6, LENGTH)        # the last moments hand over to the gameplay camera exactly
	if settle > 0.0:
		camera.global_basis = Basis(camera.global_basis.get_rotation_quaternion().slerp(_end.basis.get_rotation_quaternion(), settle))

	if _lever != null:
		_lever.rotation.z = -deg_to_rad(34.0) * (_ramp(at, 2.0, 2.3) - _ramp(at, 3.0, 3.4))
	if _door != null:
		_door.rotation.y = -deg_to_rad(104.0) * _ramp(at, 2.4, 4.0)
	if is_instance_valid(_lamp):
		_lamp.light_energy = _lamp_energy * _ramp(at, 8.6, 9.1)
	_black.color.a = 1.0 - _ramp(at, 0.1, 1.3)
	_title.modulate.a = _ramp(at, 5.3, 6.1) * (1.0 - _ramp(at, 8.4, 9.2))
	_skip.modulate.a = _ramp(at, 0.4, 1.0) * (1.0 - _ramp(at, 11.0, 11.6))
	if _audio != null:
		# the room is muffled behind the door; the music arrives once inside
		_mix("Ambience", "ambience", lerpf(0.3, 1.0, _ramp(at, 2.6, 4.2)))
		_mix("Music", "music", _ramp(at, 4.2, 8.0))


func _mix(bus: String, setting: String, share: float) -> void:
	_audio._bus_vol(bus, float(_audio.settings[setting]) * share)


func _process(dt: float) -> void:
	if not playing:
		return
	_held = _held + dt if Input.is_physical_key_pressed(KEY_SPACE) else 0.0
	_skip_bar.size.x = _skip.size.x * clampf(_held / HOLD_TO_SKIP, 0.0, 1.0)
	if _held >= HOLD_TO_SKIP:
		finish()
		return
	dt = minf(dt, 0.1)                   # a hitch delays the walk rather than jumping it
	var from := position_at(_keys, t)
	t += dt
	var moved := (position_at(_keys, t) - from).length()
	var before := _step_phase
	_step_phase += dt * 1.75 * clampf(moved / maxf(dt, 0.001) / 90.0, 0.0, 1.0)
	if t > 3.8 and t < 10.0 and floorf(before + 0.25) < floorf(_step_phase + 0.25):
		_audio.cue("footstep", -8.0)     # indoors the steps fall with the head movement
	for c in _cues:
		if c.size() == 3 and t >= float(c[0]):
			c.append(true)
			_audio.cue(c[1], c[2])
	if t >= LENGTH:
		finish()
		return
	_apply(t)


func _input(event: InputEvent) -> void:
	if not playing:
		return
	if event is InputEventKey or event is InputEventMouse or event is InputEventJoypadButton or event is InputEventScreenTouch:
		get_viewport().set_input_as_handled()
		if event is InputEventKey and event.pressed and not event.echo and event.keycode == KEY_ESCAPE:
			finish()


## Ends the sequence, whether it played out or was skipped, and puts back everything it changed.
func finish() -> void:
	if not playing:
		return
	playing = false
	var rig: OrbitCamera = main.get("rig")
	rig.camera.current = true
	for n in _temp:
		if is_instance_valid(n):
			n.visible = false
			n.queue_free()
	_temp.clear()
	for h in _hidden:
		if is_instance_valid(h[0]):
			(h[0] as Node).set("visible", h[1])
	_hidden.clear()
	for p in _paused_nodes:
		if is_instance_valid(p[0]):
			(p[0] as Node).process_mode = p[1]
	_paused_nodes.clear()
	if is_instance_valid(_lamp):
		_lamp.light_energy = _lamp_energy
	if _audio != null:
		_mix("Ambience", "ambience", 1.0)
		_mix("Music", "music", 1.0)
	if is_instance_valid(_layer):
		_layer.queue_free()
	# the interface fades in rather than popping
	var hud: CanvasLayer = main.get("_hud")
	if hud != null:
		for c in hud.get_children():
			if c is Control:
				var a := (c as Control).modulate.a
				(c as Control).modulate.a = 0.0
				(c as Control).create_tween().tween_property(c, "modulate:a", a, 0.45)
	finished.emit()
	queue_free()
