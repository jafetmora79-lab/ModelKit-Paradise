class_name Nippers
extends Node3D
## Sprue nippers modelled in Blender (tools/blender/nippers.py), three variants from one construction:
## "basic" (double blade, red grips), "precision" (double blade, blue grooved grips), "pro" (single blade + anvil, black/cyan).
## The cutting point is at the node's origin, the tool extends toward -z, and the jaws close along x.
## Two plates (HalfA, HalfB) turn about the same pivot; each carries its own handle. A bowed leaf spring (LegA, LegB) is fixed to
## the inside of each handle and both legs meet at one hinge (Apex): every time the opening changes the legs re-aim and change
## length so their ends stay on the hinge. `opening` 0 = closed (cutting edges meet), 1 = fully open.
## The GLB also carries an animation clip "cut" (open, approach, close on the gate, closed, return) for previews: play_cut().

const OPEN := 0.14                    # radians per half at opening 1 (same value as tools/blender/nippers.py)
const VARIANTS := ["basic", "precision", "pro"]
static var variant := "basic"

var _halves: Array[Node3D] = []       # [HalfA, HalfB]
var _legs: Array[Node3D] = []         # [LegA, LegB]
var _foot: Array[Vector3] = []        # leg origin in its half's frame
var _len0: Array[float] = []          # rest length from foot to hinge
var _apex := Vector3.ZERO             # hinge position in this node's frame
var _anim: AnimationPlayer
var opening := 1.0:
	set(v):
		opening = v
		_apply()


func _init(kind := "") -> void:
	var v := variant if kind == "" else kind
	if not VARIANTS.has(v):
		v = "basic"
	var ps = load("res://assets/props/nippers_%s.glb" % v)
	if not (ps is PackedScene):
		return
	var root := (ps as PackedScene).instantiate() as Node3D
	add_child(root)
	_tune_steel(root)
	var a := root.find_child("HalfA", true, false) as Node3D
	var b := root.find_child("HalfB", true, false) as Node3D
	var apex := root.find_child("Apex", true, false) as Node3D
	var la := root.find_child("LegA", true, false) as Node3D
	var lb := root.find_child("LegB", true, false) as Node3D
	_anim = root.find_child("AnimationPlayer", true, false) as AnimationPlayer
	if a == null or b == null or apex == null or la == null or lb == null:
		push_warning("Nippers: model nodes missing")
		return
	_halves = [a, b]
	_legs = [la, lb]
	_apex = apex.position
	for i in 2:
		_foot.append(_legs[i].position)
		var apex_local := _halves[i].transform.affine_inverse() * _apex
		_len0.append(maxf((apex_local - _foot[i]).length(), 0.0001))
	opening = 1.0


func _apply() -> void:
	if _halves.size() < 2:
		return
	var th := OPEN * opening
	_halves[0].rotation.y = th
	_halves[1].rotation.y = -th
	for i in 2:
		var d := (_halves[i].transform.affine_inverse() * _apex) - _foot[i]
		var ln := d.length()
		if ln < 0.0001:
			continue
		var basis := Basis(Vector3.UP, atan2(d.x, d.z)) * Basis.from_scale(Vector3(1.0, 1.0, ln / _len0[i]))
		_legs[i].transform = Transform3D(basis, _foot[i])


## Plays the exported "cut" clip (previews). Game code drives `opening` instead.
func play_cut() -> void:
	if _anim != null and _anim.has_animation("cut"):
		_anim.play("cut")


## The room has no reflection probe, so fully metallic steel renders black; keep a brushed-steel look with a lighter metal value.
func _tune_steel(root: Node) -> void:
	for mi in root.find_children("*", "MeshInstance3D", true, false):
		var m := mi as MeshInstance3D
		for s in m.mesh.get_surface_count():
			var sm := m.mesh.surface_get_material(s)
			if sm is StandardMaterial3D and (sm as StandardMaterial3D).metallic > 0.9:
				var c := (sm as StandardMaterial3D).duplicate() as StandardMaterial3D
				c.metallic = 0.45
				c.metallic_specular = 0.7
				c.roughness = clampf(c.roughness + 0.1, 0.3, 0.6)
				c.albedo_color = c.albedo_color.lerp(Color(0.75, 0.77, 0.80), 0.35)
				m.set_surface_override_material(s, c)
