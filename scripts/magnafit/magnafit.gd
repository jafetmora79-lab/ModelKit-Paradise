class_name MagnaFit
extends RefCounted
## MagnaFit connection maths (isolated experiment, branch exp/magnafit-v1). No scene dependencies: feed it transforms.
## A connection joins a CHILD part to a PARENT part. The seated transform is always derived from the stored rest
## transforms, never accumulated: child_seat = parent_now * parent_rest^-1 * child_rest.

const DIFFICULTY := {
	"relaxed":  {"pos_ratio": 0.15, "rot_deg": 25.0, "assist": 0.60, "approach": false},
	"standard": {"pos_ratio": 0.07, "rot_deg": 12.0, "assist": 0.35, "approach": true},
	"expert":   {"pos_ratio": 0.03, "rot_deg": 5.0,  "assist": 0.10, "approach": true},
}
const MIN_TOL := 0.003    # kit units (one lion is ~0.9 long)
const MAX_TOL := 0.03
const CAPTURE_MULT := 3.0  # alignment assistance starts at this many tolerances

var rest: Dictionary = {}          # part name -> Transform3D (kit space)
var conns: Array = []              # oriented: {id, child, parent, child_pt, parent_pt, approach, scale}
var roots: Array = []
var difficulty := "standard"
var order: Array = []              # connection ids in build order


## Blender (Z up) -> glTF/Godot (Y up)
static func conv(a: Array) -> Vector3:
	return Vector3(a[0], a[2], -a[1])


func load_meta(meta: Dictionary, rest_xf: Dictionary) -> void:
	rest = rest_xf
	roots = meta.get("roots", [])
	var raw: Array = meta["connections"]
	# orient every connection away from the roots (breadth first), so child always needs its parent first
	var depth := {}
	for r in roots:
		depth[r] = 0
	var changed := true
	while changed:
		changed = false
		for c in raw:
			var a: String = c["part"]
			var b: String = c["target"]
			if depth.has(a) and not depth.has(b):
				depth[b] = depth[a] + 1
				changed = true
			elif depth.has(b) and not depth.has(a):
				depth[a] = depth[b] + 1
				changed = true
	conns.clear()
	for c in raw:
		var a: String = c["part"]
		var b: String = c["target"]
		var ax := conv(c["approach_axis"])               # direction part `a` travels toward `b`
		var o := {"id": c["id"], "scale": float(c["connection_scale"]), "ratio": float(c["position_tolerance_ratio"])}
		if depth[a] >= depth[b]:
			o.merge({"child": a, "parent": b, "child_pt": conv(c["local_source"]), "parent_pt": conv(c["local_target"]), "approach": ax.normalized()})
		else:
			o.merge({"child": b, "parent": a, "child_pt": conv(c["local_target"]), "parent_pt": conv(c["local_source"]), "approach": (-ax).normalized()})
		o["depth"] = depth[o["child"]]
		conns.append(o)
	conns.sort_custom(func(x, y): return x["depth"] < y["depth"])
	order = conns.map(func(x): return x["id"])


func conn_for_child(child: String) -> Dictionary:
	for c in conns:
		if c["child"] == child:
			return c
	return {}


func pos_tol(c: Dictionary) -> float:
	var d: Dictionary = DIFFICULTY[difficulty]
	return clampf(float(d["pos_ratio"]) * float(c["scale"]), MIN_TOL, MAX_TOL)


func rot_tol_deg() -> float:
	return float(DIFFICULTY[difficulty]["rot_deg"])


func assist() -> float:
	return float(DIFFICULTY[difficulty]["assist"])


## exact seated transform of the child, given where the parent is now
func seat_xf(c: Dictionary, parent_now: Transform3D) -> Transform3D:
	return parent_now * (rest[c["parent"]] as Transform3D).affine_inverse() * (rest[c["child"]] as Transform3D)


## rotational symmetry: a part with c["sym_axis"] (child-local unit vector) and c["sym_order"] n has n equal poses
func rot_error_deg(c: Dictionary, cur: Basis, want: Basis) -> float:
	var d := (want.inverse() * cur).orthonormalized()
	var best := rad_to_deg(Quaternion(d).get_angle())
	var n: int = int(c.get("sym_order", 1))
	if n > 1 and c.has("sym_axis"):
		var axis: Vector3 = c["sym_axis"]
		for k in range(1, n):
			var turn := Basis(axis, TAU * k / n)
			best = minf(best, rad_to_deg(Quaternion((want * turn).inverse() * cur).get_angle()))
	return best


## evaluate one child pose against its connection. move_dir = recent movement direction of the child (kit space), may be ZERO.
func evaluate(c: Dictionary, child_xf: Transform3D, parent_now: Transform3D, parent_seated: bool, move_dir: Vector3) -> Dictionary:
	var want := seat_xf(c, parent_now)
	var src: Vector3 = child_xf * (c["child_pt"] as Vector3)
	var dst: Vector3 = want * (c["child_pt"] as Vector3)
	var perr := src.distance_to(dst)
	var rerr := rot_error_deg(c, child_xf.basis, want.basis)
	var appr_ok := true
	if DIFFICULTY[difficulty]["approach"] and move_dir.length() > 0.0005:
		appr_ok = move_dir.normalized().dot(c["approach"]) > -0.2     # not pulling away from the seat
	var d := {"pos_err": perr, "rot_err": rerr, "pos_tol": pos_tol(c), "rot_tol": rot_tol_deg(), "approach_ok": appr_ok,
		"prereq_ok": parent_seated, "want": want}
	d["pos_ok"] = perr <= d["pos_tol"]
	d["rot_ok"] = rerr <= d["rot_tol"]
	d["ok"] = d["pos_ok"] and d["rot_ok"] and appr_ok and parent_seated
	return d
