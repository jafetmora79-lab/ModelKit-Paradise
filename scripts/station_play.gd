class_name StationPlay
extends Station
## Hands-on: a finished model on a clear stand on the workbench, to look over and move its joints like a real kit in the hand.
## Drag a piece and it follows the pointer about its own joint, inside its limits, carrying whatever is fixed beyond it; click it and it
## runs through its movement once. Dragging anything else turns the model. Whole parts only turn rigidly, nothing is deformed.
## The pose is kept on the model record (`pose`), which the photo tent, the paint booth and the cabinet already show.

const LIFT := 1.3                 # the stand holds the feet clear of the mat, so nothing else has to move when a paw does
const DETENT := 9.0               # degrees between two clicks of a joint
const CLICK_PX := 6.0

static var _tri := {}             # mesh rid -> TriangleMesh

var from := "room"                # where Esc goes back to
var uid := ""
var kit := ""
var pose := {}
var model: Node3D
var last := ""                    # the joint moved last
var _before := {}                 # the pose it came with
var _holder: Node3D
var _spin: Node3D
var _hidden: Array[Node3D] = []
var _hover := ""
var _hover_dirty := false
var _mouse := Vector2.ZERO
var _press := Vector2.INF
var _grab := ""                   # joint being dragged
var _grab_from := []              # its angles when it was taken
var _dirs: Array[Vector2] = []    # per axis: screen pixels per degree
var _turning := false             # dragging the model round on its stand
var _anim := {}                   # {joint, axis, from, stops, i, at}
var _axis_next := {}              # joint -> which axis the next click shows
var _notch := {}                  # joint -> detent it is in
var _over_before := 0.0           # how far it already stuck out of its compartment (cm)
var _tight := false               # the pose does not fit the compartment the model came from


func title() -> String:
	return "Hands on - " + hub.col.label(hub.col.model(uid)) if uid != "" else "Hands on"


func view() -> Array:
	var box := _rest_box()
	var k := Workbench.KIT_SCALE
	var far := maxf(maxf(box.size.x, box.size.z), box.size.y * 1.5) * k
	return [Vector3(0, LIFT + box.size.y * 0.5, 0) * k, far * 0.82, PI + 0.35, 0.28, far * 0.35, far * 2.6]


func _rest_box() -> AABB:
	return model.get_meta("rest_box") if is_instance_valid(model) else AABB(Vector3.ZERO, Vector3(10, 5, 4))


func enter(arg: Variant) -> void:
	uid = String(arg) if arg is String else ""
	var rec := hub.col.model(uid)
	if rec.is_empty():
		uid = ""
		return
	kit = String(rec["kit"])
	pose = Articulation.sanitize(kit, rec.get("pose", {}))
	_before = pose.duplicate(true)
	last = ""
	_clear_bench()
	_holder = Node3D.new()
	_holder.name = "HandsOn"
	hub.main.add_child(_holder)
	_spin = Node3D.new()
	_spin.position.y = LIFT
	_spin.rotation.y = -PI * 0.5 if kit == "lobster" else 0.0        # it is built nose to the wall: show its side
	_holder.add_child(_spin)
	var bare := rec.duplicate()
	bare["pose"] = {}                        # stands on its rest height, whatever the pose: only the moved piece moves
	model = ModelView.build(bare)
	model.set_meta("rest_box", model.get_meta("box"))
	_spin.add_child(model)
	for mi in ModelView.parts(model):
		var mesh := (mi as MeshInstance3D).mesh
		if not _tri.has(mesh.get_rid()):
			_tri[mesh.get_rid()] = mesh.generate_triangle_mesh()
	_stand()
	_apply()
	_over_before = _over()
	_tight = false


func exit() -> void:
	_stop_anim()
	_release()
	var rec := hub.col.model(uid)
	if not rec.is_empty():
		if _tight:                           # it still has to go back behind the glass
			rec["pose"] = _before
		hub.col.save()
	if is_instance_valid(_holder):
		_holder.free()
	model = null
	for n in _hidden:
		if is_instance_valid(n) and not n.has_meta("away"):
			n.visible = true
	_hidden.clear()
	_hover = ""
	Input.set_default_cursor_shape(Input.CURSOR_ARROW)
	uid = ""
	_tri.clear()


## Everything lying on the desk steps aside while a model is on the stand.
func _clear_bench() -> void:
	for n in hub.main.get_children():
		if n is Node3D and n.visible and (n == hub.kit or n is PhysObj or n is BoxScene or n is WasteBin or hub.wf._objs.values().has(n)):
			n.visible = false
			_hidden.append(n)


