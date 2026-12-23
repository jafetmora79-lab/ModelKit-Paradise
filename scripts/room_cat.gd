class_name RoomCat
extends Node
## The optional workshop cat (assets and jump controller in res://cat/, supplied as is). It only lives its life while the
## whole room is on screen; anywhere else it stays put, and it is moved only when the camera cannot see it.
## It never goes through anything: routes are checked before and during a walk, the only kit box it uses is one standing
## back-left on the desk, it jumps out before that box can be moved, and at the bench it only naps on an empty patch there.
## All positions are room centimetres. Child of main, named "RoomCat".

const Companion := preload("res://cat/Companion.gd")
const CatLayer := preload("res://scripts/cat_layer.gd")   # eyes, looking, ears, tail tip and paws over the clips
const SCALE := 40.0                     # 34 cm to the ear tips; also makes the supplied table jump fit the 76 cm desk
const FLOOR := HobbyRoom.FLOOR
const WALK := 30.0                      # cm per second

## Floor spots and the straight, furniture-free walks between them (measured against the room's furniture).
const SPOTS := {
	"bed": Vector2(-190, -40), "left": Vector2(-180, -200), "front": Vector2(-20, -250), "right": Vector2(90, -230),
	"mid": Vector2(80, -152), "low": Vector2(145, -154), "aisle": Vector2(225, -150), "far": Vector2(230, -60),
	"desk_take": Vector2(165, -30), "window": Vector2(180, 25),
}
const LINKS := [["bed", "left"], ["left", "front"], ["front", "right"], ["front", "mid"], ["right", "mid"], ["mid", "low"],
	["low", "aisle"], ["aisle", "far"], ["far", "desk_take"], ["desk_take", "window"]]
const CURL := AABB(Vector3(-21.8, 0, -16.8), Vector3(26.3, 12.9, 34.0))   # the Sleep pose at SCALE, measured
const DESK_LAND := Vector3(87, 0.0, -30)             # the empty right end of the desk, well clear of the mat
const DESK_PAD := AABB(Vector3(58, 0.8, -45), Vector3(64, 30, 30))

const MAT_CM := Rect2(-60, -51.6, 120, 70)            # the cutting mat (room cm: x, depth): the cat walks round it, never on it
const DESK_CM := Rect2(-114, -49, 228, 98)            # where its paws may go
const CELL := 6.0                                     # grid of the way-finding on the desk
const GAPS: Array[float] = [68.0, 58.0, 48.0, 78.0, 88.0, 98.0]         # how far from the middle of the box it can jump in or out
const REACH := 17.0                                   # from the cat's middle to the piece it bats at
const SEATS: Array[Vector2] = [Vector2(74, -24), Vector2(78, -8), Vector2(88, -30), Vector2(80, 8), Vector2(96, -14),
	Vector2(48, 36), Vector2(16, 38), Vector2(-20, 38), Vector2(-50, 36), Vector2(-76, 12), Vector2(-74, -16), Vector2(-82, -34)]
const NAPS: Array[Vector3] = [Vector3(92, 0, -26), Vector3(96, 0, -6), Vector3(82, 0, -34)]

var main: Node3D
var data := {}
var actor: Node3D
var spot := "bed"
var perch := ""                         # "", "box" or "desk"
var pose := &"Idle"
var path: Array[String] = []
var goal := ""                          # what to do on arrival
var rest_left := 4.0
var rng := RandomNumberGenerator.new()

var _props: Node3D
var _layer: CanvasLayer
var _label: Label
var _fade: ColorRect
var _was := ""
var _off_t := 0.0
var _jump_wait := -1.0
var _want_box := false                  # on the way up to the desk for the empty kit box
var _hop := Vector3.ZERO                # where the walk on the desk ends
var _hops: Array[Vector3] = []          # the corners on the way there
var _grid: AStarGrid2D
var _box_in := Vector3.ZERO             # where the jump into the box lands
var _settle := -1.0                     # sitting in the box before curling up
var _check_t := 0.0
var _meow_wait := 20.0
var _stream_wait := 60.0
var _last_perch := 0.0
var _box_at := Vector3.ZERO             # where the box stood when the cat chose it
var _leaving := false                   # waking and jumping out of the box
var _out_wanted := false                # asked out while still in the air
var _out_to := Vector3.ZERO
var _out_wait := 0.0
var _walk_t := 0.0
var layer: SkeletonModifier3D
var _pace := WALK
var _scan: Array[AABB] = []
var _scan_on := false
var _toy: PhysObj                       # the loose piece it is playing with
var _bats := 0
var _bat_wait := 0.0
var _groom_left := 0.0
var _glance := 0.0                      # until it looks at something else
var _glance_at := ""                    # "", "cursor", "player", "about"
var _glance_to := Vector3.ZERO
var auto := true                        # tests turn the behaviour off and drive the cat themselves


static func get_in(m: Node) -> RoomCat:
	return m.get_node_or_null("RoomCat") as RoomCat


static func setup(m: Node3D) -> RoomCat:
	var c := RoomCat.new()
	c.name = "RoomCat"
	c.main = m
	m.add_child(c)
	c.refresh()
	return c


func _ready() -> void:
	rng.randomize()
	_layer = CanvasLayer.new()
	_layer.layer = 20
	add_child(_layer)
	_label = Label.new()
	_label.name = "CatName"
	_label.visible = false
	_label.add_theme_font_override("font", UiStyle.F_HEAD)
	_label.add_theme_font_size_override("font_size", 20)
	_label.add_theme_color_override("font_outline_color", Color(0.04, 0.05, 0.08))
	_label.add_theme_constant_override("outline_size", 6)
	_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_layer.add_child(_label)
	_fade = ColorRect.new()
	_fade.color = Color(0, 0, 0, 0)
	_fade.set_anchors_preset(Control.PRESET_FULL_RECT)
	_fade.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_layer.add_child(_fade)


func room() -> HobbyRoom:
	return main.hub.room


## Re-read the save: adopt, rename, switch off or on again.
func refresh() -> void:
	data = PetData.load_pet()
	var want: bool = data["adopted"] and data["enabled"]
	if want and not is_instance_valid(actor):
		_spawn()
	elif not want and is_instance_valid(actor):
		actor.queue_free()
		actor = null
		_props.queue_free()
		_props = null
		perch = ""
	_label.text = String(data["name"])


