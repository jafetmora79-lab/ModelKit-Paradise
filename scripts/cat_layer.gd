extends SkeletonModifier3D
## Small living movements laid over the supplied cat clips: blinking, looking, ears, tail tip, a paw that bats or is licked.
## Works on the skeleton after the clip of the frame, so nothing in cat/ changes. Driven by RoomCat. Units: the cat's own (1 = 40 cm).

signal hit                                  # the paw touches what it is batting at

const LEG := ["clavicle.%s", "frontLwr.%s", "frontLeg.%s_03", "frontHorselink.%s", "frontToe.%s"]
const BAT_T := 0.85
const FLOOR_Y := -0.36                      # paw on the ground, in skeleton space

var awake := true                           # false: the clip's own eyes and head are left alone (Sleep, Pet, jumps)
var look_at := Vector3.INF                  # world position, INF: nothing special
var grooming := false
var reach := false                          # leaning over something to play with

var _sk: Skeleton3D
var _lids: MeshInstance3D
var _b := {}
var _rng := RandomNumberGenerator.new()
var _last := 0
var _dir := Vector3(0, 0, 1)
var _look_w := 0.0
var _awake_w := 1.0
var _lean := 0.0
var _groom_w := 0.0
var _t := 0.0
var _blink := -1.0                          # seconds into the blink
var _blink_len := 0.2
var _next_blink := 2.0
var _drowsy := 0.0
var _ear := [-1.0, 0.0, 0.0]                # time, side, strength
var _next_ear := 3.0
var _tail := -1.0
var _next_tail := 2.0
var _bat := -1.0
var _bat_side := "R"
var _bat_at := Vector3.ZERO
var _struck := false


func setup(model: Node) -> void:
	_rng.randomize()
	_sk = get_parent() as Skeleton3D
	_lids = model.find_child("Lids", true, false) as MeshInstance3D
	for i in _sk.get_bone_count():
		_b[_sk.get_bone_name(i)] = i


func blink(slow := false) -> void:
	_blink = 0.0
	_blink_len = 1.1 if slow else _rng.randf_range(0.16, 0.26)


## One swipe of a paw at a world position. "L" or "R".
func bat(side: String, at: Vector3) -> void:
	_bat = 0.0
	_bat_side = side
	_bat_at = at
	_struck = false


func batting() -> bool:
	return _bat >= 0.0


func _process_modification() -> void:
	if _sk == null or _b.is_empty():
		return
	var now := Time.get_ticks_usec()
	var dt := clampf((now - _last) / 1000000.0, 0.0, 0.1) * Engine.time_scale if _last > 0 else 0.0
	_last = now
	_t += dt
	_awake_w = move_toward(_awake_w, 1.0 if awake else 0.0, dt * 4.0)
	_lean = move_toward(_lean, 1.0 if reach and awake else 0.0, dt * 2.2)
	_groom_w = move_toward(_groom_w, 1.0 if grooming and awake else 0.0, dt * 2.0)
	if _awake_w > 0.0:
		_paws(dt)
		_head(dt)
		_ears_tail(dt)
	_eyes(dt)


# ------------------------------------------------------------------ eyes

func _eyes(dt: float) -> void:
	if _lids == null or not awake:
		return                                  # asleep, stroked or jumping: the clip closes and opens them
	_next_blink -= dt
	if _next_blink <= 0.0 and _blink < 0.0:
		blink(_rng.randf() < 0.12)
		_next_blink = 0.35 if _rng.randf() < 0.18 else _rng.randf_range(1.8, 7.5)      # now and then twice in a row
		_drowsy = _rng.randf_range(0.15, 0.3) if _rng.randf() < 0.2 else 0.0
	var shut := _drowsy
	if _blink >= 0.0:
		_blink += dt
		var u := _blink / _blink_len
		if u >= 1.0:
			_blink = -1.0
		else:                                   # quick down, a moment shut, slower up
			shut = maxf(shut, smoothstep(0.0, 0.3, u) * (1.0 - smoothstep(0.48, 1.0, u)))
	shut = maxf(shut, _groom_w * 0.6)
	var w := [0.0, 0.0, 0.0, 0.0]               # Quarter, Half, Soft, Shut
	var steps := [[0.0, -1], [0.25, 0], [0.5, 1], [0.75, 2], [1.0, 3]]
	for i in 4:
		if shut <= float(steps[i + 1][0]) or i == 3:
			var f := clampf((shut - float(steps[i][0])) / 0.25, 0.0, 1.0)
			if int(steps[i][1]) >= 0:
				w[steps[i][1]] = 1.0 - f
			w[steps[i + 1][1]] = f
			break
	for i in 4:
		_lids.set_blend_shape_value(i, w[i])