func _stand() -> void:
	var clear := StandardMaterial3D.new()
	clear.albedo_color = Color(0.75, 0.88, 1.0, 0.34)
	clear.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	clear.roughness = 0.08
	var box := _rest_box()
	var top := LIFT + _belly()
	var r := clampf(minf(box.size.x, box.size.z * 1.4) * 0.28, 1.0, 2.2)
	for c in [[r, 0.16, 0.08], [0.16, top - 0.16, 0.16 + (top - 0.16) * 0.5]]:
		var mi := MeshInstance3D.new()
		var m := CylinderMesh.new()
		m.top_radius = c[0]
		m.bottom_radius = c[0]
		m.height = c[1]
		m.radial_segments = 40
		mi.mesh = m
		mi.material_override = clear
		mi.position.y = c[2]
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		_holder.add_child(mi)


## Height of the underside of the fixed body over the stand (model units above its feet).
func _belly() -> float:
	var fixed := _fixed()
	var best := 1e9
	var scene := model.get_node("Parts") as Node3D
	for mi in ModelView.parts(model):
		if not fixed.has(String((mi as Node).name)):
			continue
		var t := scene.transform * ModelView._to_root(mi, scene)
		var inv := t.affine_inverse()
		var hit: Dictionary = (_tri[(mi as MeshInstance3D).mesh.get_rid()] as TriangleMesh).intersect_ray(inv * Vector3(0, -1, 0), inv.basis * Vector3.UP)
		if not hit.is_empty():
			best = minf(best, (t * (hit["position"] as Vector3)).y)
	return best if best < 1e8 else _rest_box().size.y * 0.4


func _fixed() -> Dictionary:
	var out := {}
	for mi in ModelView.parts(model):
		out[String((mi as Node).name)] = true
	for j in Articulation.joints(kit):
		for pn in j["parts"]:
			out.erase(String(pn))
	return out


# ------------------------------------------------------------------ moving a joint

func _apply() -> void:
	if is_instance_valid(model):
		Articulation.apply(model.get_node("Parts") as Node3D, kit, pose)


## Set one joint (degrees per axis, clamped). Clicks as it passes a detent, and once more at a limit.
func set_joint(jid: String, angles: Array) -> void:
	var j := Articulation.joint(kit, jid)
	if j.is_empty():
		return
	var old := Articulation.angles_of(pose, j)
	var now := []
	var notch := 0
	var stop := false
	for i in (j["axes"] as Array).size():
		var v := Articulation.clamp_angle(j, i, float(angles[i]) if i < angles.size() else 0.0)
		now.append(v)
		notch += roundi(v / DETENT) * (100 if i == 1 else 1)
		stop = stop or (not is_equal_approx(v, float(angles[i])) and not is_equal_approx(v, float(old[i])))
	pose[jid] = now
	if int(_notch.get(jid, notch)) != notch or stop:
		hub.wf.sounds.play("tick", -15.0 if stop else -21.0, 0.7 if stop else 1.15)
	_notch[jid] = notch
	_apply()


func reset_pose() -> void:
	_stop_anim()
	pose = {}
	_notch.clear()
	_apply()
	_keep()
	hub.wf.sounds.play("connect", -12.0)


## Write the pose to the model record.
func _keep() -> void:
	pose = Articulation.sanitize(kit, pose)
	_apply()                                 # the kept angles are rounded: show exactly those
	var rec := hub.col.model(uid)
	if not rec.is_empty():
		rec["pose"] = pose.duplicate(true)
		hub.col.save()
	_check_fit()
	hub.refresh_panel()


## A model that stands in the cabinet must still fit behind the glass, or at least stick out no further than it did.
func _check_fit() -> void:
	_tight = _over() > maxf(_over_before, 0.0) + 0.05


## How far (cm) the model as posed goes past its place in the cabinet; 0 or less when it fits or stands elsewhere.
func _over() -> float:
	var rec := hub.col.model(uid)
	if rec.is_empty() or String(rec["loc"]) != "cabinet":
		return 0.0
	var k := Workbench.KIT_SCALE * ModelView.cabinet_scale(kit)
	var turn := Basis(Vector3.UP, float(rec["yaw"]) + ModelView.cabinet_yaw(kit))
	var scene := model.get_node("Parts") as Node3D
	var bb := AABB()
	var first := true
	for mi in ModelView.parts(model):
		var a: AABB = Transform3D(turn) * (scene.transform * ModelView._to_root(mi, scene) * (mi as MeshInstance3D).get_aabb())
		bb = a if first else bb.merge(a)
		first = false
	var x := float(rec["dx"])
	var z := float(rec["dz"])
	return maxf(bb.size.y * k - StationCabinet.ROOM_Y, maxf(
		maxf(-(bb.position.x * k + x), bb.end.x * k + x) - StationCabinet.ROOM_X * 0.5,
		maxf(-(bb.position.z * k + z), bb.end.z * k + z) - StationCabinet.ROOM_Z * 0.5))


