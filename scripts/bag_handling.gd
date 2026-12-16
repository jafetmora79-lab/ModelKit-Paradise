class_name BagHandling
extends Node
## Mouse handling of the interactive bags: drag one out of the box, grab a mouth corner and drag across the seal to tear it,
## slide each runner out, then drag the empty bag away. BoxScene keeps the state; this only reads the mouse.

const GRAB_PIXELS := 60.0
const PULL_OUT := 2.0          # how far a runner has to be slid to come out

var box: BoxScene
var wf: Node                   # Workbench
var only := -1                  # the bag the player actually clicked (they can lie on top of each other)
var mode := ""                 # "" | "carry" | "tear" | "slide" | "discard"
var bag := -1
var _runner := -1
var _start := Vector3.ZERO     # bench point where the drag started (world)
var _last := Vector3.ZERO
var _origin := Vector3.ZERO    # position of the dragged node when the drag started
var _base_tear := 0.0
var _crinkle := 0.0


func setup(b: BoxScene, workflow: Node) -> void:
	box = b
	wf = workflow


## True when the event belonged to a bag (the caller then ignores it).
func handle(cam: Camera3D, event: InputEvent) -> bool:
	if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT:
		if event.pressed:
			return _press(cam, event.position)
		if mode != "":
			_release(cam, event.position)
			return true
	elif event is InputEventMouseMotion and mode != "":
		_move(cam, event.position)
		return true
	return false


func _hit(cam: Camera3D, pos: Vector2, y: float) -> Vector3:
	var from := cam.project_ray_origin(pos)
	var dir := cam.project_ray_normal(pos)
	if absf(dir.y) < 0.001:
		return from
	return from + dir * ((y - from.y) / dir.y)


func _inside(i: int, p: Vector3, margin := 0.3) -> bool:
	var l := box.bag_node(i).to_local(p)
	return absf(l.x) < box.bag_width(i) / 2.0 + margin and absf(l.z) < box.bag_half(i) + margin


## The bag under the mouse, or -1.
func _bag_under(cam: Camera3D, pos: Vector2) -> int:
	if only >= 0:
		return only
	for i in box.bag_state.size():
		if box.bag_state[i] == "gone":
			continue
		if box.bag_state[i] == "box" and not box.booklet_taken:
			continue
		var y := box.bag_node(i).global_position.y + 0.4
		if _inside(i, _hit(cam, pos, y)):
			return i
	return -1


func _corner(i: int, c: int) -> Vector3:
	return box.bag_node(i).to_global(Vector3(c * box.bag_width(i) / 2.0, 0.0, box.bag_half(i)))


func _press(cam: Camera3D, pos: Vector2) -> bool:
	var i := _bag_under(cam, pos)
	# a corner lifted past the edge of the bag can still be grabbed
	if i < 0:
		for j in box.bag_state.size():
			if box.bag_state[j] == "table":
				for c in [-1, 1]:
					if cam.unproject_position(_corner(j, c)).distance_to(pos) < GRAB_PIXELS:
						i = j
	if i < 0:
		return false
	var state: String = box.bag_state[i]
	if state != "box" and wf.view != "package":
		wf.look_at_bag(i)
		return true
	bag = i
	var node := box.bag_node(i)
	var p := _hit(cam, pos, node.global_position.y + box.bag_top(i))
	_start = p
	_last = p
	_crinkle = 0.0
	match state:
		"box":
			mode = "carry"
			_start = _hit(cam, pos, BoxScene.CARRY_Y)
			_last = _start
			_origin = node.position
			box.play_crinkle()
		"table":
			var l := node.to_local(p)
			var near := -1
			for c in [-1, 1]:
				if cam.unproject_position(_corner(i, c)).distance_to(pos) < GRAB_PIXELS:
					near = c
			if near == -1 and not (l.z > box.bag_half(i) - 1.8):
				wf.say("Grab the bag by a top corner, then drag across the seal to tear it")
				return true
			mode = "tear"
			var pack := box.pack(i)
			_base_tear = pack.tear
			if pack.tear <= 0.0:
				pack.side = near if near != -1 and cam.unproject_position(_corner(i, near)).distance_to(pos) < GRAB_PIXELS else (1 if l.x >= 0.0 else -1)
			pack.grab = 0.45
			pack.refresh()
			box.play_crinkle()
		"torn":
			_runner = box.runner_at(i, node.to_local(p))
			if _runner < 0:
				wf.say("Drag a runner towards the open mouth to slide it out")
				return true
			mode = "slide"
			_origin = box.runner_proxy(i, _runner).position
			box.play_crinkle()
		"open":
			mode = "discard"
			_origin = node.position
			box.play_crinkle()
	return true


func _move(cam: Camera3D, pos: Vector2) -> void:
	var node := box.bag_node(bag)
	var y := BoxScene.CARRY_Y if mode == "carry" else _start.y
	var p := _hit(cam, pos, y)
	var moved := p - _start
	_crinkle += p.distance_to(_last)
	_last = p
	if _crinkle > 0.7:
		_crinkle = 0.0
		box.play_crinkle()
	match mode:
		"carry":
			node.position = _origin + moved + Vector3(0, BoxScene.CARRY_Y - box.global_position.y - _origin.y, 0)
		"discard":
			node.position = _origin + moved + Vector3(0, 0.6, 0)
		"slide":
			var z := clampf(node.to_local(p).z - node.to_local(_start).z, 0.0, 7.0)
			box.runner_proxy(bag, _runner).position = _origin + Vector3(0, 0.25 * clampf(z, 0.0, 1.0), z)
		"tear":
			var pack := box.pack(bag)
			var across: float = (node.to_local(_start).x - node.to_local(p).x) * pack.side / box.bag_width(bag)
			var before := pack.segments_off()
			pack.pull = node.to_local(p)
			if _base_tear <= 0.0:
				pack.stretch = clampf(across / 0.16, 0.0, 1.0) * (1.0 - clampf((across - 0.16) * 4.0, 0.0, 0.75))
				pack.tear = maxf(pack.tear, clampf((across - 0.16) / 0.8, 0.0, 1.0))
			else:
				pack.tear = maxf(pack.tear, clampf(_base_tear + across / 0.8, 0.0, 1.0))
			pack.grab = 0.45 + 0.35 * clampf(across, 0.0, 1.0) + clampf(moved.length() * 0.04, 0.0, 0.25)
			pack.refresh()
			if pack.segments_off() > before:
				box.play_rip()
			if pack.tear >= 0.97:
				mode = ""
				box.finish_tear(bag)


func _release(_cam: Camera3D, _pos: Vector2) -> void:
	var node := box.bag_node(bag)
	match mode:
		"carry":
			var l := node.position
			if absf(l.x) > BoxScene.BOX_W / 2.0 or absf(l.z) > BoxScene.BOX_D / 2.0:
				box.remove_bag(bag, true)
				wf.look_at_bag(bag)
			else:
				create_tween().tween_property(node, "position", _origin, 0.25)
				wf.say("Drag the bag out of the box and let go over the bench")
		"discard":
			if node.position.distance_to(_origin) > 2.5:
				box.discard(bag, true)
			else:
				create_tween().tween_property(node, "position", _origin, 0.25)
		"slide":
			var proxy := box.runner_proxy(bag, _runner)
			if proxy.position.z - _origin.z >= PULL_OUT:
				box.take_runner(bag, _runner, true)
			else:
				create_tween().tween_property(proxy, "position", _origin, 0.25)
		"tear":
			box.relax(bag)
	mode = ""
