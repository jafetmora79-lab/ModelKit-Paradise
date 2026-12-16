class_name FocusBuild
extends Node
## One focus system for two jobs on the real workbench: looking closely at a part ("inspect") and joining two
## components ("pair"). Both rotate about the visual centre and use the bench camera; joining goes through
## Workbench.merge, so connector metadata and sub-assemblies are exactly the free-drag ones.

const VIEW_YAW := PI + 0.55
const VIEW_PITCH := 0.62

var wb: Workbench
var sel: Array = []                  # [component 1, component 2] picked on the bench
var base: PhysObj                    # pair: held still, receives
var mover: PhysObj                   # pair: moved and rotated by the player
var subject: PhysObj                 # inspect
var state := ""                      # "" | "red" | "yellow" | "green"
var joint: Dictionary = {}
var _home_xf: Dictionary = {}        # PhysObj -> where it was taken from
var _view: Array = []
var _drag := false
var _spin_on: PhysObj
var _orbit := false
var _pan := false
var _plane := Vector3.ZERO
var _grab := Vector3.ZERO
var _press_at := Vector2.ZERO
var _press_obj: PhysObj
var _labels: Array[Label3D] = []
var _marks: Array[MeshInstance3D] = []
var _busy := false
var _sel_id := 0
var _noted: Dictionary = {}          # module names already announced


func setup(w: Workbench) -> void:
	wb = w
	for i in 2:
		var l := Label3D.new()
		l.text = str(i + 1)
		l.billboard = BaseMaterial3D.BILLBOARD_ENABLED
		l.no_depth_test = true
		l.font_size = 72
		l.pixel_size = 0.009
		l.outline_size = 18
		l.modulate = Color(1.0, 0.82, 0.3)
		l.visible = false
		wb.main.add_child(l)
		_labels.append(l)


# ------------------------------------------------------------------ shared helpers

## Visual centre of a part or sub-assembly, in the world.
func center(o: PhysObj) -> Vector3:
	return o.global_transform * wb._bounds_of(o).get_center()


func radius(o: PhysObj) -> float:
	return maxf(0.35, wb._bounds_of(o).size.length() * 0.5)


## Rotate about the visual centre (or any pivot).
func spin(o: PhysObj, r: Basis, pivot = null) -> void:
	var c: Vector3 = center(o) if pivot == null else pivot
	var xf := o.global_transform
	xf.origin = c + r * (xf.origin - c)
	xf.basis = (r * xf.basis).orthonormalized()
	o.global_transform = xf


func spin_drag(o: PhysObj, rel: Vector2) -> void:
	var cam := wb.rig.camera.global_basis
	spin(o, Basis(cam.y.normalized(), rel.x * 0.012) * Basis(cam.x.normalized(), rel.y * 0.012))


func _take(o: PhysObj) -> void:
	_home_xf[o] = o.global_transform
	o.set_held(true)
	o.collision_mask = 0
	o.collision_layer = PhysObj.LAYER_OBJ


func _give_back(o, instant := false) -> void:
	if o == null or not is_instance_valid(o) or o.is_queued_for_deletion():
		return
	var back: Transform3D = _home_xf.get(o, o.global_transform)
	_home_xf.erase(o)
	var done := func():
		if is_instance_valid(o):
			wb._ghost_through(o, false)
			wb._lift_clear(o)
			o.set_held(false)
			o.rest()
	if instant:
		o.global_transform = back
		done.call()
		return
	var tw := create_tween()
	tw.tween_property(o, "global_transform", back, 0.3).set_trans(Tween.TRANS_CUBIC)
	tw.tween_callback(done)


## Saved games remember where a held component belongs, not where it is floating.
func saved_xf(o: PhysObj) -> Transform3D:
	return _home_xf.get(o, o.global_transform)


func _move_to(o: PhysObj, at_center: Vector3) -> void:
	var xf := o.global_transform
	xf.origin += at_center - center(o)
	create_tween().tween_property(o, "global_transform", xf, 0.4).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)


func _usable(o) -> bool:
	return o != null and is_instance_valid(o) and not o.is_queued_for_deletion() and o.kind == "part" and not o.has_meta("stowed")


# ------------------------------------------------------------------ picking two components on the bench