func _spawn() -> void:
	_props = _build_props()
	room().add_child(_props)
	actor = Companion.new()
	actor.name = "Cat"
	actor.scale = Vector3.ONE * SCALE
	room().add_child(actor)
	var voice := AudioStreamPlayer3D.new()          # the controller's player, made here so it obeys the effects volume
	voice.bus = "SFX"
	voice.attenuation_model = AudioStreamPlayer3D.ATTENUATION_DISABLED
	voice.panning_strength = 0.4
	actor.add_child(voice)
	actor.set("voice", voice)
	actor.connect("landed", _landed)
	layer = CatLayer.new()
	(actor.find_child("Skeleton3D", true, false) as Skeleton3D).add_child(layer)
	layer.call("setup", actor)
	layer.connect("hit", _paw_hit)
	_place("bed", &"Sleep" if rng.randf() < 0.5 else &"Idle")
	rest_left = rng.randf_range(4.0, 9.0)


# ------------------------------------------------------------------ props

func _mat(c: Color) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = c
	m.roughness = 0.9
	return m


func _part(parent: Node3D, mesh: Mesh, c: Color, at: Vector3) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	mi.material_override = _mat(c)
	mi.position = at
	parent.add_child(mi)
	return mi


## The round cushion bed. (The only box the cat uses is one of the player's own, once it has been emptied.)
func _build_props() -> Node3D:
	var root := Node3D.new()
	root.name = "CatThings"
	var bed: Vector2 = SPOTS["bed"]
	var disc := CylinderMesh.new()
	disc.top_radius = 24.0
	disc.bottom_radius = 26.0
	disc.height = 1.6
	_part(root, disc, Color(0.16, 0.45, 0.50), Vector3(bed.x, FLOOR + 0.8, bed.y))
	var rim := TorusMesh.new()
	rim.inner_radius = 23.0
	rim.outer_radius = 31.0
	_part(root, rim, Color(0.22, 0.24, 0.29), Vector3(bed.x, FLOOR + 3.0, bed.y))
	return root


# ------------------------------------------------------------------ placing and seeing

func _floor_at(id: String) -> Vector3:
	if id == "hop":
		return _hops[0] if not _hops.is_empty() else _hop
	var p: Vector2 = SPOTS[id]
	return Vector3(p.x, FLOOR + (1.6 if id == "bed" else 0.0), p.y)


## Put the cat somewhere without a walk (only ever used off camera, or before it was on screen).
func _place(id: String, how: StringName) -> void:
	_calm()
	perch = ""
	path.clear()
	goal = ""
	_jump_wait = -1.0
	_settle = -1.0
	_want_box = false
	spot = id
	_leaving = false
	_out_wanted = false
	actor.set("jumping", false)
	if id == "box":
		perch = "box"
		spot = "desk_take"
		_curl_up(false)
		return
	actor.position = _floor_at(id)
	actor.rotation = Vector3(0, rng.randf_range(2.2, 4.1), 0)     # roughly towards the player
	pose = how
	actor.call("rest", how)


func _seen(at: Vector3) -> bool:
	var cam: Camera3D = main.get_viewport().get_camera_3d()
	if cam == null:
		return false
	for d in [Vector3(0, 15, 0), Vector3(35, 10, 0), Vector3(-35, 10, 0), Vector3(0, 10, 35), Vector3(0, 10, -35)]:
		if cam.is_position_in_frustum(room().to_global(at + d)):
			return true
	return false


func _in_room() -> bool:
	return main.hub.current == "room" and main.get_node_or_null("CinematicIntro") == null


# ------------------------------------------------------------------ behaviour

func _process(delta: float) -> void:
	if _fade.color.a > 0.0:
		_fade.color.a = maxf(_fade.color.a - delta * 3.0, 0.0)
	if not is_instance_valid(actor) or main.get("hub") == null or FrameBudget.loading:
		_label.visible = false
		return
	var now: String = main.hub.current
	if now != _was:
		_left_room(_was, now)
		_was = now
	_watch(delta)
	_meow_wait -= delta
	_stream_wait -= delta
	_hover()
	_look(delta)
	if actor.get("jumping"):
		return
	if _leaving:
		_out_wait -= delta
		if _out_wait <= 0.0:
			perch = ""
			goal = "boxout"
			if not _leap(_out_to):
				_vacate()
		return
	if _settle >= 0.0:
		_settle -= delta
		if _settle < 0.0:
			if perch == "box":
				_curl_up(true)
			else:
				_nap_here()
		return
	if now == "" and perch == "desk" and pose != &"Sleep":
		_desk_life(delta)                       # awake beside the player's work
		return
	if not _in_room():
		_off_t -= delta
		if _off_t <= 0.0 and auto:
			_off_t = rng.randf_range(12.0, 30.0)
			_move_unseen()
		return
	if _jump_wait >= 0.0:
		_jump_wait -= delta
		if _jump_wait < 0.0:
			_do_jump()
		return
	if not path.is_empty():
		_walk(delta)
		return
	if actor.player.current_animation == "Pet":
		return
	if is_instance_valid(_toy):
		_play(delta)
		return
	if _groom_left > 0.0:
		_groom(delta)
		return
	if not auto or pose == &"Sleep":
		return                                  # no getting-up animation: it wakes only where nobody can see
	rest_left -= delta
	if rest_left <= 0.0:
		_choose()


func _left_room(from: String, to: String) -> void:
	if to == "":
		_at_bench()
		return
	_calm()
	if from != "room":
		return
	path.clear()
	goal = ""
	_want_box = false
	_jump_wait = -1.0
	if _settle >= 0.0:
		_settle = -1.0
		_curl_up(false)
	if not actor.get("jumping"):
		actor.call("travel", 0.0)
	elif actor.position.y > FLOOR:
		_vacate()
	_off_t = rng.randf_range(3.0, 8.0)


