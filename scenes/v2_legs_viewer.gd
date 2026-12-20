extends Node3D
# Viewer for the manufactured rhino legs (exp/manufacturing-v2). Drag = orbit, wheel = zoom, R = reset.
const GLB := "res://assets/kits/rhino_v2/rhino_four_legs_final.glb"
var yaw := 0.6
var pitch := -0.25
var dist := 5.0
var cam: Camera3D
var pivot := Vector3(0.0, 0.0, -1.2)
var root: Node3D
var exploded := false
var home := {}

func _ready() -> void:
	var env := WorldEnvironment.new()
	var e := Environment.new()
	e.background_mode = Environment.BG_COLOR
	e.background_color = Color(0.16, 0.18, 0.22)
	e.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	e.ambient_light_color = Color(0.7, 0.72, 0.78)
	e.ambient_light_energy = 0.6
	env.environment = e
	add_child(env)
	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-50, 35, 0)
	sun.light_energy = 1.2
	add_child(sun)
	cam = Camera3D.new()
	add_child(cam)
	root = Node3D.new()
	root.scale = Vector3.ONE * 10.0   # master units: 1.0 = 10 kit units
	add_child(root)
	var ps: PackedScene = load(GLB)
	if ps == null:
		push_error("cannot load " + GLB)
		return
	var inst := ps.instantiate()
	root.add_child(inst)
	for n in inst.get_children():
		home[n] = n.position
	print("V2_VIEWER loaded, meshes: ", inst.get_child_count())
	_update_cam()

func _update_cam() -> void:
	var p := pivot + Vector3(cos(pitch) * sin(yaw), sin(-pitch), cos(pitch) * cos(yaw)) * dist
	cam.position = p
	cam.look_at(pivot, Vector3.UP)

func _unhandled_input(ev: InputEvent) -> void:
	if ev is InputEventMouseMotion and (ev.button_mask & MOUSE_BUTTON_MASK_LEFT) != 0:
		yaw -= ev.relative.x * 0.01
		pitch = clampf(pitch - ev.relative.y * 0.01, -1.4, 1.4)
		_update_cam()
	elif ev is InputEventMouseButton and ev.pressed:
		if ev.button_index == MOUSE_BUTTON_WHEEL_UP: dist = maxf(1.0, dist * 0.9)
		if ev.button_index == MOUSE_BUTTON_WHEEL_DOWN: dist = minf(30.0, dist * 1.1)
		_update_cam()
	elif ev is InputEventKey and ev.pressed:
		if ev.keycode == KEY_R:
			yaw = 0.6; pitch = -0.25; dist = 5.0; _update_cam()