func tap(o: PhysObj) -> void:
	if not _usable(o):
		return
	if sel.has(o):
		sel.erase(o)
	elif sel.size() < 2:
		sel.append(o)
	else:
		sel[1] = o
	_sel_id += 1
	if sel.size() == 1:
		wb.say("Component 1 selected. Click a second piece to join them (click again to cancel)")
	elif sel.size() == 2:
		var id := _sel_id                     # a short pause, so a double-click can still mean "inspect"
		get_tree().create_timer(0.4).timeout.connect(func():
			if id == _sel_id and wb.mode == "bench" and sel.size() == 2 and wb._held == null:
				enter_pair(sel[0], sel[1]))
	else:
		wb.refresh_coach()


func clear_selection() -> void:
	sel.clear()
	_sel_id += 1


# ------------------------------------------------------------------ two-part assembly

func enter_pair(a: PhysObj, b: PhysObj) -> void:
	if not _usable(a) or not _usable(b) or a == b:
		return
	wb.leave_mode(false)
	clear_selection()
	wb.mode = "pair"
	_noted = {}
	for m in wb.kit.modules:
		if _has_module(a, m) or _has_module(b, m):
			_noted[m.name] = true
	base = a
	mover = b
	wb._base = a
	_take(a)
	_take(b)
	_layout()
	wb.say("Drag piece 2 to piece 1. Right-drag turns a piece. Green = let go to join. Esc cancels")


## Base in the middle-left, mover to the right of it, camera framed on both.
func _layout() -> void:
	var right := Vector3(cos(VIEW_YAW), 0, -sin(VIEW_YAW))
	var ra := radius(base)
	var rb := radius(mover) if _usable(mover) else 1.0
	var at := Workbench.BUILD_AT
	at.y = maxf(at.y, maxf(ra, rb) + 0.6)
	var gap := ra + rb + 0.6
	_move_to(base, at - right * gap * 0.4)
	if _usable(mover):
		_move_to(mover, at + right * gap * 0.6)
	wb.rig.go(at, clampf((gap + ra + rb) * 1.3 + 2.0, 4.5, 28.0), VIEW_YAW, VIEW_PITCH)


func swap() -> void:
	if wb.mode != "pair" or _busy or not _usable(mover):
		return
	var t := base
	base = mover
	mover = t
	wb._base = base
	_layout()


func _offer(o: PhysObj) -> void:
	if not _usable(o) or o == base or o == mover or _busy:
		return
	if _usable(mover):
		_give_back(mover)
	mover = o
	_take(o)
	_layout()


func _frame_error() -> float:
	var a := wb._frame(mover).basis.orthonormalized()
	var b := wb._frame(base).basis.orthonormalized()
	return rad_to_deg((a * b.inverse()).get_rotation_quaternion().get_angle())


## Which connector pair is being approached, and how well.
func _judge(dt: float) -> void:
	state = ""
	joint = {}
	if wb.mode != "pair" or not _usable(mover) or not _usable(base) or _busy:
		return
	var cam := wb.rig.camera
	var fa := wb._frame(mover)
	var fb := wb._frame(base)
	var best_d := 1e9
	var pa := Vector3.ZERO
	var pb := Vector3.ZERO
	for j in wb.asm.between(mover.get_meta("members"), base.get_meta("members")):
		var a: Vector3 = fa * (j["point"] as Vector3)
		var b: Vector3 = fb * (j["point"] as Vector3)
		var d := cam.unproject_position(a).distance_to(cam.unproject_position(b))
		if d < best_d:
			best_d = d
			joint = j
			pa = a
			pb = b
	if joint.is_empty():
		var ca := center(mover)
		var cb := center(base)
		if cam.unproject_position(ca).distance_to(cam.unproject_position(cb)) < 90.0:
			state = "red"
		return
	var strict := wb.kit.preset == "expert"
	var ang := _frame_error()
	var apart := pa.distance_to(pb)
	if best_d > 130.0 and apart > 2.5:
		return
	state = "green" if ang <= (12.0 if strict else 28.0) and best_d < (25.0 if strict else 50.0) and apart < (0.6 if strict else 1.5) else "yellow"
	# gentle help only once it is already nearly right: turn about the connector, never from far off
	if not strict and _spin_on == null and ang < 45.0 and ang > 0.5 and best_d < 110.0:
		var q := (fb.basis.orthonormalized() * fa.basis.orthonormalized().inverse()).get_rotation_quaternion()
		spin(mover, Basis(Quaternion.IDENTITY.slerp(q, 1.0 - exp(-4.0 * dt))), pa)
	# depth is solved for the player while dragging: screen aim is enough
	if _drag and best_d < 90.0:
		var fwd := -cam.global_basis.z
		var fix := fwd * (pb - pa).dot(fwd) * (1.0 - exp(-8.0 * dt))
		_plane += fix
		mover.global_position += fix


