class_name PhysObj
extends RigidBody3D
## One loose object on the workbench (box, lid, manual, bag, runner, part/sub-assembly, nippers).
## Simple box or convex shapes only. Kinematic while held, rigid when let go.

signal landed(obj: PhysObj, speed: float)

const LAYER_OBJ := 128      # physics layer 8: loose objects
const LAYER_FLOOR := 256    # physics layer 9: the bench
const MAX_SPEED := 14.0

var uid := ""
var kind := "part"
var sound := "tick"
var held := false
var anchored := false       # stays put wherever it is set down: nothing inside can push it about
var flat_only := false      # bags, lid, manual: may only turn about the vertical
var _speed := 0.0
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
	o.continuous_cd = true
	o.contact_monitor = true
	o.max_contacts_reported = 2
	o.freeze_mode = RigidBody3D.FREEZE_MODE_KINEMATIC
	o.body_entered.connect(o._on_contact)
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


## Convex hull of the visible mesh. Collision margin is cut from the engine default (0.04, a visible gap in these units),
## and tiny pieces keep their true hull (no inflated minimum box) so they rest on their real surface.
const MARGIN := 0.004


func add_hull(mesh: Mesh, xf: Transform3D) -> CollisionShape3D:
	var cs := CollisionShape3D.new()
	var bb := mesh.get_aabb()
	var small := minf(bb.size.x, minf(bb.size.y, bb.size.z)) < 0.16
	var shape := mesh.create_convex_shape(true, false)
	shape.margin = MARGIN
	cs.shape = shape
	cs.transform = xf
	add_child(cs)
	return cs


func set_held(on: bool) -> void:
	held = on
	freeze = on or anchored
	if on and is_inside_tree():
		global_transform = global_transform    # tell the kinematic body where it is, or it can snap to the origin when woken
	if not on:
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


func _integrate_forces(state: PhysicsDirectBodyState3D) -> void:
	var v := state.linear_velocity
	if v.length() > MAX_SPEED:
		state.linear_velocity = v.normalized() * MAX_SPEED
	if state.angular_velocity.length() > 16.0:
		state.angular_velocity = state.angular_velocity.normalized() * 16.0
	_speed = v.length()
	if state.get_contact_count() > 0 and _speed < 0.35 and state.angular_velocity.length() < 0.9:
		state.linear_velocity = v * 0.82
		state.angular_velocity *= 0.75
		if _speed < 0.12 and state.angular_velocity.length() < 0.3:      # resting: stay put, no slow creeping like on ice
			state.linear_velocity = Vector3.ZERO
			state.angular_velocity = Vector3.ZERO
			_rest_t += state.step
			if _rest_t > 0.5 and not held and not anchored:
				_rest_t = 0.0
				set_deferred("sleeping", true)     # untouched objects must stop simulating (gravity+depenetration crept them)
			return
	_rest_t = 0.0


func _on_contact(_other: Node) -> void:
	var now := Time.get_ticks_msec() / 1000.0
	if not held and _speed > 1.2 and now > _quiet_until:
		_quiet_until = now + 0.15
		landed.emit(self, _speed)