## The player sits down to build. The cat may stay asleep in its box or on an empty patch back-left; never in the way.
func _at_bench() -> void:
	_calm()
	path.clear()
	_want_box = false
	_jump_wait = -1.0
	if _leaving or (actor.get("jumping") and goal == "boxjump"):
		return                                  # let the jump finish
	if perch == "box":
		return                                  # _watch looks after it
	goal = ""
	_settle = -1.0
	if actor.get("jumping") or actor.position.y > FLOOR + 20.0:
		if actor.get("jumping") or not _clear(_nap_space(_body_at(), 4.0)):
			if not nap():
				_vacate()
		elif auto and rng.randf() < 0.75:
			actor.call("travel", 0.0)
			_sit_up()                           # stays awake to watch, wash and play
		else:
			_nap_here()
		return
	actor.call("travel", 0.0)
	if auto and rng.randf() < 0.6 and nap() and rng.randf() < 0.7:
		perch = "desk"
		actor.position = Vector3(actor.position.x, 0, actor.position.z)
		actor.rotation = Vector3(0, -PI / 2.0 + rng.randf_range(-0.4, 0.4), 0)
		actor.player.play(&"Sit", 0)
		_sit_up()


## Found asleep on the left of the desk, but only where there is nothing at all.
func nap() -> bool:
	for at in NAPS:
		if _clear(_nap_space(at, 6.0)):
			_fade.color.a = 1.0
			_place("desk_take", &"Idle")
			perch = "desk"
			actor.rotation = Vector3(0, PI / 2.0, 0)
			actor.position = at - Basis(Vector3.UP, PI / 2.0) * Vector3(CURL.get_center().x, 0, CURL.get_center().z)
			pose = &"Sleep"
			actor.player.play(&"Sleep", 0)
			return true
	return false


func _nap_here() -> void:
	if not _clear(_nap_space(actor.position, 4.0)):
		_vacate()
		return
	pose = &"Sleep"
	actor.player.play(&"Sleep", 1.2)


func _nap_space(at: Vector3, margin: float) -> AABB:
	return AABB(Vector3(at.x - 18.0 - margin, 0.8, at.z - 15.0 - margin), Vector3(36.0 + margin * 2.0, 34.0, 30.0 + margin * 2.0))


## The middle of the body: the curled pose lies to one side of the actor's origin.
func _body_at() -> Vector3:
	if pose != &"Sleep":
		return actor.position
	var mid := CURL.get_center()
	return actor.position + Basis(Vector3.UP, actor.rotation.y) * Vector3(mid.x, 0, mid.z)


## Everything that could make the cat's place unsafe, looked at often and at once while something is in the player's hand.
func _watch(delta: float) -> void:
	_check_t -= delta
	var held: bool = main.wf != null and main.wf.get("_held") != null
	if _check_t > 0.0 and not held:
		return
	_check_t = 0.2
	if perch == "box" and not _leaving and not actor.get("jumping"):
		if _box_moved():
			_vacate()                           # shoved, reset or gone from under it
		elif not box_ready():
			ask_out()                           # something is on its way in
	elif perch == "desk" and not _leaving and not actor.get("jumping") and main.hub.current == "":
		if pose != &"Sleep":
			var at := actor.position
			if not _clear(AABB(Vector3(at.x - 7.0, 0.8, at.z - 7.0), Vector3(14, 26, 14))):
				_vacate()
		elif not _clear(_nap_space(_body_at(), 4.0)):
			_vacate()


func _box_moved() -> bool:
	return main.wf == null or main.wf.box == null or room().to_local(main.wf.box.global_position).distance_to(_box_at) > 2.0


## True while the box must not be moved: the cat is in it, or on the way in or out.
func holds_box() -> bool:
	return is_instance_valid(actor) and (perch == "box" or _leaving or (actor.get("jumping") and goal == "boxjump"))


## The player wants the box: wake, stand in the middle of it and jump out to clear desk. Nowhere clear: a blink to bed.
func ask_out() -> void:
	if not is_instance_valid(actor) or _leaving:
		return
	if actor.get("jumping"):
		_out_wanted = goal == "boxjump"
		return
	if perch != "box":
		return
	if _box_moved() or not _find_landing():
		_vacate()
		return
	_leaving = true
	_settle = -1.0
	_out_wait = 0.9
	pose = &"Idle"
	var mid := _box_floor()
	var face := atan2(_out_to.x - mid.x, _out_to.z - mid.z)
	var tw := create_tween().set_parallel()
	tw.tween_property(actor, "position", mid, 0.6)
	tw.tween_property(actor, "rotation:y", actor.rotation.y + angle_difference(actor.rotation.y, face), 0.6)
	actor.player.play(&"Idle", 0.5)


func _find_landing() -> bool:
	var mid := _box_floor()
	_scan_desk()
	_scan_on = false
	for gap in GAPS:
		for deg in range(0, 360, 20):
			var t := Vector2(mid.x, mid.z) + Vector2.from_angle(deg_to_rad(deg)) * gap
			if DESK_CM.has_point(t) and off_mat(t) and _flight_clear(t, Vector2(mid.x, mid.z)) and _clear(AABB(Vector3(t.x - 11.0, 0.8, t.y - 11.0), Vector3(22, 30, 22))):
				_out_to = Vector3(t.x, 0.0, t.y)
				return true
	return false


func _vacate() -> void:
	_fade.color.a = 1.0
	_place("bed", &"Idle")


## Elsewhere the cat changes place or dozes off, but only if neither end of the change is in view.
func _move_unseen() -> void:
	var r := rng.randf()
	var to := "bed" if r < 0.45 else ("box" if r < 0.7 else (["window", "right", "mid", "front", "left"] as Array)[rng.randi() % 5] as String)
	if to == "box" and (main.hub.current == "" or not box_ready()):
		to = "bed"
	if perch == "box" and to == "box":
		return
	if main.hub.current == "" and rng.randf() < 0.4:
		for at in NAPS:
			if not _seen(actor.position) and not _seen(at) and nap():
				_fade.color.a = 0.0
				if rng.randf() < 0.6:
					actor.rotation = Vector3(0, -PI / 2.0 + rng.randf_range(-0.4, 0.4), 0)
					_sit_up()                   # come to see what the player is doing
				return
	var there := _box_floor() if to == "box" else _floor_at(to)
	if _seen(actor.position) or _seen(there):
		return
	var how := &"Sleep" if to == "bed" and rng.randf() < 0.75 else (&"Sit" if rng.randf() < 0.5 else &"Idle")
	_place(to, how)


