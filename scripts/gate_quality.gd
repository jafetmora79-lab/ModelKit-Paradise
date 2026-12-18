class_name GateQuality
extends RefCounted
## Position-sensitive gate cutting, nubs and sanding. Pure data and small helpers: the workbench decides where the blades are, this
## class says what that cut means and keeps the per-gate record that is saved with the build.
##
## A cut is measured as `f`, the distance of the blades from the part along the gate, as a fraction of the gate's length
## (0 = at the part, 1 = at the runner). It is computed from the gate's own two end points in world space, so it does not depend on
## the runner's rotation, the camera angle or the kit scale. Results: "perfect", "good", "rough" (a nub is left, recoverable),
## "close" (a stress mark) and "damage" (a permanent dent). None of them can stop the model from being assembled: a nub is a
## cosmetic child mesh with no collision, in the part's local coordinates, so it follows the piece through pickup, assembly, paint
## and save/load.

const ASSIST := ["Relaxed", "Standard", "Precision"]
## [damage below, stress mark below, good below (then perfect), perfect up to, good up to (then rough)]
const ZONES := {
	"Relaxed": [0.02, 0.06, 0.06, 0.28, 0.55],
	"Standard": [0.04, 0.09, 0.10, 0.22, 0.42],
	"Precision": [0.05, 0.10, 0.12, 0.19, 0.32],
}
const NUB_STATES := [0.0, 0.3, 0.6, 1.0]          # nub size by state 0..3, as a share of its full length
const SANDED_SCORE := 95.0

static var _unit: CylinderMesh
static var _disc: CylinderMesh
static var _mat_stress: StandardMaterial3D
static var _mat_dent: StandardMaterial3D
static var _mat_blem: StandardMaterial3D


static func assist() -> String:
	var a := String(Graphics.s.get("assist", "Standard"))
	return a if ZONES.has(a) else "Standard"


## `tier` 2 = precision nippers: thinner blades (less stress and damage, a wider ideal band) but still no auto-perfect.
static func zones(tier: int) -> Array:
	var z: Array = (ZONES[assist()] as Array).duplicate()
	if tier >= 2:
		z[0] *= 0.5
		z[1] *= 0.6
		z[3] *= 1.25
		z[4] *= 1.15
	return z


static func classify(f: float, tier: int) -> String:
	var z := zones(tier)
	if f < z[0]:
		return "damage"
	if f < z[1]:
		return "close"
	if f < z[2]:
		return "good"
	if f < z[3]:
		return "perfect"
	if f < z[4]:
		return "good"
	return "rough"


## Colour of the contact marker for the aiming help: Relaxed shows every zone, Standard only a perfect cut, Precision nothing.
static func hint_color(f: float, tier: int) -> Color:
	var a := assist()
	if a == "Precision":
		return Color(1, 1, 1, 0.85)
	var r := classify(f, tier)
	if a == "Standard":
		return Color(0.25, 1.0, 0.45, 0.95) if r == "perfect" else Color(1, 1, 1, 0.85)
	match r:
		"perfect": return Color(0.25, 1.0, 0.45, 0.95)
		"good": return Color(0.9, 0.95, 0.4, 0.95)
		"rough": return Color(1.0, 0.6, 0.2, 0.95)
	return Color(1.0, 0.3, 0.25, 0.95)


## A fresh record for a gate that has just been cut. `p`/`a` are the part-side end of the gate and the direction towards the
## runner, in the part's local coordinates; `len` the stub length that was left, `rad` its radius.
static func make_record(result: String, f: float, p: Vector3, a: Vector3, stub: float, rad: float) -> Dictionary:
	var n := 0
	match result:
		"good": n = 1
		"rough": n = 3
	return {"r": result, "n": n, "f": snappedf(f, 0.001), "p": [p.x, p.y, p.z], "a": [a.x, a.y, a.z],
		"len": clampf(stub, 0.06, 0.45), "rad": rad, "b": 0, "s": 0}


## A cut that is not clean yet: a nub still on the piece, or a close cut / damage nobody has smoothed. Owners of a sanding tool
## must clean such a piece before it can be assembled.
static func needs_cleanup(r: Dictionary) -> bool:
	if int(r.get("n", 0)) > 0:
		return true
	return (String(r.get("r", "")) == "close" or String(r.get("r", "")) == "damage") and int(r.get("s", 0)) < 2


static func gate_score(r: Dictionary) -> float:
	var s := 0.0
	var n := int(r.get("n", 0))
	match String(r["r"]):
		"perfect": s = 100.0
		"good": s = 88.0 if n > 0 else SANDED_SCORE
		"rough": s = [94.0, 78.0, 68.0, 60.0][clampi(n, 0, 3)]
		"close": s = 80.0 if int(r.get("s", 0)) >= 2 else 74.0       # sanding hides the mark; the removed plastic stays removed
		"damage": s = 50.0 if int(r.get("s", 0)) >= 2 else 42.0
	return maxf(0.0, s - 6.0 * int(r.get("b", 0)))


