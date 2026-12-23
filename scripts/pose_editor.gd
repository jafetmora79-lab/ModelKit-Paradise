class_name PoseEditor
extends RefCounted
## Pose panel for a collection model: presets, a part group, then ONE joint at a time with its own sliders (only joints that really
## move parts are listed), individual joint reset, mirror, three saved poses per model. The pose is stored on the model record (`pose`,
## `poses`) so the cabinet, the photo tent and the thumbnails all show it. It is a physical-model pose: only whole rigid parts turn
## about their joints, nothing is deformed.
## The selection (group, joint) is static: the panel is rebuilt after every click and must not forget what was chosen.

const SLOTS := 3

static var last_group := ""
static var last_joint := ""
static var handles := false          # rotation handles over the model (photo station)
static var _hl: StandardMaterial3D

var hub: StationHub
var uid := ""
var model_fn: Callable       # () -> Node3D, the model node being shown (to re-pose live)
var on_change: Callable      # called after every pose change
var on_select: Callable      # called when another joint is selected (highlight, handles)


func _init(h: StationHub, model_uid: String, get_model: Callable, changed := Callable(), selected := Callable()) -> void:
	hub = h
	uid = model_uid
	model_fn = get_model
	on_change = changed
	on_select = selected


func rec() -> Dictionary:
	return hub.col.model(uid)


func kit_id() -> String:
	var r := rec()
	return String(r["kit"]) if not r.is_empty() else ""


func pose() -> Dictionary:
	var r := rec()
	return (r.get("pose", {}) as Dictionary) if not r.is_empty() else {}


func set_pose(p: Dictionary, persist := true) -> void:
	var r := rec()
	if r.is_empty():
		return
	var clean := Articulation.sanitize(String(r["kit"]), p)
	r["pose"] = clean
	var m = model_fn.call()
	if m is Node3D and is_instance_valid(m):
		ModelView.set_pose(m, clean)
	if persist:
		hub.col.save()
	if on_change.is_valid():
		on_change.call()


## Turn one axis of one joint (degrees, clamped to its limit); the model moves at once.
func set_axis(jid: String, axis: int, v: float, persist := false) -> void:
	var kit := kit_id()
	var j := Articulation.joint(kit, jid)
	if j.is_empty() or axis >= (j["axes"] as Array).size():
		return
	var p := pose().duplicate(true)
	var ang := Articulation.angles_of(p, j)
	ang[axis] = Articulation.clamp_angle(j, axis, v)
	p[jid] = PoseGuard.limit(kit, pose(), jid, ang)      # stops where it meets another piece
	set_pose(p, persist)


## All axes of one joint at once (dragging the piece itself).
func set_joint(jid: String, angles: Array) -> void:
	var kit := kit_id()
	var j := Articulation.joint(kit, jid)
	if j.is_empty():
		return
	var want := []
	for i in (j["axes"] as Array).size():
		want.append(Articulation.clamp_angle(j, i, float(angles[i]) if i < angles.size() else 0.0))
	var p := pose().duplicate(true)
	p[jid] = PoseGuard.limit(kit, pose(), jid, want)
	set_pose(p, false)


func reset_joint(jid: String) -> void:
	var p := pose().duplicate(true)
	p.erase(jid)
	set_pose(p)


func groups() -> Array:
	var out := []
	for j in Articulation.joints(kit_id()):
		var m := String(j["module"])
		if not out.has(m):
			out.append(m)
	return out


func joints_of(group: String) -> Array:
	var out := []
	for j in Articulation.joints(kit_id()):
		if String(j["module"]) == group and not (j["parts"] as Array).is_empty():
			out.append(j)
	return out


## Make sure the remembered group / joint exist on this model.
func normalise() -> void:
	var gl := groups()
	if gl.is_empty():
		last_group = ""
		last_joint = ""
		return
	if not gl.has(last_group):
		last_group = gl[0]
		last_joint = ""
	var js := joints_of(last_group)
	if js.is_empty():
		last_joint = ""
		return
	if Articulation.joint(kit_id(), last_joint).is_empty() or String(Articulation.joint(kit_id(), last_joint)["module"]) != last_group:
		last_joint = String(js[0]["id"])


func select(group: String, jid: String) -> void:
	last_group = group
	last_joint = jid
	normalise()
	if on_select.is_valid():
		on_select.call()


static func joint_label(j: Dictionary) -> String:
	var id := String(j["id"])
	var tail := id.substr(id.find(":") + 1)
	var k := String(j["kind"]).replace("_", " ")
	return k if tail == String(j["kind"]) else "%s %s" % [k, tail]