func _choose() -> void:
	if perch == "desk":
		_desk_choose()
		return
	if perch != "":                             # up in the carton or on the desk: it settles there
		pose = &"Sit" if pose == &"Idle" else &"Idle"
		actor.call("rest", pose)
		rest_left = rng.randf_range(15.0, 35.0)
		return
	_last_perch -= 1.0
	var options := {"sit": 4.0, "stay": 2.0, "wander": 2.5, "approach": 1.0, "window": 1.2, "desk": 1.0, "wash": 1.6, "patrol": 0.8}
	if box_ready():
		options["box"] = 1.4
	var total := 0.0
	for k in options:
		total += options[k]
	var r := rng.randf() * total
	for k in options:
		r -= options[k]
		if r <= 0.0:
			command(k)
			return


## One thing to do: sit, stay, wander, approach, window, box, desk.
func command(what: String) -> void:
	if not is_instance_valid(actor) or actor.get("jumping") or perch != "":
		return
	_calm()
	rest_left = rng.randf_range(6.0, 16.0) if rng.randf() < 0.35 else rng.randf_range(14.0, 34.0)
	match what:
		"wash":
			_wash()
		"patrol":
			_go((["left", "right", "aisle"] as Array)[rng.randi() % 3] as String, "patrol")
		"sit":
			_face_player()
			pose = &"Sit"
			actor.call("rest", &"Sit")
		"stay":
			pose = &"Idle"
			actor.call("rest", &"Idle")
		"wander":
			var to := (["bed", "left", "front", "right", "mid", "window", "far"] as Array)[rng.randi() % 7] as String
			_go(to, "sit" if rng.randf() < 0.6 else "idle")
		"approach":
			_go("front", "greet")
		"window":
			_go("window", "window")
		"box":
			if box_ready():
				_want_box = true
				_go("desk_take", "desk")
		"desk":
			_go("desk_take", "desk")


func _go(to: String, then: String) -> void:
	goal = then
	_pace = WALK * rng.randf_range(0.75, 1.45)
	path.clear()
	# breadth first over a dozen spots, once per walk
	var from := {spot: ""}
	var queue: Array[String] = [spot]
	while not queue.is_empty():
		var a: String = queue.pop_front()
		for l in LINKS:
			for pair in [[l[0], l[1]], [l[1], l[0]]]:
				if pair[0] == a and not from.has(pair[1]):
					from[pair[1]] = a
					queue.append(pair[1])
	var at := to
	while at != spot and from.has(at):
		path.push_front(at)
		at = from[at]
	pose = &"Idle"
	var a := actor.position
	for id in path:
		var b := _floor_at(id)
		if not _clear_way(a, b):
			_stop()                             # something lies on the way: stay where it is
			return
		a = b
	if path.is_empty():
		_arrive()


func _stop() -> void:
	path.clear()
	goal = ""
	_want_box = false
	rest_left = rng.randf_range(6.0, 12.0)
	actor.call("travel", 0.0)
	actor.call("rest", &"Idle")
	pose = &"Idle"


func _clear_way(a: Vector3, b: Vector3) -> bool:
	var steps := maxi(int(a.distance_to(b) / 8.0), 1)
	var low := 0.8 if a.y > FLOOR + 20.0 else 4.0      # over the rug, but not over anything lying on it
	for i in range(1, steps + 1):
		var p := a.lerp(b, float(i) / steps)
		if not _clear(AABB(Vector3(p.x - 7.0, p.y + low, p.z - 7.0), Vector3(14, 20, 14))):
			return false
	return true


func _walk(delta: float) -> void:
	var target := _floor_at(path[0])
	_walk_t -= delta
	if _walk_t <= 0.0:
		_walk_t = 0.2
		if not _clear_way(actor.position, actor.position + (target - actor.position).limit_length(24.0)):
			_stop()
			return
	var d := target - actor.position
	var flat := Vector2(d.x, d.z)
	var want := atan2(flat.x, flat.y)
	actor.rotation.y = rotate_toward(actor.rotation.y, want, delta * 2.6)
	if absf(angle_difference(actor.rotation.y, want)) > 0.5:
		actor.call("travel", _pace * 0.5 / Workbench.KIT_SCALE)        # turning on the spot, paws still stepping
		return
	var step := minf(_pace * delta, flat.length())
	actor.position += d.normalized() * step if flat.length() > 0.01 else Vector3.ZERO
	actor.call("travel", _pace / Workbench.KIT_SCALE)
	if flat.length() - step <= 0.5:
		actor.position = target
		spot = path.pop_front()
		if spot == "hop":
			_hops.pop_front()
			spot = "desk_take"
		if path.is_empty():
			_arrive()


func _arrive() -> void:
	actor.call("travel", 0.0)
	match goal:
		"boxjump", "desk":
			_jump_wait = 1.3                    # turn to face the jump, settle in Idle, then go
			var to := _box_in if goal == "boxjump" else DESK_LAND
			var face := atan2(to.x - actor.position.x, to.z - actor.position.z)
			create_tween().tween_method(func(a: float):
				if is_instance_valid(actor) and _jump_wait >= 0.0:
					actor.rotation.y = a, actor.rotation.y, actor.rotation.y + angle_difference(actor.rotation.y, face), 0.6)
			actor.call("rest", &"Idle")
			return
		"play":
			goal = ""
			spot = "desk_take"
			_start_play()
			return
		"seat":
			goal = ""
			spot = "desk_take"
			_face_to(Vector3(rng.randf_range(-20, 20), 0, rng.randf_range(-30, 0)))
			_sit_up()
			return
		"patrol":                               # a look round, then on to somewhere else
			pose = &"Idle"
			rest_left = rng.randf_range(1.5, 4.0)
		"sit":
			_face_player()
			pose = &"Sit"
		"window":
			actor.rotation.y = 0.0
			pose = &"Sit"
		"greet":
			_face_player()
			pose = &"Sit"
			if rng.randf() < 0.7:
				meow()
		_:
			pose = &"Idle"
	goal = ""
	actor.call("rest", pose)