func _join() -> void:
	_busy = true
	var piece := mover
	var j := joint
	mover = null
	_home_xf.erase(piece)
	state = ""
	wb.merge(piece, base, j)
	get_tree().create_timer(0.5).timeout.connect(func():
		_busy = false
		if wb.mode != "pair" or not _usable(base):
			return
		wb._base = base
		var done := _new_modules()
		wb.rig.go(center(base), clampf(radius(base) * 3.0 + 2.5, 4.5, 28.0), wb.rig.yaw, wb.rig.pitch)
		if done != "":
			wb.say("%s complete! Esc sets it on the bench, or keep adding pieces" % done)
			wb.sounds.play("tab", -2.0, 1.4)
		else:
			wb.say("Joined. " + suggestion()))


func _has_module(o: PhysObj, m: Kit.Mod) -> bool:
	var members: Dictionary = o.get_meta("members")
	return m.part_names.size() > 1 and m.part_names.all(func(k): return members.has(k))


func _new_modules() -> String:
	var names: Array = []
	for m in wb.kit.modules:
		if not _noted.has(m.name) and _has_module(base, m):
			_noted[m.name] = true
			names.append(m.name)
	return ", ".join(names)


## The booklet's next recommendation for this receiver. Any compatible piece is still allowed.
func suggestion() -> String:
	var members: Dictionary = base.get_meta("members")
	for m in wb.kit.steps():
		for key in m.part_names:
			if members.has(key):
				continue
			for o in wb._clusters():
				if o != base and _usable(o) and (o.get_meta("members") as Dictionary).has(key) and not wb.asm.between(members, o.get_meta("members")).is_empty():
					return "Booklet suggests %s next - click it" % str((wb.def.get("numbers", {}) as Dictionary).get(key, key)).replace("_", " ")
	return "Click the next loose piece"


# ------------------------------------------------------------------ inspection

func enter_inspect(o: PhysObj) -> void:
	if not _usable(o) or wb.mode != "bench":
		return
	clear_selection()
	wb.mode = "inspect"
	subject = o
	_view = [wb.rig.target, wb.rig.distance, wb.rig.yaw, wb.rig.pitch]
	_take(o)
	var at := Workbench.BUILD_AT
	at.y = maxf(5.0, radius(o) + 1.0)
	_move_to(o, at)
	wb.rig.go(at, clampf(radius(o) * 3.2 + 0.8, 2.0, 30.0), PI, 0.45)
	wb.say("Inspecting: drag to turn it any way, wheel zooms, Q/E roll. Esc to put it back")


# ------------------------------------------------------------------ leaving

func leave(go_home := true, instant := false) -> void:
	var was := wb.mode
	wb.mode = "bench"
	_drag = false
	_spin_on = null
	_orbit = false
	_pan = false
	_busy = false
	state = ""
	_give_back(mover, instant)
	_give_back(base, instant)
	_give_back(subject, instant)
	mover = null
	base = null
	subject = null
	wb._base = null
	if go_home:
		if was == "inspect" and not _view.is_empty():
			wb.rig.go(_view[0], _view[1], _view[2], _view[3])
		else:
			wb.rig.go(Workbench.HOME_TARGET, Workbench.HOME[0], Workbench.HOME[1], Workbench.HOME[2])
		wb.refresh_coach()
		wb._changed()


# ------------------------------------------------------------------ input (only while focused)

func _hit(pos: Vector2) -> PhysObj:
	var h := wb._ray(pos)
	return null if h.is_empty() else h["collider"] as PhysObj


