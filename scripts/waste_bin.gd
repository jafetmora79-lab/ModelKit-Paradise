class_name WasteBin
extends Node3D
## The automatic waste bin under the left side of the workbench. The lid is closed by default; it opens by itself (a small
## motor) while the player carries something disposable toward the chute above it, and closes softly afterwards.
## Model: assets/room/waste_bin.glb (Meshy, lid split from the body in Blender, lid origin = the rear hinge).
## Authoring size 30 x 28 x 40 cm closed; the bench draws centimetres at 1 / KIT_SCALE.

const PATH := "res://assets/room/waste_bin.glb"
const OPEN_ANGLE := -85.0         # degrees about the hinge axis (the lid lifts); the desk underside stays clear of it
const OPEN_TIME := 0.55
const CLOSE_TIME := 0.7

var lid: Node3D
var open_amount := 0.0            # 0 closed .. 1 open
var _target := 0.0
var _hold_open := 0.0             # keeps the lid up a moment after something drops in (no flicker)
var _near_for := 0.0
var _far_for := 0.0
var _motor: AudioStreamPlayer3D
var _close: AudioStreamPlayer3D
var _ring: MeshInstance3D
var _was_target := 0.0
var _aim_box := AABB()           # the whole closed bin (lid and body), enlarged: the target for aiming a drop


## chute = the desk-level point above the bin where thrown-away things are let go.
func build(chute: Vector3, floor_y: float, stand_x: float) -> void:
	var scale_ := 100.0 / Workbench.KIT_SCALE            # the asset is in metres
	var ps = load(PATH) if ResourceLoader.exists(PATH) else null
	if ps is PackedScene:
		var inst := (ps as PackedScene).instantiate() as Node3D
		inst.scale = Vector3.ONE * scale_
		inst.rotation_degrees.y = 180.0                # front panel towards the player, hinge at the back
		add_child(inst)
		lid = inst.find_child("Lid", true, false) as Node3D
	else:
		_fallback(scale_)
	position = Vector3(stand_x, floor_y, chute.z)
	_motor = _speaker(_motor_wave(), -14.0)
	_close = _speaker(_close_wave(), -10.0)
	_ring = MeshInstance3D.new()
	var tm := TorusMesh.new()
	tm.inner_radius = Workbench.BIN_R - 0.18
	tm.outer_radius = Workbench.BIN_R
	tm.rings = 24
	tm.ring_segments = 4
	_ring.mesh = tm
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.albedo_color = Color(0.2, 0.9, 1.0, 0.7)
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_ring.material_override = m
	_ring.scale = Vector3(1, 0.05, 1)
	_ring.visible = false
	add_child(_ring)
	_ring.global_position = Vector3(chute.x, chute.y + 0.08, chute.z)
	_apply()
	_aim_box = _closed_bounds()


## World bounds of every mesh under the bin in its closed pose, grown generously so the lid and the left side of the body are easy to hit.
func _closed_bounds() -> AABB:
	var out := AABB()
	var first := true
	var stack: Array = [self]
	while not stack.is_empty():
		var n: Node = stack.pop_back()
		stack.append_array(n.get_children())
		if n is MeshInstance3D and (n as MeshInstance3D).mesh != null and n != _ring:
			var mi := n as MeshInstance3D
			var b := mi.global_transform * mi.get_aabb()
			out = b if first else out.merge(b)
			first = false
	if first:
		return AABB(global_position - Vector3(3, 0, 3), Vector3(6, 6, 6))
	return out.grow(maxf(out.size.x, out.size.z) * 0.2 + 1.0)


## True while the mouse ray (camera origin + direction) passes through the bin: the whole lid and body count.
func aimed_at(from: Vector3, dir: Vector3) -> bool:
	return _aim_box.has_surface() and _aim_box.intersects_ray(from, dir) != null


func _fallback(s: float) -> void:
	var mi := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = Vector3(0.30, 0.40, 0.28) * s
	mi.mesh = bm
	mi.position.y = 0.2 * s
	add_child(mi)
	lid = Node3D.new()
	lid.position = Vector3(0, 0.4 * s, -0.14 * s)
	add_child(lid)


func _speaker(w: AudioStreamWAV, db: float) -> AudioStreamPlayer3D:
	var p := AudioStreamPlayer3D.new()
	p.stream = w
	p.bus = "SFX"
	p.volume_db = db
	p.unit_size = 40.0
	p.max_distance = 400.0
	add_child(p)
	return p


## wanted: a disposable item is being carried within reach (hysteresis: open when it comes close, close only after it has been away
## for a moment, so the lid does not flutter at the edge of the zone).
func update(dt: float, wanted: bool, close_to: bool, ring_on: bool) -> void:
	_ring.visible = ring_on
	if wanted and close_to:
		_near_for += dt
		_far_for = 0.0
		if _near_for > 0.08:
			_target = 1.0
	else:
		_near_for = 0.0
		_far_for += dt
		if _far_for > 0.45 and _hold_open <= 0.0:
			_target = 0.0
	_hold_open = maxf(0.0, _hold_open - dt)
	if _target != _was_target:
		if _target > 0.5:
			_motor.pitch_scale = 1.0
			AudioManager.play(_motor)
		else:
			_motor.pitch_scale = 0.85
			AudioManager.play(_motor)
		_was_target = _target
	var speed := 1.0 / (OPEN_TIME if _target > open_amount else CLOSE_TIME)
	var prev := open_amount
	open_amount = move_toward(open_amount, _target, dt * speed)
	if prev > 0.0 and open_amount <= 0.0 and _target == 0.0:
		AudioManager.stop(_motor)
		AudioManager.play(_close)                                      # a soft close, once, when the lid seats
	if open_amount != prev:
		_apply()


## Something just went in: the lid stays up a little longer, then closes by itself.
func disposed() -> void:
	_hold_open = 0.9
	_far_for = 0.0


func _apply() -> void:
	if lid != null:
		var e := open_amount * open_amount * (3.0 - 2.0 * open_amount)      # eased
		lid.rotation.x = deg_to_rad(OPEN_ANGLE) * e


func _wave(n: int, f: Callable) -> AudioStreamWAV:
	var data := PackedByteArray()
	data.resize(n * 2)
	for i in n:
		data.encode_s16(i * 2, int(clampf(f.call(float(i) / 22050.0, float(i) / n), -1.0, 1.0) * 30000.0))
	var w := AudioStreamWAV.new()
	w.format = AudioStreamWAV.FORMAT_16_BITS
	w.mix_rate = 22050
	w.data = data
	return w


## A small motor: a clean, soft whirr that rises and falls (no noise, so it cannot be mistaken for static).
func _motor_wave() -> AudioStreamWAV:
	return _wave(int(22050 * 0.6), func(t: float, u: float) -> float:
		var env := sin(u * PI)
		var hz := 120.0 + 70.0 * u
		return env * (0.5 * sin(TAU * hz * t) + 0.22 * sin(TAU * hz * 2.0 * t)) * 0.55)


func _close_wave() -> AudioStreamWAV:
	return _wave(int(22050 * 0.22), func(t: float, u: float) -> float:
		return exp(-t * 26.0) * (0.8 * sin(TAU * 95.0 * t) + 0.25 * sin(TAU * 210.0 * t)) * 0.7)