# ------------------------------------------------------------------ awake on the desk: watching, washing, playing

func _calm() -> void:
	_toy = null
	_groom_left = 0.0
	if layer != null and is_instance_valid(layer):
		layer.set("reach", false)
		layer.set("grooming", false)


func _sit_up() -> void:
	pose = &"Sit"
	actor.call("rest", &"Sit")
	rest_left = rng.randf_range(3.0, 9.0)


func _face_to(at: Vector3) -> void:
	var want := atan2(at.x - actor.position.x, at.z - actor.position.z)
	create_tween().tween_property(actor, "rotation:y", actor.rotation.y + angle_difference(actor.rotation.y, want), 0.45)


func _desk_life(delta: float) -> void:
	if _jump_wait >= 0.0:
		_jump_wait -= delta
		if _jump_wait < 0.0:
			_do_jump()
	elif not path.is_empty():
		_walk(delta)
	elif is_instance_valid(_toy):
		_play(delta)
	elif _groom_left > 0.0:
		_groom(delta)
	elif auto:
		rest_left -= delta
		if rest_left <= 0.0:
			_desk_choose()


func _desk_choose() -> void:
	_calm()
	var r := rng.randf()
	if rng.randf() < 0.12 and box_ready() and main.wf.get("_held") == null and _takeoff():
		goal = "boxjump"                        # a box is a box
		return
	if r < 0.55 and play():
		return
	if r < 0.7:
		_wash()
	elif r < 0.82 and _seat():
		return
	elif r < 0.9 and main.hub.current == "" and _clear(_nap_space(actor.position, 4.0)):
		_nap_here()
	elif r < 0.95:
		pose = &"Idle"
		actor.call("rest", &"Idle")
		rest_left = rng.randf_range(3.0, 8.0)
	else:
		_sit_up()


func _wash() -> void:
	_sit_up()
	_groom_left = rng.randf_range(3.5, 8.0)
	layer.set("_bat_side", "L" if rng.randf() < 0.5 else "R")


func _groom(delta: float) -> void:
	_groom_left -= delta
	layer.set("grooming", _groom_left > 0.5)
	if _groom_left <= 0.0:
		rest_left = rng.randf_range(3.0, 10.0)


## Somewhere else round the mat.
func _seat() -> bool:
	var here := Vector2(actor.position.x, actor.position.z)
	_map_desk()
	var seats := SEATS.duplicate()
	for k in seats.size():
		var at: Vector2 = seats.pop_at(rng.randi() % seats.size())
		if at.distance_to(here) > 12.0 and _route_to_any([at] as Array[Vector2]):
			goal = "seat"
			return true
	return false


## A loose piece nobody is using: lying still on the desk, not in a tray or box, not held, not just put down, not under the pointer.
func _idle_piece(o: PhysObj) -> bool:
	var wf: Workbench = main.wf
	if not is_instance_valid(o) or o.kind != "part" or not o.is_visible_in_tree() or o.held or o.anchored or o == wf._held or o.has_meta("stowed") or o.has_meta("binned"):
		return false
	if Time.get_ticks_msec() / 1000.0 - maxf(o._released_t, o.free_at) < 5.0 or wf._container_under(o.global_position, o) != null:
		return false
	var size := wf._bounds_of(o).size * Workbench.KIT_SCALE
	if maxf(size.x, maxf(size.y, size.z)) > 15.0 or absf(room().to_local(o.global_position).y) > 9.0:
		return false
	var cam: Camera3D = main.get_viewport().get_camera_3d()
	return cam == null or cam.unproject_position(o.global_position).distance_to(main.get_viewport().get_mouse_position()) > 70.0


## Only while the player is at the open bench or cutting (or looking at the room): never in the close-up views of joining and inspecting.
func _may_play() -> bool:
	var wf: Workbench = main.wf
	return wf != null and (_in_room() or (main.hub.current == "" and (wf.mode == "bench" or wf.mode == "cut") and wf.focus_build.active() == null))


## Walk up to an unused piece and bat at it. False if there is none it can get to.
func play() -> bool:
	if perch != "desk" or not _may_play():
		return false
	var here := Vector2(actor.position.x, actor.position.z)
	var near := []
	for o in main.wf._objs.values():
		if o is PhysObj and _idle_piece(o):
			var p := room().to_local(o.global_position)
			var at := Vector2(p.x, p.z)
			if DESK_CM.grow(6.0).has_point(at) and not MAT_CM.grow(4.0 - REACH).has_point(at):      # in reach from beside the mat
				near.append([here.distance_to(at) * rng.randf_range(0.5, 1.6), o, at])
	near.sort_custom(func(a, b): return a[0] < b[0])
	if near.is_empty():
		return false
	_map_desk()
	for e in near.slice(0, 6):
		var stands: Array[Vector2] = []
		for deg in range(0, 360, 30):
			stands.append(e[2] + Vector2.from_angle(deg_to_rad(deg)) * REACH)
		if _route_to_any(stands):
			goal = "play"
			_toy = e[1]
			return true
	return false


func _start_play() -> void:
	if not is_instance_valid(_toy):
		_sit_up()
		return
	pose = &"Sit"
	actor.call("rest", &"Sit")
	_face_to(room().to_local(_toy.global_position))
	_bats = rng.randi_range(2, 6)
	_bat_wait = rng.randf_range(0.9, 1.8)


func _play(delta: float) -> void:
	var at := room().to_local(_toy.global_position) if is_instance_valid(_toy) else Vector3.INF
	var far := Vector2(at.x - actor.position.x, at.z - actor.position.z).length()
	if not _may_play() or _toy.held or _toy == main.wf._held or not _toy.is_visible_in_tree() or far > REACH + 7.0 or (_bats <= 0 and not layer.call("batting")):
		_calm()
		rest_left = rng.randf_range(0.5, 2.0) if rng.randf() < 0.4 else rng.randf_range(3.0, 10.0)      # often straight after it
		return
	layer.set("reach", true)
	_bat_wait -= delta
	if _bat_wait > 0.0 or layer.call("batting"):
		return
	_bats -= 1
	_bat_wait = 0.75 if rng.randf() < 0.35 else rng.randf_range(1.1, 2.8)      # a quick second swipe, or a good stare first
	var side := actor.to_local(_toy.global_position).x
	layer.call("bat", "L" if side + rng.randf_range(-0.04, 0.04) > 0.0 else "R", _toy.global_position)
	_face_to(at)