## The part under the pointer: {joint, point} (joint "" on the fixed body), or {}. Every part counts, so nothing is picked through another.
func hit(pos: Vector2) -> Dictionary:
	if not is_instance_valid(model):
		return {}
	var cam := hub.rig.camera
	var o := cam.project_ray_origin(pos)
	var d := cam.project_ray_normal(pos)
	var near := 1e20
	var out := {}
	for n in ModelView.parts(model):
		var mi := n as MeshInstance3D
		var gt := mi.global_transform
		if (gt * mi.get_aabb()).intersects_ray(o, d) == null:
			continue
		var inv := gt.affine_inverse()
		var h: Dictionary = (_tri[mi.mesh.get_rid()] as TriangleMesh).intersect_ray(inv * o, (inv.basis * d).normalized())
		if h.is_empty():
			continue
		var p: Vector3 = gt * (h["position"] as Vector3)
		if o.distance_to(p) < near:
			near = o.distance_to(p)
			out = {"part": String(mi.name), "point": p, "joint": ""}
	if not out.is_empty():
		for j in Articulation.joints(kit):
			if (j["parts"] as Array).has(out["part"]):
				out["joint"] = String(j["id"])
	return out


## How the grabbed point runs over the screen when each axis turns one degree. An axis that would only move it towards or away from the
## camera is steered like a ball under the finger instead. Fixed for the whole drag: going back with the mouse goes back with the piece.
func _screen_dirs(jid: String, point: Vector3) -> Array[Vector2]:
	var j := Articulation.joint(kit, jid)
	var cam := hub.rig.camera
	var piv := PoseEditor.pivot_world(model, kit, pose, jid)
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
func _solve(d: Vector2) -> Array:
	if _dirs.size() == 1:
		return [d.dot(_dirs[0]) / _dirs[0].length_squared()]
	var det := _dirs[0].cross(_dirs[1])
	return [d.cross(_dirs[1]) / det, _dirs[0].cross(d) / det]


func busy() -> bool:
	return _grab != "" or _turning or _press != Vector2.INF


## Left button and pointer movement; everything else is the camera's. True when the event was used.
func handle(event: InputEvent) -> bool:
	if not is_instance_valid(model):
		return false
	if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT:
		if event.pressed:
			_stop_anim()
			_mouse = event.position
			_press = event.position
			var h := hit(event.position)
			_grab = String(h.get("joint", ""))
			_turning = _grab == ""
			if _grab != "":
				_grab_from = Articulation.angles_of(pose, Articulation.joint(kit, _grab))
				_dirs = _screen_dirs(_grab, h["point"])
				last = _grab
				_show("")                        # in the hand it shows its own colours
		elif busy():
			var jid := _grab
			var clicked := _press != Vector2.INF
			_release()
			if jid != "":
				if clicked:
					_run_through(jid)
				else:
					_keep()
				hub.refresh_panel()
		return true
	if event is InputEventMouseMotion:
		_mouse = event.position
		_hover_dirty = true
		if not busy():
			return false
		if _press != Vector2.INF:
			if _press.distance_to(event.position) < CLICK_PX:
				return true
			if _grab != "":                      # start from here, so the piece does not jump
				_grab_from.append(event.position)
			_press = Vector2.INF
		if _turning:
			_spin.rotation.y += event.relative.x * 0.008
			hub.rig.pitch = clampf(hub.rig.pitch + event.relative.y * 0.005, 0.0, 1.3)
		elif _grab != "":
			var n := _dirs.size()
			var step := _solve(event.position - (_grab_from[n] as Vector2))
			var want := []
			for i in n:
				want.append(float(_grab_from[i]) + float(step[i]))
			set_joint(_grab, want)
		return true
	return false


func _release() -> void:
	_grab = ""
	_turning = false
	_press = Vector2.INF
	_hover_dirty = true


# ------------------------------------------------------------------ a click shows the movement once

func _run_through(jid: String) -> void:
	var j := Articulation.joint(kit, jid)
	var i := int(_axis_next.get(jid, 0)) % (j["axes"] as Array).size()
	_axis_next[jid] = i + 1
	var cur := Articulation.angles_of(pose, j)
	var a: Dictionary = j["axes"][i]
	var home := float(cur[i])
	# a turret does not go all the way round for a click
	_anim = {"joint": jid, "axis": i, "from": cur, "i": 0, "at": home, "t": 0.0,
		"stops": [home, minf(float(a["max"]), maxf(60.0, home)), maxf(float(a["min"]), minf(-60.0, home)), home]}