func panel(box: VBoxContainer) -> void:
	var r := rec()
	if r.is_empty():
		return
	var kit := String(r["kit"])
	normalise()
	var pr := StationHub.row(box)
	for name in Articulation.PRESETS:
		StationHub.button(pr, name, func():
			set_pose(PoseGuard.fit(kit, Articulation.preset(kit, name)))
			hub.refresh_panel())
	var mr := StationHub.row(box)
	StationHub.button(mr, "Left to right", func():
		set_pose(PoseGuard.fit(kit, Articulation.mirror_pose(kit, pose(), "L")))
		hub.refresh_panel())
	StationHub.button(mr, "Right to left", func():
		set_pose(PoseGuard.fit(kit, Articulation.mirror_pose(kit, pose(), "R")))
		hub.refresh_panel())
	StationHub.button(mr, "Reset all", func():
		set_pose({})
		hub.refresh_panel())
	var sr := StationHub.row(box)
	var saved: Dictionary = r.get("poses", {})
	for i in SLOTS:
		var key := "Pose %d" % (i + 1)
		StationHub.button(sr, ("Load %d" if saved.has(key) else "Empty %d") % (i + 1), func():
			if saved.has(key):
				set_pose(saved[key])
				hub.refresh_panel(), saved.has(key))
		StationHub.button(sr, "Save %d" % (i + 1), func():
			var all: Dictionary = rec().get("poses", {})
			all[key] = pose().duplicate(true)
			rec()["poses"] = all
			hub.col.save()
			hub.say("Saved as " + key)
			hub.refresh_panel())
	var gl := groups()
	if gl.is_empty():
		StationHub.label(box, "This model has no movable joints.", true)
		return
	StationHub.label(box, "Drag a piece on the model to move it, or pick it here:", true)
	var gr := StationHub.row(box)
	for g in gl:
		var b := StationHub.button(gr, ("> " if g == last_group else "") + String(g), func():
			select(g, "")
			hub.refresh_panel())
		b.toggle_mode = false
	var jr := StationHub.row(box)
	for j in joints_of(last_group):
		var jid := String(j["id"])
		StationHub.button(jr, ("> " if jid == last_joint else "") + joint_label(j), func():
			select(last_group, jid)
			hub.refresh_panel())
	var jn := Articulation.joint(kit, last_joint)
	if jn.is_empty():
		return
	StationHub.label(box, "Selected: %s - %s" % [last_group, joint_label(jn)])
	var cur := Articulation.angles_of(pose(), jn)
	for i in (jn["axes"] as Array).size():
		var a: Dictionary = jn["axes"][i]
		var jid := last_joint
		var s := StationHub.slider(box, "%s (%d to %d deg)" % [a["label"], int(a["min"]), int(a["max"])], float(cur[i]), float(a["min"]), float(a["max"]), func(v):
			set_axis(jid, i, v, false))
		s.step = 0.5
		s.drag_ended.connect(func(_changed):
			hub.col.save()
			hub.refresh_panel())             # the slider shows where the piece really stopped
	var rr := StationHub.row(box)
	StationHub.button(rr, "Reset joint", func():
		reset_joint(last_joint)
		hub.refresh_panel())
	var other := Articulation.mirror_of(kit, last_joint)
	if other != "":
		StationHub.button(rr, "Copy to other side", func():
			var src := Articulation.joint(kit, last_joint)
			var od := Articulation.joint(kit, other)
			var ang := Articulation.angles_of(pose(), src)
			var p := pose().duplicate(true)
			var mirrored := []
			for i in (od["axes"] as Array).size():
				mirrored.append(Articulation.clamp_angle(od, i, float(ang[i]) * float(od["axes"][i]["mirror"]) if i < ang.size() else 0.0))
			p[other] = PoseGuard.limit(kit, pose(), other, mirrored)
			set_pose(p)
			hub.refresh_panel())
	StationHub.button(rr, "Handles: " + ("ON" if handles else "OFF"), func():
		handles = not handles
		if on_select.is_valid():
			on_select.call()
		hub.refresh_panel())


# ------------------------------------------------------------------ the model itself: highlight, pivots and picking

static func _highlight_material() -> StandardMaterial3D:
	if _hl == null:
		_hl = StandardMaterial3D.new()
		_hl.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		_hl.albedo_color = Color(0.2, 0.85, 1.0, 0.28)
		_hl.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		_hl.cull_mode = BaseMaterial3D.CULL_DISABLED
		_hl.no_depth_test = false
	return _hl


## Subtle cyan overlay on the parts of one joint (`jid` "" clears it). The paint and the model data are not touched.
static func highlight(model: Node3D, kit: String, jid: String) -> void:
	if model == null or not is_instance_valid(model):
		return
	var own := {}
	var j := Articulation.joint(kit, jid) if jid != "" else {}
	if not j.is_empty():
		for pn in j["parts"]:
			own[String(pn)] = true
	for n in model.find_children("*", "MeshInstance3D", true, false):
		(n as MeshInstance3D).material_overlay = _highlight_material() if own.has(String(n.name)) else null