## The paw has reached the piece: a small real push, never off the mat and never while the player has it.
func _paw_hit() -> void:
	if not is_instance_valid(_toy) or _toy.held or _toy == main.wf._held or _toy.freeze:
		return
	var s := -1.0 if layer.get("_bat_side") == "L" else 1.0
	var push: Vector3 = actor.global_basis.x.normalized() * s * rng.randf_range(0.5, 1.0) + actor.global_basis.z.normalized() * rng.randf_range(-0.35, 0.45)
	var p := _toy.global_position
	var mat := Workbench.MAT.grow(-2.5)
	if (p.x > mat.end.x and push.x > 0.0) or (p.x < mat.position.x and push.x < 0.0):
		push.x = -push.x
	if (p.z > mat.end.y and push.z > 0.0) or (p.z < mat.position.y and push.z < 0.0):
		push.z = -push.z
	_toy.sleeping = false
	_toy.linear_velocity = Vector3(push.x, 0.12, push.z) * rng.randf_range(6.0, 10.0)
	_toy.angular_velocity = Vector3(0, rng.randf_range(-6.0, 6.0), 0)
	main.wf.sounds.play("tick", -12.0, rng.randf_range(0.95, 1.2))


## What the eyes are on: its toy, the piece in the player's hand, the pointer, the player, or something only a cat sees.
func _look(delta: float) -> void:
	if layer == null:
		return
	var clip: StringName = actor.player.current_animation
	layer.set("awake", not actor.get("jumping") and clip != &"Sleep" and clip != &"Pet")
	var cam: Camera3D = main.get_viewport().get_camera_3d()
	var to := Vector3.INF
	_glance -= delta
	if _glance <= 0.0:
		_glance = rng.randf_range(0.7, 4.5)
		var r := rng.randf()
		_glance_at = "cursor" if r < 0.35 else ("player" if r < 0.5 else ("about" if r < 0.85 else ""))
		_glance_to = Vector3(rng.randf_range(-1.6, 1.6), rng.randf_range(-0.2, 1.1), 1.5)
		if _glance_at == "player" and rng.randf() < 0.5:
			layer.call("blink", true)           # the slow blink of a cat that likes you
	var held: Variant = main.wf.get("_held") if main.wf != null else null
	if is_instance_valid(_toy):
		to = _toy.global_position
	elif not path.is_empty():
		to = Vector3.INF if _glance_at != "about" else actor.to_global(_glance_to)
	elif held != null and is_instance_valid(held) and _glance_at != "":
		to = (held as Node3D).global_position
	elif cam != null and _glance_at == "cursor":
		var depth := maxf(1.0, -cam.to_local(actor.global_position).z - 4.0)
		to = cam.project_position(main.get_viewport().get_mouse_position(), depth)
	elif cam != null and _glance_at == "player":
		to = cam.global_position
	elif _glance_at == "about":
		to = actor.to_global(_glance_to)
	layer.set("look_at", to)


func _face_player() -> void:
	var cam: Camera3D = main.get_viewport().get_camera_3d()
	if cam == null:
		return
	var c := room().to_local(cam.global_position)
	var want := atan2(c.x - actor.position.x, c.z - actor.position.z)
	var from := actor.rotation.y
	create_tween().tween_property(actor, "rotation:y", from + angle_difference(from, want), 0.7)


## Nothing but the desk itself may be where the cat lands (parts, tools, trays, models all count).
func desk_clear() -> bool:
	return _clear(DESK_PAD)


## Look round the desk once and use that for the many checks of one decision (cheaper than going through the scene each time).
func _scan_desk() -> void:
	_scan.clear()
	var inv := room().global_transform.affine_inverse()
	var stack: Array[Node] = [main]
	while not stack.is_empty():
		var n: Node = stack.pop_back()
		if n == actor or n == _props or n == room().get_node_or_null("workbench_body"):
			continue
		if n is VisualInstance3D and not (n is Light3D) and not (n is Label3D) and (n as Node3D).is_visible_in_tree():
			var b: AABB = inv * (n as Node3D).global_transform * (n as VisualInstance3D).get_aabb()
			if b.size.x < 150.0 and b.size.z < 150.0 and b.end.y > 0.0:
				_scan.append(b)
		stack.append_array(n.get_children())
	_scan_on = true


## Is this room-space volume free of everything that could be knocked over or walked through?
func _clear(space: AABB) -> bool:
	if _scan_on:
		return not _scan.any(func(b: AABB) -> bool: return b.intersects(space))
	var inv := room().global_transform.affine_inverse()
	var stack: Array[Node] = [main]
	while not stack.is_empty():
		var n: Node = stack.pop_back()
		if n == actor or n == _props or n == room().get_node_or_null("workbench_body"):
			continue
		if n is VisualInstance3D and not (n is Light3D) and not (n is Label3D) and (n as Node3D).is_visible_in_tree():
			var b: AABB = inv * (n as Node3D).global_transform * (n as VisualInstance3D).get_aabb()
			if b.size.x < 150.0 and b.size.z < 150.0 and b.intersects(space):
				return false
		stack.append_array(n.get_children())
	return true


# ------------------------------------------------------------------ the player's emptied kit box

