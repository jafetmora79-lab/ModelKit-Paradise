class_name PhysObj
extends RigidBody3D
## One loose object on the workbench (box, lid, manual, bag, runner, part/sub-assembly, nippers).
## Simple box or convex shapes only. Kinematic while held, rigid when let go.

signal landed(obj: PhysObj, speed: float)

const LAYER_OBJ := 128      # physics layer 8: loose objects
const LAYER_FLOOR := 256    # physics layer 9: the bench
const MAX_SPEED := 14.0

var uid := ""
static var _soft: Array = []   # bags, runners and booklets: thin plastic and paper lying about; they may overlap each other freely
var kind := "part"
var sound := "tick"
var held := false
var anchored := false       # stays put wherever it is set down: nothing inside can push it about
var flat_only := false      # bags, lid, manual: may only turn about the vertical
var _speed := 0.0
var falling := false                    # just cut free: its landing is always heard, however gently the engine says it touched down
var free_at := 0.0
var _quiet_until := 0.0


static func create(uid_: String, kind_: String, mass_: float, bounce: float, friction_: float, sound_: String) -> PhysObj:
	var o := PhysObj.new()
	o.uid = uid_
	o.kind = kind_
	o.name = "Obj_" + uid_.replace(" ", "_").replace(":", "_")
	o.sound = sound_
	o.mass = clampf(mass_, 0.05, 8.0)
	var m := PhysicsMaterial.new()
	m.bounce = bounce
	m.friction = friction_
	o.physics_material_override = m
	o.collision_layer = LAYER_OBJ
	o.collision_mask = LAYER_OBJ | LAYER_FLOOR
	o.gravity_scale = 3.0              # world units are roughly centimetres: plain gravity looks floaty
	o.linear_damp = 1.5
	o.angular_damp = 5.0
	o.continuous_cd = kind_ != "part"      # loose pieces are convex hulls at modest speed: continuous detection cost a lot for nothing
	o.contact_monitor = true
	o.max_contacts_reported = 2
	o.freeze_mode = RigidBody3D.FREEZE_MODE_KINEMATIC
	if kind_ == "bag" or kind_ == "manual":   # films and booklets lie flat: a knock must never stand one on edge
		o.axis_lock_angular_x = true
		o.axis_lock_angular_z = true
	o.body_entered.connect(o._on_contact)
	if kind_ == "bag" or kind_ == "runner" or kind_ == "manual":
		# no collision between soft things: overlapping bags, runners and film must never be pushed apart (they used to jump like popcorn)
		_soft = _soft.filter(func(x): return is_instance_valid(x))
		for other in _soft:
			o.add_collision_exception_with(other)
			other.add_collision_exception_with(o)
		_soft.append(o)
	return o


func add_box(center: Vector3, size: Vector3, basis_ := Basis.IDENTITY) -> CollisionShape3D:
	var cs := CollisionShape3D.new()
	var b := BoxShape3D.new()
	b.size = Vector3(maxf(size.x, 0.16), maxf(size.y, 0.16), maxf(size.z, 0.16))
	b.margin = MARGIN
	cs.shape = b
	cs.transform = Transform3D(basis_, center)
	add_child(cs)
	return cs


## Keep the original mass and centre calculations. Use the same collision surface
## for loose and focused parts so floor checks and contacts stay cheap after cuts.
const MARGIN := 0.004


static func _contact_hull(hull: ConvexPolygonShape3D) -> ConvexPolygonShape3D:
	# Extreme points in 26 directions preserve all six axis bounds.
	var points := hull.points
	if points.size() <= 26:
		return hull
	var support := PackedVector3Array()
	for i in 27:
		if i == 13:
			continue
		var axis := Vector3(i % 3 - 1, (i / 3) % 3 - 1, i / 9 - 1)
		var best := points[0]
		for p in points:
			if p.dot(axis) > best.dot(axis):
				best = p
		if not support.has(best):
			support.append(best)
	if support.size() < 4:
		return hull
	var proxy := ConvexPolygonShape3D.new()
	proxy.points = support
	proxy.margin = hull.margin
	return proxy


func add_hull(mesh: Mesh, xf: Transform3D) -> CollisionShape3D:
	var cs := CollisionShape3D.new()
	var shape := mesh.create_convex_shape(true, false)
	shape.margin = MARGIN
	cs.shape = _contact_hull(shape)
	cs.transform = xf
	add_child(cs)
	_add_com(xf * _hull_centre(shape), maxf(_hull_volume(shape), 1e-6))
	return cs