## Where a joint's pivot is in the world right now (the pivot moves with its parent joint).
static func pivot_world(model: Node3D, kit: String, pose: Dictionary, jid: String) -> Vector3:
	var j := Articulation.joint(kit, jid)
	if j.is_empty():
		return model.global_position
	var xf := Articulation.transforms(kit, pose)
	var p := Vector3(j["pivot"][0], j["pivot"][1], j["pivot"][2])
	var par := String(j["parent"])
	if par != "" and xf.has(par):
		p = (xf[par] as Transform3D) * p
	var parts := model.get_node_or_null("Parts") as Node3D
	return (parts.global_transform if parts != null else model.global_transform) * p


static var _tri := {}
static var picked_at := Vector3.ZERO     # where the last pick() met the model


## The joint whose part is under the screen position `pos`, or "". Triangle-exact on the closest part.
static func pick(model: Node3D, kit: String, cam: Camera3D, pos: Vector2) -> String:
	var from := cam.project_ray_origin(pos)
	var dir := cam.project_ray_normal(pos)
	var owner_of := {}
	for j in Articulation.joints(kit):
		for pn in j["parts"]:
			owner_of[String(pn)] = String(j["id"])
	var best := 1e20
	var found := ""
	for n in model.find_children("*", "MeshInstance3D", true, false):
		var mi := n as MeshInstance3D
		if not owner_of.has(String(mi.name)) or mi.mesh == null:
			continue
		var gt := mi.global_transform
		var bb: AABB = gt * mi.get_aabb()
		if bb.intersects_ray(from, dir) == null:
			continue
		var key := mi.mesh.get_rid()
		if not _tri.has(key):
			_tri[key] = mi.mesh.generate_triangle_mesh()
		var tm: TriangleMesh = _tri[key]
		if tm == null:
			continue
		var inv := gt.affine_inverse()
		var hit: Dictionary = tm.intersect_ray(inv * from, (inv.basis * dir).normalized())
		if hit.is_empty():
			continue
		var d := from.distance_to(gt * (hit["position"] as Vector3))
		if d < best:
			best = d
			picked_at = gt * (hit["position"] as Vector3)
			found = String(owner_of[String(mi.name)])
	return found


# ------------------------------------------------------------------ dragging a piece with the pointer

## How the grabbed point runs over the screen when each axis turns one degree. An axis that would only move it towards or away from the
## camera is steered like a ball under the finger instead. Fixed for the whole drag: going back with the mouse goes back with the piece.
static func screen_dirs(model: Node3D, kit: String, pose: Dictionary, cam: Camera3D, jid: String, point: Vector3) -> Array[Vector2]:
	var j := Articulation.joint(kit, jid)
	var piv := pivot_world(model, kit, pose, jid)
	var parent := String(j["parent"])
	var base: Basis = (model.get_node("Parts") as Node3D).global_transform.basis
	if parent != "":
		base = base * (Articulation.transforms(kit, pose)[parent] as Transform3D).basis
	var cur := Articulation.angles_of(pose, j)
	var at := cam.unproject_position(point)
	var reach := maxf(at.distance_to(cam.unproject_position(piv)), 60.0)
	var out: Array[Vector2] = []
	for i in (j["axes"] as Array).size():
		var a: Array = j["axes"][i]["axis"]
		var w := (base * Vector3(a[0], a[1], a[2])).normalized()
		var v := cam.unproject_position(piv + (point - piv).rotated(w, deg_to_rad(1.0))) - at
		var floor_px := deg_to_rad(1.0) * reach * 0.45
		if v.length() < floor_px:
			var c := cam.global_transform.basis.inverse() * w
			var ball := Vector2(c.y, c.x)
			v = ball.normalized() * deg_to_rad(1.0) * reach if ball.length() > 0.2 else v.normalized() * floor_px
		# no crawling and no jumping: between 2 and 5 pixels a degree
		out.append(v.normalized() * clampf(v.length(), 2.0, 5.0))
		base = base * Basis(Vector3(a[0], a[1], a[2]), deg_to_rad(float(cur[i])))
	if out.size() == 2 and absf(out[0].normalized().dot(out[1].normalized())) > 0.75:      # both the same way on screen: give the second the other direction
		var side := out[0].orthogonal().normalized()
		out[1] = side * out[1].length() * (1.0 if side.dot(out[1]) >= 0.0 else -1.0)
	return out


## Mouse travel since the grab -> angles.
static func solve_drag(dirs: Array[Vector2], d: Vector2) -> Array:
	if dirs.size() == 1:
		return [d.dot(dirs[0]) / dirs[0].length_squared()]
	var det := dirs[0].cross(dirs[1])
	return [d.cross(dirs[1]) / det, dirs[0].cross(d) / det]