## The bench box, but only once it is truly empty and the cat fits it as it is. Nothing is resized or replaced.
func box_ready() -> bool:
	var wf: Workbench = main.wf
	if wf == null or wf.box == null or not wf.box.is_visible_in_tree() or wf.lid_on or not wf.box.booklet_taken:
		return false
	var box: BoxScene = wf.box
	for i in box.bags_def.size():
		var state := String(box.bag_state[i])
		if state == "box" or (state == "torn" and (box.bag_out[i] as Array).size() < (box._bag_proxies[i] as Array).size()):
			return false
	if box.global_basis.y.normalized().y < 0.99 or absf(_box_floor().y) > 3.0:
		return false                            # tipped over, or not standing on the desk
	if not _box_place_ok():
		return false                            # on the mat it is in use; half off the desk it is not safe
	# size: the curled cat along the long side, and a rim low enough to jump over
	var unit := box.global_basis.x.length() / room().global_basis.x.length()      # box units to room cm
	var inner := Vector2(box.box_w - 2.0 * BoxScene.WALL, box.box_d - 2.0 * BoxScene.WALL) * unit
	var curl := CURL
	if curl.size.z > maxf(inner.x, inner.y) or curl.size.x > minf(inner.x, inner.y) or box.box_h * unit > 22.0:
		return false
	# contents: anything at all showing between the walls counts
	var room_in := AABB(Vector3(-box.box_w / 2.0 + 0.35, BoxScene.WALL + 0.12, -box.box_d / 2.0 + 0.35),
		Vector3(box.box_w - 0.7, box.box_h, box.box_d - 0.7))
	var back := box.global_transform.affine_inverse()
	var stack: Array[Node] = [main]
	while not stack.is_empty():
		var n: Node = stack.pop_back()
		if n == actor or n == room().get_node_or_null("workbench_body"):
			continue
		if n is VisualInstance3D and not (n is Light3D) and not (n is Label3D) and (n as Node3D).is_visible_in_tree() \
				and not (n is MeshInstance3D and n.get_parent() == box):          # the box's own cardboard
			var b: AABB = back * (n as Node3D).global_transform * (n as VisualInstance3D).get_aabb()
			if b.size.x < 60.0 and b.size.z < 60.0 and b.intersects(room_in):
				return false
		stack.append_array(n.get_children())
	return true


## Anywhere on the desk will do, as long as the box is not on the mat (a corner over its edge is let pass).
func _box_place_ok() -> bool:
	var box: BoxScene = main.wf.box
	var b: AABB = room().global_transform.affine_inverse() * box.global_transform * AABB(Vector3(-box.box_w / 2.0, 0, -box.box_d / 2.0), Vector3(box.box_w, box.box_h, box.box_d))
	var foot := Rect2(b.position.x, b.position.z, b.size.x, b.size.z)
	return foot.intersection(MAT_CM).get_area() < foot.get_area() * 0.15 and Rect2(-120, -55, 240, 110).encloses(foot)


func _box_floor() -> Vector3:
	var box: BoxScene = main.wf.box
	return room().to_local(box.to_global(Vector3(0, BoxScene.WALL + 0.05, 0)))


## Sit has done: turn along the box's long side, centre the curled body and go to sleep (eyes closed for the whole clip).
func _curl_up(slowly: bool) -> void:
	var box: BoxScene = main.wf.box
	var long_axis := room().global_basis.inverse() * box.global_basis.x
	var yaw := atan2(long_axis.x, long_axis.z)
	if slowly and absf(angle_difference(actor.rotation.y, yaw)) > PI / 2.0:
		yaw += PI
	yaw = actor.rotation.y + angle_difference(actor.rotation.y, yaw) if slowly else yaw
	var mid := CURL.get_center()
	_box_at = room().to_local(box.global_position)
	var at := _box_floor() - Basis(Vector3.UP, yaw) * Vector3(mid.x, 0, mid.z)
	pose = &"Sleep"
	if slowly:
		var tw := create_tween().set_parallel().set_trans(Tween.TRANS_SINE)
		tw.tween_property(actor, "rotation:y", yaw, 1.2)
		tw.tween_property(actor, "position", at, 1.2)
		actor.player.play(&"Sleep", 1.2)
	else:
		actor.rotation = Vector3(0, yaw, 0)
		actor.position = at
		actor.player.play(&"Sleep", 0)


## A clear spot one jump from the box that the cat can walk to round the mat. Sets the way there.
func _takeoff() -> bool:
	var inside := _box_floor()
	_box_in = inside
	_box_at = room().to_local(main.wf.box.global_position)
	_map_desk()
	for gap in GAPS:
		var spots: Array[Vector2] = []
		for deg in range(0, 360, 10):
			var t := Vector2(inside.x, inside.z) + Vector2.from_angle(deg_to_rad(deg)) * gap
			if DESK_CM.has_point(t) and off_mat(t) and _flight_clear(t, Vector2(inside.x, inside.z)):
				spots.append(t)
		if _route_to_any(spots):
			return true
	return false


## The supplied level jump, also over a slightly shorter gap than the pack's own check allows.
func _leap(to: Vector3) -> bool:
	if actor.get("jumping") or actor.player.current_animation != &"Idle":
		return false
	var at := room().to_global(to)
	var unit: float = actor.global_basis.z.length()
	actor.set("departure", actor.global_position)
	actor.set("destination", at)
	actor.look_at(Vector3(at.x, actor.global_position.y, at.z), Vector3.UP, true)
	actor.set("lift", unit * 0.81)
	actor.set("jump_clip", &"JumpBox")
	actor.set("jumping", true)
	actor.player.play(&"JumpBox", 0.10)
	return true


# ------------------------------------------------------------------ finding a way on the desk

static func off_mat(p: Vector2) -> bool:
	return not MAT_CM.grow(4.0).has_point(p)


## What is free on the desk right now: a coarse grid without the mat and without anything a cat would bump into.
func _map_desk() -> void:
	_scan_desk()
	_scan_on = false
	_grid = AStarGrid2D.new()
	_grid.region = Rect2i(-19, -8, 39, 17)
	_grid.cell_size = Vector2(CELL, CELL)
	_grid.diagonal_mode = AStarGrid2D.DIAGONAL_MODE_ONLY_IF_NO_OBSTACLES
	_grid.update()
	for x in range(-19, 20):
		for z in range(-8, 9):
			if not off_mat(Vector2(x, z) * CELL):
				_grid.set_point_solid(Vector2i(x, z))
	for b in _scan:
		if b.position.y > 22.0 or b.end.y < 0.8:
			continue
		var r := Rect2(b.position.x, b.position.z, b.size.x, b.size.z).grow(8.0)
		for x in range(maxi(ceili(r.position.x / CELL), -19), mini(floori(r.end.x / CELL), 19) + 1):
			for z in range(maxi(ceili(r.position.y / CELL), -8), mini(floori(r.end.y / CELL), 8) + 1):
				_grid.set_point_solid(Vector2i(x, z))