func _tick_anim(dt: float) -> void:
	var stops: Array = _anim["stops"]
	var i := int(_anim["i"])
	var a := float(stops[i])
	var b := float(stops[i + 1])
	_anim["t"] = float(_anim["t"]) + dt / clampf(absf(b - a) / 95.0, 0.28, 1.4)
	var t := minf(float(_anim["t"]), 1.0)
	var ang: Array = (_anim["from"] as Array).duplicate()
	ang[_anim["axis"]] = lerpf(a, b, smoothstep(0.0, 1.0, t))
	set_joint(_anim["joint"], ang)
	if t >= 1.0:
		_anim["i"] = i + 1
		_anim["t"] = 0.0
		if i + 2 >= stops.size():
			_stop_anim()


## Ends where it began: a click never changes the pose.
func _stop_anim() -> void:
	if _anim.is_empty():
		return
	pose[_anim["joint"]] = (_anim["from"] as Array).duplicate()
	_anim = {}
	_apply()


func process(dt: float) -> void:
	if not is_instance_valid(model):
		return
	if not _anim.is_empty():
		_tick_anim(dt)
	# the desk stands against the wall: the camera stays in front, the model turns instead
	hub.rig.yaw = PI + clampf(wrapf(hub.rig.yaw - PI, -PI, PI), -1.1, 1.1)
	if _hover_dirty and not busy() and _anim.is_empty():
		_hover_dirty = false
		_show("" if hub.over_panel(_mouse) else String(hit(_mouse).get("joint", "")))


## Light up the piece under the pointer together with what it carries.
func _show(jid: String) -> void:
	if jid == _hover:
		return
	_hover = jid
	var own := Articulation.carried(kit, jid) if jid != "" else {}
	for mi in ModelView.parts(model):
		(mi as MeshInstance3D).material_overlay = PoseEditor._highlight_material() if own.has(String((mi as Node).name)) else null
	Input.set_default_cursor_shape(Input.CURSOR_POINTING_HAND if jid != "" else Input.CURSOR_ARROW)


# ------------------------------------------------------------------ panel

static func piece_name(j: Dictionary, of := "") -> String:
	var m := String(j["module"])
	var side := ""
	if m.right(2) in [" L", " R"]:
		side = " left" if m.ends_with("L") else " right"
		m = m.left(-2)
	if of in ["rhino", "lobster"]:              # these face the other way: their L and R pieces are not the model's own left and right
		side = ""
	if of == "rhino" and m.ends_with(" Leg"):
		m = "Hind Leg" if m == "Front Leg" else "Front Leg"
	var limb := m if m.ends_with(" Leg") else "Leg"
	var foot := " paw" if of in ["wolf", "lion", "cheetah", "hyena", "panther", "azure_emperor"] else " foot"
	var what := {"turret": "Cannon", "guns": "Gun barrels", "pod": "Rocket pod", "neck": "Neck" if m == "Neck" else "Head", "h_neck": "Head", "jaw": "Jaw", "horn": "Nose horn",
		"waist": "Upper body", "shoulder": "Arm", "h_shoulder": "Arm", "elbow": "Lower arm", "h_elbow": "Lower arm", "wrist": "Hand",
		"hip": limb, "h_hip": "Leg", "spider_hip": "Leg", "knee": "Lower " + limb.to_lower(), "h_knee": "Lower leg", "spider_knee": "Lower leg",
		"ankle": (limb.replace(" Leg", "") + foot).replace("Leg ", "").capitalize().replace(" Paw", " paw").replace(" Foot", " foot"), "h_ankle": "Foot", "pincer_arm": "Pincer", "claw": "Claw", "wing": m, "scythe": "Scythe",
		"tail": "Tail" if String(j["parent"]) == "" else "Tail end"}
	return String(what.get(String(j["kind"]), PoseEditor.joint_label(j))) + (("," + side) if side != "" else "")


func panel(box: VBoxContainer) -> void:
	if uid == "":
		StationHub.label(box, "No model here.", true)
		return
	StationHub.label(box, "Drag a piece to move it. Click it to see it move. Drag the body or the empty space to turn the model.")
	StationHub.label(box, "Right-drag moves the camera, the wheel zooms.", true)
	box.add_child(HSeparator.new())
	StationHub.button(box, "Reset pose", func():
		reset_pose()
		hub.refresh_panel(), not Articulation.is_default(pose)).custom_minimum_size = Vector2(0, 38)
	if last != "":
		var jid := last
		StationHub.button(box, "Reset: " + piece_name(Articulation.joint(kit, jid), kit), func():
			_stop_anim()
			pose.erase(jid)
			_apply()
			_keep(), pose.has(jid))
	StationHub.label(box, "The model keeps its pose for photographs and in the cabinet.", true)
	if _tight:
		StationHub.label(box, "In this pose it does not fit its place in the cabinet: it will go back there in its earlier pose.")
	box.add_child(HSeparator.new())
	var r := StationHub.row(box)
	var me := uid
	StationHub.button(r, "Photograph", func(): hub.go("photo", me))
	StationHub.button(r, "Put it back", hub.back)