# ------------------------------------------------------------------ head

func _turn(bone: String, q: Quaternion) -> void:
	var i: int = _b[bone]
	var g := _sk.get_bone_global_pose(i)
	g.basis = Basis(q) * g.basis
	_sk.set_bone_global_pose(i, g)


func _head(dt: float) -> void:
	var h := _sk.get_bone_global_pose(_b["head"])
	var ahead := h.basis.z.normalized()
	var want := ahead
	var w := 0.0
	if look_at.is_finite():
		var d := _sk.to_local(look_at) - h.origin
		var yaw := atan2(d.x, d.z)
		if d.length() > 0.05 and absf(yaw) < 2.1:              # not straight behind it
			var pitch := clampf(atan2(d.y, Vector2(d.x, d.z).length()), -0.95, 0.6)
			yaw = clampf(yaw, -1.05, 1.05)
			want = Vector3(sin(yaw) * cos(pitch), sin(pitch), cos(yaw) * cos(pitch))
			w = 1.0
	if _groom_w > 0.0:
		want = want.slerp(Vector3(0.12 if _bat_side == "L" else -0.12, -0.55 + 0.13 * sin(_t * 15.0), 0.8).normalized(), _groom_w)
		w = maxf(w, _groom_w)
	_look_w = move_toward(_look_w, w, dt * 2.5)
	if _dir.angle_to(want) > 0.45 and _blink < 0.0 and _rng.randf() < dt * 3.0:
		blink()                                 # cats often blink as they turn to something else
	_dir = _dir.slerp(want, 1.0 - exp(-dt * 8.0)).normalized()
	var full := _look_w * _awake_w
	if full < 0.01:
		return
	var q := Quaternion.IDENTITY.slerp(Quaternion(ahead, _dir), full)
	_turn("neck1", Quaternion.IDENTITY.slerp(q, 0.4))
	_turn("head", Quaternion.IDENTITY.slerp(q, 0.6))


# ------------------------------------------------------------------ ears and tail

func _ears_tail(dt: float) -> void:
	_next_ear -= dt
	if _next_ear <= 0.0:
		_next_ear = 0.25 if _rng.randf() < 0.3 else _rng.randf_range(2.0, 8.0)
		_ear = [0.0, float(_rng.randi() % 2), _rng.randf_range(0.2, 0.5)]
	if float(_ear[0]) >= 0.0:
		_ear[0] = float(_ear[0]) + dt / 0.24
		if float(_ear[0]) >= 1.0:
			_ear[0] = -1.0
		else:
			var left := float(_ear[1]) > 0.5
			_turn("ear.L" if left else "ear.R", Quaternion(Vector3.UP, sin(float(_ear[0]) * PI) * float(_ear[2]) * (1.0 if left else -1.0)))
	_next_tail -= dt
	if _next_tail <= 0.0:
		_next_tail = _rng.randf_range(0.8, 2.0) if reach else _rng.randf_range(3.0, 9.0)
		_tail = 0.0
	if _tail >= 0.0:
		_tail += dt / 0.8
		if _tail >= 1.0:
			_tail = -1.0
		else:
			var a := sin(_tail * TAU) * sin(_tail * PI) * 0.3
			for n in ["tail_06", "tail4", "tail_08"]:
				_turn(n, Quaternion(Vector3.UP, a))


# ------------------------------------------------------------------ paws

func _toe(side: String) -> Vector3:
	return _sk.get_bone_global_pose(_b["frontToe." + side]).origin


## Turn a bone that points along "from" so that it points along "to", with its hinge along "hinge": no roll creeps in.
func _aim(i: int, from: Vector3, to: Vector3, hinge: Vector3) -> void:
	var z0 := from.normalized()
	var x0 := (Vector3.RIGHT - z0 * z0.x).normalized()
	var z1 := to.normalized()
	var x1 := (hinge - z1 * hinge.dot(z1)).normalized()
	var g := _sk.get_bone_global_pose(i)
	g.basis = Basis(x1, z1.cross(x1), z1) * Basis(x0, z0.cross(x0), z0).inverse() * g.basis
	_sk.set_bone_global_pose(i, g)