## Nothing in the air between the desk and the box (needs a fresh _scan). Works for jumps out as well.
func _flight_clear(t: Vector2, box_at: Vector2) -> bool:
	for i in range(2, 10):
		var u := i / 10.0
		var p := t.lerp(box_at, u)
		if p.distance_to(box_at) < 32.0:
			break
		var body := AABB(Vector3(p.x - 6.0, 128.0 * u * (1.0 - u), p.y - 6.0), Vector3(12, 18, 12))
		if _scan.any(func(b: AABB) -> bool: return b.intersects(body)):
			return false
	return true


func _spot_free(t: Vector2) -> bool:
	var body := AABB(Vector3(t.x - 7.5, 0.8, t.y - 7.5), Vector3(15, 21, 15))
	return not _scan.any(func(b: AABB) -> bool: return b.intersects(body))


func _free_cell(p: Vector2, spread := 0) -> Vector2i:
	var c := Vector2i((p / CELL).round())
	var best := Vector2i(999, 0)
	for x in range(-spread, spread + 1):
		for z in range(-spread, spread + 1):
			var d := c + Vector2i(x, z)
			if _grid.is_in_boundsv(d) and not _grid.is_point_solid(d) and (best.x == 999 or Vector2(d - c).length() < Vector2(best - c).length()):
				best = d
	return best


## Walk to the nearest of these places that can be reached (nearest by the way there, not as the crow flies).
func _route_to_any(spots: Array[Vector2]) -> bool:
	var from := _free_cell(Vector2(actor.position.x, actor.position.z), 2)
	if from.x == 999:
		return false
	var best: Array[Vector2i] = []
	var goal_at := Vector2.ZERO
	for t in spots:
		if not DESK_CM.has_point(t) or not off_mat(t):
			continue
		var to := _free_cell(t)
		if to.x == 999 or not _spot_free(t):
			continue
		var way := _grid.get_id_path(from, to)
		if not way.is_empty() and (best.is_empty() or way.size() < best.size()):
			best = way
			goal_at = t
	if best.is_empty():
		return false
	_hops.clear()
	for i in range(1, best.size() - 1):         # only the corners
		if best[i] - best[i - 1] != best[i + 1] - best[i]:
			_hops.append(Vector3(best[i].x * CELL, 0.0, best[i].y * CELL))
	_hop = Vector3(goal_at.x, 0.0, goal_at.y)
	_hops.append(_hop)
	path.clear()
	for h in _hops:
		path.append("hop")
	pose = &"Idle"
	_pace = WALK * rng.randf_range(0.7, 1.1)
	return true


func _do_jump() -> void:
	var what := goal
	var to := _box_in if what == "boxjump" else DESK_LAND
	var safe: bool = (_in_room() or (main.hub.current == "" and what == "boxjump")) and (box_ready() and not _box_moved() and main.wf.get("_held") == null if what == "boxjump" else desk_clear())
	if not safe or not (_leap(to) if what == "boxjump" else actor.call("jump_to", room().to_global(to), true)):
		goal = ""
		_want_box = false
		rest_left = rng.randf_range(6.0, 12.0)


func _landed() -> void:
	var what := goal
	goal = ""
	_react(false)
	if what == "boxjump":
		perch = "box"
		pose = &"Sit"
		actor.call("rest", &"Sit")
		_settle = 2.5
		if _out_wanted or _box_moved():
			_out_wanted = false
			ask_out()
		return
	if what == "boxout":
		_leaving = false
		perch = "desk"
		spot = "desk_take"
		pose = &"Idle"
		actor.call("rest", &"Idle")
		rest_left = rng.randf_range(10.0, 20.0)
		if main.hub.current == "":
			_settle = 2.5                       # at the bench it lies down where it landed, if that patch is empty
		return
	perch = "desk"
	pose = &"Idle"
	rest_left = rng.randf_range(10.0, 20.0)
	if _want_box:
		_want_box = false
		if box_ready() and _takeoff():
			goal = "boxjump"
			spot = "desk_take"


# ------------------------------------------------------------------ the player

func screen_at() -> Vector2:
	return main.get_viewport().get_camera_3d().unproject_position(room().to_global(actor.position + Vector3(0, 18, 0)))


func _under(pos: Vector2) -> bool:
	if not is_instance_valid(actor) or not _in_room():
		return false
	var cam: Camera3D = main.get_viewport().get_camera_3d()
	var mid := room().to_global(actor.position + Vector3(0, 18, 0))
	if cam.is_position_behind(mid):
		return false
	var radius := cam.unproject_position(mid + cam.global_basis.x * 24.0 / Workbench.KIT_SCALE).distance_to(cam.unproject_position(mid))
	return cam.unproject_position(mid).distance_to(pos) <= maxf(radius, 18.0)


func _hover() -> void:
	var on: bool = _under(main.get_viewport().get_mouse_position()) and not main.hub.over_panel(main.get_viewport().get_mouse_position())
	_label.visible = on
	if on:
		var p := screen_at()
		_label.reset_size()
		_label.position = p - Vector2(_label.size.x / 2.0, 58)


## A click on the cat. True if it was one.
func click(pos: Vector2) -> bool:
	if not _under(pos):
		return false
	pet()
	return true


func pet() -> void:
	if not is_instance_valid(actor) or actor.get("jumping"):
		return
	if _leaving:
		return
	_calm()
	path.clear()
	goal = ""
	_jump_wait = -1.0
	if pose != &"Sleep":
		actor.call("travel", 0.0)
		actor.call("rest", &"Idle")
		pose = &"Idle"
		actor.call("pet")
	_glance = 5.0
	_glance_at = "player"
	layer.call("blink", true)
	actor.call("vocalize", true)            # asleep it only purrs
	rest_left = rng.randf_range(12.0, 25.0)
	_react(true)


func meow() -> void:
	if _meow_wait > 0.0:
		return
	_meow_wait = rng.randf_range(50.0, 100.0)
	actor.call("vocalize", false)


## Viewers notice now and then, only when the cat is on screen.
func _react(petted: bool) -> void:
	if _stream_wait > 0.0 or not _in_room() or rng.randf() > (0.6 if petted else 0.35):
		return
	if main.stream.cat_moment(String(data["name"]), petted):
		_stream_wait = 240.0
