class_name HobbyDoor
extends RefCounted
## The workshop door, in the room furniture's own materials (graphite frame, satin silver, cyan caps). Centimetres,
## origin at the floor in the middle of the opening, +z towards the room. Children: "Frame", and "Hinge" holding the
## leaf; "Hinge/Lever_-1" is the handle outside, "Hinge/Lever_1" the one inside. Used by the room and the introduction.

const HALF := 46.0          # half the clear opening
const HEIGHT := 205.0
const GAP := 0.25           # all round the leaf

const GRAPHITE := [Color8(50, 53, 60), 0.3, 0.55]
const LEAF := [Color8(66, 71, 82), 0.2, 0.48]
const DARK := [Color8(24, 26, 30), 0.1, 0.7]
const SILVER := [Color8(178, 182, 189), 0.55, 0.32]
const CYAN := [Color8(0, 196, 214), 0.1, 0.3]


static func _mat(spec: Array, glow := 0.0) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = spec[0]
	m.metallic = spec[1]
	m.roughness = spec[2]
	if glow > 0.0:
		m.emission_enabled = true
		m.emission = spec[0]
		m.emission_energy_multiplier = glow
	return m


static func _box(parent: Node3D, spec: Array, size: Vector3, at: Vector3, glow := 0.0) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var b := BoxMesh.new()
	b.size = size
	mi.mesh = b
	mi.material_override = _mat(spec, glow)
	mi.position = at
	parent.add_child(mi)
	return mi


static func build() -> Node3D:
	var root := Node3D.new()
	root.name = "Door"
	var frame := Node3D.new()
	frame.name = "Frame"
	root.add_child(frame)
	# jambs and head: they overlap the wall opening, so nothing shows around them
	for x in [-1.0, 1.0]:
		_box(frame, GRAPHITE, Vector3(6.0, HEIGHT, 12.0), Vector3(x * (HALF + 3.0), HEIGHT / 2.0, -0.5))
		_box(frame, SILVER, Vector3(0.8, HEIGHT, 12.4), Vector3(x * (HALF + 5.6), HEIGHT / 2.0, -0.4))
		for y in [3.0, HEIGHT + 3.5]:
			_box(frame, CYAN, Vector3(7.0, 6.0, 13.0), Vector3(x * (HALF + 3.0), y, -0.3))
	_box(frame, GRAPHITE, Vector3(HALF * 2.0 + 12.0, 7.0, 12.0), Vector3(0.0, HEIGHT + 3.5, -0.5))
	_box(frame, SILVER, Vector3(HALF * 2.0 + 12.0, 0.8, 12.4), Vector3(0.0, HEIGHT + 7.4, -0.4))
	_box(frame, DARK, Vector3(HALF * 2.0, 0.8, 9.0), Vector3(0.0, 0.0, 1.0))          # threshold

	# the door stop: a lip behind the leaf's edges, so no light leaks past them (the leaf swings the other way)
	for x in [-1.0, 1.0]:
		_box(frame, DARK, Vector3(2.0, HEIGHT, 1.0), Vector3(x * (HALF - 0.8), HEIGHT / 2.0, 4.7))
	_box(frame, DARK, Vector3(HALF * 2.0, 2.0, 1.0), Vector3(0.0, HEIGHT - 0.8, 4.7))

	var hinge := Node3D.new()
	hinge.name = "Hinge"
	var half := HALF - GAP
	hinge.position = Vector3(half, 0.0, 0.0)
	root.add_child(hinge)
	var high := HEIGHT - GAP - 0.5
	var mid := -half                                                                   # leaf centre, from the hinge
	_box(hinge, LEAF, Vector3(half * 2.0, high, 4.0), Vector3(mid, 0.5 + high / 2.0, 2.0))
	for side: float in [-1.0, 1.0]:                                                           # -1 outside, 1 towards the room
		var face := 2.0 + side * 2.0
		# a tall lit window on the hinge side: the workshop's warm light seen from the hall
		_box(hinge, DARK, Vector3(17.0, 112.0, 0.8), Vector3(mid + 22.0, 122.0, face + side * 0.2))
		_box(hinge, [Color(0.95, 0.66, 0.34), 0.0, 0.2], Vector3(12.0, 106.0, 0.6), Vector3(mid + 22.0, 122.0, face + side * 0.55), 0.22)
		for y in [104.0, 140.0]:
			_box(hinge, DARK, Vector3(12.0, 1.0, 0.4), Vector3(mid + 22.0, y, face + side * 0.9))
		# raised panels, silver kick plate, cyan line
		_box(hinge, GRAPHITE, Vector3(50.0, 112.0, 0.8), Vector3(mid - 14.0, 122.0, face + side * 0.2))
		_box(hinge, LEAF, Vector3(44.0, 106.0, 0.8), Vector3(mid - 14.0, 122.0, face + side * 0.55))
		_box(hinge, GRAPHITE, Vector3(78.0, 24.0, 0.8), Vector3(mid, 46.0, face + side * 0.2))
		_box(hinge, SILVER, Vector3(half * 2.0 - 6.0, 18.0, 0.6), Vector3(mid, 13.0, face + side * 0.25))
		_box(hinge, CYAN, Vector3(half * 2.0 - 10.0, 1.2, 0.6), Vector3(mid, 193.0, face + side * 0.25), 0.6)
		# name plate
		_box(hinge, SILVER, Vector3(40.0, 13.0, 0.8), Vector3(mid - 14.0, 154.0, face + side * 1.2))
		var sign_ := Label3D.new()
		sign_.text = "MKP WORKSHOP"
		sign_.font = UiStyle.F_HEAD
		sign_.font_size = 64
		sign_.pixel_size = 0.085
		sign_.modulate = Color(0.08, 0.09, 0.12)
		sign_.outline_size = 0
		sign_.position = Vector3(mid - 14.0, 154.0, face + side * 1.75)
		sign_.rotation.y = 0.0 if side > 0.0 else PI
		hinge.add_child(sign_)
		# handle: a backplate and the lever, which pivots at the plate and points towards the hinge
		var hx := mid - half + 9.0
		_box(hinge, SILVER, Vector3(6.0, 20.0, 1.2), Vector3(hx, 100.0, face + side * 0.6))
		_box(hinge, DARK, Vector3(2.0, 3.0, 0.6), Vector3(hx, 93.0, face + side * 1.3))
		var lever := Node3D.new()
		lever.name = "Lever_%d" % int(side)
		lever.position = Vector3(hx, 102.0, face + side * 1.2)
		hinge.add_child(lever)
		_box(lever, SILVER, Vector3(3.2, 3.2, 4.0), Vector3(0.0, 0.0, side * 1.8))
		_box(lever, SILVER, Vector3(15.0, 2.8, 2.6), Vector3(6.0, 0.0, side * 4.4))
		_box(lever, CYAN, Vector3(1.4, 3.0, 2.8), Vector3(13.8, 0.0, side * 4.4))
	# hinge knuckles
	for y in [25.0, 102.0, 180.0]:
		_box(hinge, SILVER, Vector3(1.4, 11.0, 5.4), Vector3(0.0, y, 2.0))
	return root