## One front leg as a cat's: the shoulder swings, the elbow is a hinge that folds backwards, the wrist only flexes.
## flex: how far the wrist is bent (radians; about 1.2 puts the paw in line with the forearm, more lets it hang); below zero it stays as the clip has it (a planted paw).
func _paw_to(side: String, at: Vector3, flex: float) -> void:
	var s := 1.0 if side == "L" else -1.0
	var ids := LEG.map(func(n: String) -> int: return _b[n % side])
	var paw := _sk.get_bone_global_pose(ids[3]).basis
	var blade := _sk.get_bone_global_pose(ids[0])
	var ahead := clampf((at.z - _sk.get_bone_global_pose(ids[1]).origin.z) * 0.9, 0.0, 0.3) if flex >= 0.0 else 0.0
	blade.basis = Basis(Vector3.RIGHT, -ahead) * blade.basis          # the shoulder blade helps to reach forward
	_sk.set_bone_global_pose(ids[0], blade)
	var up := _sk.get_bone_global_pose(ids[1]).origin
	var elbow := _sk.get_bone_global_pose(ids[2]).origin
	var wrist := _sk.get_bone_global_pose(ids[3]).origin
	var toe := _toe(side)
	var a := up.distance_to(elbow)
	var b := elbow.distance_to(wrist)
	var c := wrist.distance_to(toe)
	var goal := at - (toe - wrist) if flex < 0.0 else at - (at - up).normalized() * c * 0.7
	var way := goal - up
	var d := clampf(way.length(), absf(a - b) + 0.03, (a + b) * 0.985)
	way = way.normalized()
	var pole := Vector3(s * 0.15, -0.45, -1.0)
	pole = (pole - way * pole.dot(way)).normalized()
	var along := (a * a + d * d - b * b) / (2.0 * d)
	var new_elbow := up + way * along + pole * sqrt(maxf(a * a - along * along, 0.0))
	var new_wrist := up + way * d
	var hinge := pole.cross(way).normalized()
	if hinge.x < 0.0:
		hinge = -hinge
	_aim(ids[1], elbow - up, new_elbow - up, hinge)
	elbow = _sk.get_bone_global_pose(ids[2]).origin
	wrist = _sk.get_bone_global_pose(ids[3]).origin
	_aim(ids[2], wrist - elbow, new_wrist - elbow, hinge)
	var g := _sk.get_bone_global_pose(ids[3])
	if flex < 0.0:
		g.basis = paw
		_sk.set_bone_global_pose(ids[3], g)
	else:
		_aim(ids[3], _toe(side) - g.origin, (new_wrist - new_elbow).normalized().rotated(hinge, flex), hinge)


func _paws(dt: float) -> void:
	if _bat >= 0.0:
		_bat += dt / BAT_T
		if _bat >= 0.52 and not _struck:
			_struck = true
			hit.emit()
		if _bat >= 1.0:
			_bat = -1.0
	if _lean <= 0.0 and _groom_w <= 0.0 and _bat < 0.0:
		return
	var stand := {"L": _toe("L"), "R": _toe("R")}
	if _lean > 0.0:                             # the front goes down a little, the paws stay where they were
		for n in ["spine_02", "spine2", "spine_04"]:
			_turn(n, Quaternion(Vector3.RIGHT, 0.12 * smoothstep(0.0, 1.0, _lean)))
		for side in ["L", "R"]:
			if _bat < 0.0 or side != _bat_side:
				_paw_to(side, stand[side], -1.0)
	if _bat >= 0.0:
		var s := 1.0 if _bat_side == "L" else -1.0
		var toy := _sk.to_local(_bat_at)
		toy.y = maxf(toy.y, FLOOR_Y + 0.03)
		var from: Vector3 = stand[_bat_side]
		# picked up with a folded elbow, held over the piece, a quick tap down and across, then drawn back and set down
		var lift := Vector3(from.x + s * 0.01, from.y + 0.11, lerpf(from.z, toy.z, 0.35))
		var over := toy + Vector3(s * 0.05, 0.13, -0.02)
		var after := toy + Vector3(-s * 0.07, 0.0, -0.02)
		var keys := [[0.0, from, 0.0], [0.2, lift, 1.5], [0.4, over, 1.35], [0.52, toy + Vector3.UP * 0.03, 1.0], [0.64, after, 1.25], [0.82, lift, 1.5], [1.0, from, 0.0]]
		for i in keys.size() - 1:
			if _bat <= float(keys[i + 1][0]):
				var u := smoothstep(float(keys[i][0]), float(keys[i + 1][0]), _bat)
				_paw_to(_bat_side, (keys[i][1] as Vector3).lerp(keys[i + 1][1], u), lerpf(keys[i][2], keys[i + 1][2], u))
				break
	elif _groom_w > 0.0:
		var h := _sk.get_bone_global_pose(_b["head"])
		var mouth := h.origin + Vector3(0.03 if _bat_side == "L" else -0.03, -0.13, 0.15 + 0.012 * sin(_t * 15.0))
		var u := smoothstep(0.0, 1.0, _groom_w)
		_paw_to(_bat_side, (stand[_bat_side] as Vector3).lerp(mouth, u), 1.7 * u)