func handle(event: InputEvent) -> void:
	var rig := wb.rig
	var cam := rig.camera
	if event is InputEventMouseButton:
		var e := event as InputEventMouseButton
		match e.button_index:
			MOUSE_BUTTON_LEFT:
				if e.pressed:
					_press_at = e.position
					_press_obj = _hit(e.position)
					if wb.mode == "inspect":
						_spin_on = subject
					elif _press_obj == mover and _usable(mover) and not _busy:
						_drag = true
						_plane = center(mover)
						_grab = _plane - _mouse_on_plane(e.position)
				else:
					if wb.mode == "inspect":
						_spin_on = null
					elif _drag:
						_drag = false
						if state == "green":
							_join()
					elif _press_obj != null and e.position.distance_to(_press_at) < 8.0 and _press_obj == _hit(e.position):
						_offer(_press_obj)
			MOUSE_BUTTON_RIGHT:
				if e.pressed:
					var o := subject if wb.mode == "inspect" else _hit(e.position)
					if o != null and (o == subject or o == mover or o == base):
						_spin_on = o
					else:
						_orbit = true
				else:
					_spin_on = null
					_orbit = false
			MOUSE_BUTTON_MIDDLE:
				_pan = e.pressed
			MOUSE_BUTTON_WHEEL_UP, MOUSE_BUTTON_WHEEL_DOWN:
				if e.pressed:
					var up := e.button_index == MOUSE_BUTTON_WHEEL_UP
					if _drag:
						var push := -cam.global_basis.z * (0.35 if up else -0.35)
						_plane += push
						mover.global_position += push
					else:
						rig.distance = clampf(rig.distance * (0.88 if up else 1.14), 1.5, 60.0)
	elif event is InputEventMouseMotion:
		var m := event as InputEventMouseMotion
		if _spin_on != null and is_instance_valid(_spin_on):
			spin_drag(_spin_on, m.relative)
		elif _drag and _usable(mover):
			mover.global_position += _mouse_on_plane(m.position) + _grab - center(mover)
		elif _orbit:
			rig.yaw -= m.relative.x * 0.006
			rig.pitch = clampf(rig.pitch + m.relative.y * 0.006, 0.05, 1.5)
		elif _pan:
			var k := rig.distance * 0.0016
			rig.target += (-cam.global_basis.x * m.relative.x + cam.global_basis.y * m.relative.y) * k
	elif event is InputEventKey and event.pressed and not event.echo:
		match (event as InputEventKey).keycode:
			KEY_ESCAPE, KEY_SPACE: wb.leave_mode()
			KEY_S: swap()
			KEY_Q, KEY_E:
				var o := subject if wb.mode == "inspect" else mover
				if _usable(o):
					spin(o, Basis(cam.global_basis.z.normalized(), 0.26 if (event as InputEventKey).keycode == KEY_Q else -0.26))


## The mouse on the camera-facing plane through the dragged piece.
func _mouse_on_plane(pos: Vector2) -> Vector3:
	var cam := wb.rig.camera
	var p := Plane(cam.global_basis.z.normalized(), _plane)
	var hit = p.intersects_ray(cam.project_ray_origin(pos), cam.project_ray_normal(pos))
	return _plane if hit == null else hit


# ------------------------------------------------------------------ per frame

func _process(dt: float) -> void:
	if wb == null:
		return
	if (wb.mode == "pair" and not _usable(base) and not _busy) or (wb.mode == "inspect" and not _usable(subject)):
		leave()
	sel = sel.filter(func(o): return _usable(o))
	_judge(dt)
	var shown: Array = sel if wb.mode == "bench" else ([base, mover] if wb.mode == "pair" else [])
	for i in 2:
		var o = shown[i] if i < shown.size() else null
		_labels[i].visible = _usable(o) and not wb.done
		if _labels[i].visible:
			_labels[i].global_position = center(o) + Vector3.UP * (radius(o) * 0.7 + 0.5)
	_show_marks()


## Only the connector (or contact) being approached is lit.
func _show_marks() -> void:
	var spots: Array = []
	if state != "" and _usable(mover) and _usable(base):
		if joint.is_empty():
			spots = [center(mover), center(base)]
		else:
			spots = [wb._frame(mover) * (joint["point"] as Vector3), wb._frame(base) * (joint["point"] as Vector3)]
	var col: Color = {"red": Color(1.0, 0.25, 0.2), "yellow": Color(1.0, 0.8, 0.2), "green": Color(0.3, 1.0, 0.4)}.get(state, Color.WHITE)
	for i in 2:
		if i >= _marks.size():
			var m := wb._overlay_node(col, true)
			var t := TorusMesh.new()
			t.inner_radius = 0.16
			t.outer_radius = 0.23
			m.mesh = t
			_marks.append(m)
		var r := _marks[i]
		r.visible = i < spots.size()
		if r.visible:
			(r.material_override as StandardMaterial3D).albedo_color = col
			var toward := (wb.rig.camera.global_position - (spots[i] as Vector3)).normalized()
			var side := toward.cross(Vector3.UP).normalized()
			r.global_transform = Transform3D(Basis(side, toward, side.cross(toward)), spots[i])