## The engine's automatic centre of mass ignores where a hull sits inside its shape node, so a piece whose mesh origin is far from
## its geometry (every V2 leg piece) got its mass centre far outside itself and crept across the mat on its own. The centre of
## mass is set explicitly from the hulls instead (volume-weighted over a cluster's members).
var _com_sum := Vector3.ZERO
var _com_w := 0.0


func _add_com(local_centre: Vector3, w: float) -> void:
	_com_sum += local_centre * w
	_com_w += w
	center_of_mass_mode = RigidBody3D.CENTER_OF_MASS_MODE_CUSTOM
	center_of_mass = _com_sum / _com_w


static func _hull_centre(shape: ConvexPolygonShape3D) -> Vector3:
	var pts := shape.points
	if pts.is_empty():
		return Vector3.ZERO
	var b := AABB(pts[0], Vector3.ZERO)
	for v in pts:
		b = b.expand(v)
	return b.get_center()


static func _hull_volume(shape: ConvexPolygonShape3D) -> float:
	var pts := shape.points
	if pts.is_empty():
		return 0.0
	var b := AABB(pts[0], Vector3.ZERO)
	for v in pts:
		b = b.expand(v)
	return b.size.x * b.size.y * b.size.z


func set_held(on: bool) -> void:
	held = on
	freeze = on or anchored
	if on and is_inside_tree():
		global_transform = global_transform    # tell the kinematic body where it is, or it can snap to the origin when woken
	if not on:
		_rest_t = 0.0                            # a stale resting timer used to put a just-released body to sleep in mid-air
		_calm = 0.0
		_released_t = Time.get_ticks_msec() / 1000.0
		if flat_only:
			var y := global_rotation.y
			global_rotation = Vector3(0, y, 0)
			axis_lock_angular_x = true
			axis_lock_angular_z = true
		sleeping = false


func rest() -> void:
	linear_velocity = Vector3.ZERO
	angular_velocity = Vector3.ZERO


## No landing sound for a moment (spawning, restoring a save).
func hush(seconds := 0.6) -> void:
	_quiet_until = Time.get_ticks_msec() / 1000.0 + seconds


var _rest_t := 0.0
var _calm := 0.0
var _released_t := 0.0


func _integrate_forces(state: PhysicsDirectBodyState3D) -> void:
	var v := state.linear_velocity
	if v.length() > MAX_SPEED:
		state.linear_velocity = v.normalized() * MAX_SPEED
	if state.angular_velocity.length() > 16.0:
		state.angular_velocity = state.angular_velocity.normalized() * 16.0
	_speed = v.length()
	var w := state.angular_velocity.length()
	if Time.get_ticks_msec() / 1000.0 - _released_t < 0.6 and not held and not anchored:
		return                                     # just let go: gravity needs a moment to give it speed, never sleep it in the air
	if (kind == "bag" or kind == "manual") and not held and not anchored:
		# loose packaging that has stopped moving is parked (kinematic) until somebody picks it up: it was never really at
		# rest, kept waking everything around it, and costs physics time all session
		_calm += state.step if _speed < 1.2 else -_calm
		if _calm > 1.5:
			_calm = 0.0
			set_deferred("freeze", true)
	if state.get_contact_count() > 0 and _speed < 0.35 and w < 0.9:
		state.linear_velocity = v * 0.82
		state.angular_velocity *= 0.75
		if _speed < 0.3 and w < 0.8:          # resting: stay put (no creeping like on ice), and after half a second stop simulating
			state.linear_velocity = Vector3.ZERO
			state.angular_velocity = Vector3.ZERO
			_rest_t += state.step
			if _rest_t > 0.5 and not held and not anchored:
				_rest_t = 0.0
				set_deferred("sleeping", true)
			return
	elif _speed < 0.05 and w < 0.05 and not held and not anchored:
		# not touching anything the engine reports, yet not moving: it was never going to sleep by itself and kept dozens of
		# bodies simulating (10-15 ms of physics a frame in the pair view). Gravity would give it speed at once if it hung in air.
		_rest_t += state.step
		if _rest_t > 0.6:
			_rest_t = 0.0
			set_deferred("sleeping", true)
		return
	_rest_t = maxf(0.0, _rest_t - state.step)     # a flicker above the limit does not restart the wait


func _on_contact(_other: Node) -> void:
	var now := Time.get_ticks_msec() / 1000.0
	if falling:
		if now - free_at < 0.12:
			return                                 # brushing the runner's neighbours as it comes loose is not a landing
		falling = false
		if not held:
			_quiet_until = now + 0.15
			landed.emit(self, maxf(_speed, 5.0))
		return
	if not held and _speed > 1.2 and now > _quiet_until:
		_quiet_until = now + 0.15
		landed.emit(self, _speed)