## Whole-build summary: score 0..100, rating letter and the counts shown on the completion screen. `quality` is key -> [records].
static func summary(quality: Dictionary) -> Dictionary:
	var c := {"perfect": 0, "good": 0, "corrected": 0, "rough": 0, "close": 0, "damage": 0, "residue": 0, "blemish": 0, "gates": 0}
	var total := 0.0
	var cutting := 0.0
	for k in quality:
		for r in quality[k]:
			c["gates"] += 1
			total += gate_score(r)
			cutting += {"perfect": 100.0, "good": 94.0, "rough": 68.0, "close": 70.0, "damage": 40.0}.get(String(r["r"]), 100.0)
			var n := int(r.get("n", 0))
			match String(r["r"]):
				"perfect": c["perfect"] += 1
				"good": c["good"] += 1
				"rough": c["corrected" if n == 0 else "rough"] += 1
				"close": c["close"] += 1
				"damage": c["damage"] += 1
			if n > 0:
				c["residue"] += 1
			c["blemish"] += int(r.get("b", 0))
	var score := 100.0 if int(c["gates"]) == 0 else total / int(c["gates"])
	c["score"] = roundi(score)
	c["cutting"] = 100 if int(c["gates"]) == 0 else roundi(cutting / int(c["gates"]))     # how well the gates were cut, before any cleanup
	c["rating"] = rating(score)
	return c


static func rating(score: float) -> String:
	if score >= 95.0:
		return "S"
	if score >= 85.0:
		return "A"
	if score >= 70.0:
		return "B"
	if score >= 50.0:
		return "C"
	return "D"


static func rating_name(letter: String) -> String:
	return {"S": "Masterpiece", "A": "Excellent", "B": "Clean", "C": "Hobby", "D": "Rough"}.get(letter, "")


# ---------------------------------------------------------------- the small meshes

static func _plastic(c: Color) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = c
	m.roughness = 0.6
	return m


static func _init_shared() -> void:
	if _unit != null:
		return
	_unit = CylinderMesh.new()
	_unit.top_radius = 1.0
	_unit.bottom_radius = 1.0
	_unit.height = 1.0
	_unit.radial_segments = 8
	_unit.rings = 1
	_disc = CylinderMesh.new()
	_disc.top_radius = 1.0
	_disc.bottom_radius = 1.0
	_disc.height = 0.04
	_disc.radial_segments = 10
	_disc.rings = 1
	_mat_stress = _plastic(Color(0.93, 0.93, 0.96))
	_mat_dent = _plastic(Color(0.12, 0.12, 0.14))
	_mat_blem = _plastic(Color(0.82, 0.83, 0.86))
	_mat_blem.roughness = 0.95


## Rebuild the small meshes of one part from its records. Cheap: shared meshes and materials, at most a few nodes per gate.
static func refresh(mi: MeshInstance3D, recs: Array, plastic: Material) -> void:
	_init_shared()
	for c in mi.get_children():
		if String(c.name).begins_with("Q_"):
			mi.remove_child(c)               # out of the tree now, so the new nodes can reuse the names
			c.queue_free()
	var i := 0
	for r in recs:
		var p := Vector3(r["p"][0], r["p"][1], r["p"][2])
		var a := Vector3(r["a"][0], r["a"][1], r["a"][2]).normalized()
		var rad: float = float(r["rad"])
		var n := int(r["n"])
		if n > 0:
			var length: float = float(r["len"]) * NUB_STATES[clampi(n, 0, 3)]
			_add(mi, "Q_nub%d" % i, _unit, plastic, _stub(p, a, length, rad))
		match String(r["r"]):
			"close":
				_add(mi, "Q_stress%d" % i, _disc, _mat_stress, _flat(p, a, rad * 2.6))
			"damage":
				_add(mi, "Q_dent%d" % i, _disc, _mat_dent, _flat(p, a, rad * 3.6))
		if int(r.get("b", 0)) > 0:
			_add(mi, "Q_blem%d" % i, _disc, _mat_blem, _flat(p, a, rad * 3.0))
		i += 1


static func _add(mi: MeshInstance3D, nm: String, mesh: Mesh, mat: Material, xf: Transform3D) -> void:
	var n := MeshInstance3D.new()
	n.name = nm
	n.mesh = mesh
	n.material_override = mat
	n.transform = xf
	n.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mi.add_child(n)


## A short post standing on the part's surface, pointing at the runner.
static func _stub(p: Vector3, a: Vector3, length: float, rad: float) -> Transform3D:
	var up := a
	var ref := Vector3.RIGHT if absf(up.dot(Vector3.RIGHT)) < 0.9 else Vector3.FORWARD
	var x := ref.cross(up).normalized()
	var z := x.cross(up).normalized()
	var b := Basis(x * rad, up * length, z * rad)
	return Transform3D(b, p + a * length * 0.5)


## A thin disc lying on the surface where the gate met the part.
static func _flat(p: Vector3, a: Vector3, rad: float) -> Transform3D:
	var up := a
	var ref := Vector3.RIGHT if absf(up.dot(Vector3.RIGHT)) < 0.9 else Vector3.FORWARD
	var x := ref.cross(up).normalized()
	var z := x.cross(up).normalized()
	return Transform3D(Basis(x * rad, up, z * rad), p + a * 0.01)
