class_name OrbitCamera
extends Node3D
## Right-drag: orbit. Middle-drag (or Shift + right-drag): pan. Wheel: zoom.

@export var target := Vector3(0, 2.5, 0)
@export var distance := 16.0
@export var yaw := PI          # PI = looking along +Z, wolf's nose on the left of the screen
@export var pitch := 0.25

var camera: Camera3D
var ui_blocks: Callable          # (screen position) -> true while the pointer is over a panel: the wheel never zooms through it
var min_distance := 2.0          # the room and the stations set their own range; the bench keeps these
var max_distance := 90.0
var enabled := true:
	set(v):
		enabled = v
		_orbiting = false      # never leave a stale orbit/pan latched when the hand takes over the mouse
		_panning = false
var room_scale := 0.0  # cm per rig unit. Zero outside the overview.
const ROOM_ARC := PI / 3.0

func _limit_room() -> void:
	if room_scale <= 0.0:
		return
	yaw = PI + clampf(angle_difference(PI, yaw), -ROOM_ARC, ROOM_ARC)
	pitch = clampf(pitch, 0.32, 1.30)
	target = target.clamp(Vector3(-205,-76,-310) / room_scale, Vector3(205,75,0) / room_scale)
	camera.h_offset = 0.0

## Optional straight-on lens for one station (the display cabinet): an off-axis frustum, so the camera stays on the subject's axis while
## the picture is shifted clear of the side panel. lens_fov 0 = the normal perspective camera. Always reset by the hub when a station is left.
var lens_fov := 0.0
var lens_shift_px := 0.0
var _lens_on := false
var _fov_base := 75.0


func clear_lens() -> void:
	lens_fov = 0.0
	lens_shift_px = 0.0
	_apply_lens(0.05)


func _apply_lens(near: float) -> void:
	if camera == null:
		return
	if lens_fov > 0.0:
		if not _lens_on:
			_fov_base = camera.fov
			_lens_on = true
		camera.fov = lens_fov                    # keeps the hub's pan speed maths right
		camera.projection = Camera3D.PROJECTION_FRUSTUM
		camera.size = 2.0 * near * tan(deg_to_rad(lens_fov) * 0.5)
		camera.frustum_offset = Vector2(lens_shift_px / maxf(get_viewport().get_visible_rect().size.y, 1.0) * camera.size, 0.0)
	elif _lens_on:
		_lens_on = false
		camera.fov = _fov_base
		camera.projection = Camera3D.PROJECTION_PERSPECTIVE
		camera.frustum_offset = Vector2.ZERO


var _orbiting := false
var _panning := false


func _ready() -> void:
	camera = Camera3D.new()
	camera.name = "Camera3D"
	camera.far = 1800.0
	camera.current = true
	add_child(camera)
	_apply()


var _flight: Tween


func _new_flight() -> Tween:
	stop_flight()
	_flight = create_tween().set_parallel(true).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	return _flight


## The player took hold of the camera: whatever it was flying to is dropped where it is.
func stop_flight() -> void:
	if _flight != null and _flight.is_valid():
		_flight.kill()


func focus(new_target: Vector3, new_distance: float) -> void:
	var tw := _new_flight()
	tw.tween_property(self, "target", new_target, 0.45)
	tw.tween_property(self, "distance", new_distance, 0.45)


## Fly to look at `new_target` from the side the surface normal points to.
func focus_view(new_target: Vector3, new_distance: float, normal: Vector3) -> void:
	var want_yaw := atan2(normal.x, normal.z)
	var tw := _new_flight()
	tw.tween_property(self, "target", new_target, 0.6)
	tw.tween_property(self, "distance", new_distance, 0.6)
	tw.tween_property(self, "yaw", yaw + angle_difference(yaw, want_yaw), 0.6)
	tw.tween_property(self, "pitch", clampf(asin(clampf(normal.y, -1.0, 1.0)) * 0.6 + 0.15, 0.05, 0.9), 0.6)


## Fly to an explicit view (used by the photo studio's angle presets).
func go(new_target: Vector3, new_distance: float, new_yaw: float, new_pitch: float) -> void:
	var tw := _new_flight()
	tw.tween_property(self, "target", new_target, 0.6)
	tw.tween_property(self, "distance", new_distance, 0.6)
	tw.tween_property(self, "yaw", yaw + angle_difference(yaw, new_yaw), 0.6)
	tw.tween_property(self, "pitch", new_pitch, 0.6)


func _process(_dt: float) -> void:
	_apply()


# The hub supplies a safe Z in orbit units only at the workbench.
var bench_window_limit: Callable

func _apply() -> void:
	if camera == null:
		return
	_limit_room()
	var dir := Vector3(sin(yaw) * cos(pitch), sin(pitch), cos(yaw) * cos(pitch))
	var aim := target
	var radius := distance
	if bench_window_limit.is_valid():
		var edge := float(bench_window_limit.call())
		if is_finite(edge):
			# A temporary pan or a returning station tween can overshoot the desk.
			aim.z = minf(aim.z, edge - minf(distance, 6.0))
			if dir.z > 0.00001:
				var cap := (edge - aim.z) / dir.z
				# Smooth the approach while always remaining inside the hard bound.
				var width := minf(4.0, cap * 0.15)
				var blend := maxf(width - absf(distance - cap), 0.0)
				radius = minf(distance, cap) - blend * blend / (4.0 * width)
	# Improve fixed-point depth precision during wide room shots.
	var clip := clampf(radius * 0.025, 0.05, 14.0)
	if not is_equal_approx(camera.near, clip):
		camera.near = clip
	_apply_lens(camera.near)
	camera.global_position = aim + dir * radius
	camera.look_at(aim, Vector3.UP)


func _unhandled_input(event: InputEvent) -> void:
	if not enabled:
		return
	if event is InputEventMouseButton:
		if ui_blocks.is_valid() and (event.button_index == MOUSE_BUTTON_WHEEL_UP or event.button_index == MOUSE_BUTTON_WHEEL_DOWN) and ui_blocks.call(event.position):
			return
		if event.pressed and event.button_index != MOUSE_BUTTON_LEFT:
			stop_flight()
		match event.button_index:
			MOUSE_BUTTON_RIGHT:
				_orbiting = event.pressed and not Input.is_key_pressed(KEY_SHIFT)
				_panning = event.pressed and Input.is_key_pressed(KEY_SHIFT)
			MOUSE_BUTTON_MIDDLE:
				_panning = event.pressed
			MOUSE_BUTTON_WHEEL_UP:
				distance = maxf(min_distance, distance * 0.9)
			MOUSE_BUTTON_WHEEL_DOWN:
				distance = minf(max_distance, distance * 1.1)
	elif event is InputEventMouseMotion:
		if _orbiting:
			if room_scale > 0.0:
				_limit_room()
				yaw = clampf(yaw - event.relative.x * 0.006, PI - ROOM_ARC, PI + ROOM_ARC)
			else:
				yaw -= event.relative.x * 0.006
			pitch = clampf(pitch + event.relative.y * 0.006, -0.2, 1.45)
		elif _panning:
			var right := camera.global_transform.basis.x
			var up := camera.global_transform.basis.y
			var k := distance * 0.0016
			target += (-right * event.relative.x + up * event.relative.y) * k
