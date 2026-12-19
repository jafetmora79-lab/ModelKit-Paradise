class_name FocusBuild
extends Node
## One focus system for two jobs on the real workbench: looking closely at a part ("inspect") and joining two
## components ("pair"). Both rotate about the visual centre and use the bench camera; joining goes through
## Workbench.merge, so connector metadata and sub-assemblies are exactly the free-drag ones.

const VIEW_YAW := PI + 0.55
const VIEW_PITCH := 1.0
const OUTLINE_SHADER := """
shader_type spatial;
render_mode unshaded, cull_front, depth_draw_opaque, shadows_disabled;
uniform vec4 col : source_color = vec4(0.3, 1.0, 0.4, 1.0);
uniform float width = 2.4;
uniform float pulse = 0.0;
void vertex() {
	vec4 clip = PROJECTION_MATRIX * (MODELVIEW_MATRIX * vec4(VERTEX, 1.0));
	vec3 n = normalize(mat3(MODELVIEW_MATRIX) * NORMAL);
	vec2 d = (PROJECTION_MATRIX * vec4(n, 0.0)).xy;
	float w = width * (1.0 + 0.3 * pulse * sin(TIME * 6.0));
	if (length(d) > 0.00001) {
		clip.xy += normalize(d) * w * 2.0 / VIEWPORT_SIZE * clip.w;
	}
	POSITION = clip;
}
void fragment() {
	ALBEDO = mix(col.rgb, vec3(1.0), pulse * 0.3 * (0.5 + 0.5 * sin(TIME * 6.0)));
}
"""
const OUTLINE_COLORS := {
	"sel": Color(0.96, 0.96, 0.96), "red": Color(1.0, 0.25, 0.2),
	"yellow": Color(1.0, 0.82, 0.2), "ready": Color(0.3, 1.0, 0.45),
}

var wb: Workbench
var sel: Array = []                  # [component 1, component 2] picked on the bench
var base: PhysObj                    # pair: held still, receives
var mover: PhysObj                   # pair: the active piece, moved and rotated by the player
var subject: PhysObj                 # inspect
var state := ""                      # "" | "red" | "yellow" | "green"
var docking := false                 # the connectors are close and lined up: the two pieces may overlap (peg into socket)
var joint: Dictionary = {}
var _home_xf: Dictionary = {}        # PhysObj -> where it was taken from
var _view: Array = []
var _drag := false
var _spin_on: PhysObj
var _spin_rel := Vector2.ZERO        # right-drag motion waiting for the next physics tick
var _mouse := Vector2.ZERO
var _orbit := false
var _pan := false
var _plane := Vector3.ZERO
var _grab := Vector3.ZERO
var _press_at := Vector2.ZERO
var _press_obj: PhysObj
var _busy := false
var _sel_id := 0
var _noted: Dictionary = {}          # module names already announced
var _flash := 0.0
var _no_assist := false             # after R the alignment help stays off until the player touches the piece again
var _start_xf: Dictionary = {}       # PhysObj -> pose it had when focused assembly arranged it (R returns there)
var _hint: Label
var _mats: Dictionary = {}
var _outlines: Dictionary = {}       # part mesh -> [outline node, style]


func setup(w: Workbench) -> void:
	wb = w
	process_physics_priority = 10        # after the bench's own tick
	_warm_up.call_deferred()


## Compile the four outline shaders now, behind a tiny box in front of the camera for a few frames, instead of on the first
## join (that first use cost 50-110 ms: a visible freeze).
func _warm_up() -> void:
	if wb == null or wb.rig == null or wb.rig.camera == null:
		return
	# the real part meshes, not a box: the shader variant depends on the vertex format (tangents, UV2), so a box leaves the
	# real first use uncompiled
	var meshes: Array = []
	for k in wb.kit.parts:
		var m: Mesh = (wb.kit.parts[k] as MeshInstance3D).mesh
		if m != null:
			meshes.append(m)
			if meshes.size() >= 2:
				break
	var holder := Node3D.new()
	wb.rig.camera.add_child(holder)
	holder.position = Vector3(0, 0, -0.6)
	for style in ["sel", "red", "yellow", "ready"]:
		for m in meshes:
			var mi := MeshInstance3D.new()
			mi.mesh = m
			var sz := (m as Mesh).get_aabb().get_longest_axis_size()
			mi.scale = Vector3.ONE * (0.002 / maxf(sz, 0.001))
			mi.material_override = _outline_mat(style)
			mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			holder.add_child(mi)
	for i in 4:
		await get_tree().process_frame
	holder.queue_free()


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
	wb.place_checked(o, xf)


func spin_drag(o: PhysObj, rel: Vector2) -> void:
	var cam := wb.rig.camera.global_basis
	spin(o, Basis(cam.y.normalized(), rel.x * 0.012) * Basis(cam.x.normalized(), rel.y * 0.012))


# Dense hull pairs make GodotPhysics contact normals extremely expensive. While
# both pieces are held, use their support points in 26 directions for queries.
# Keep the real hull for every loose-body interaction and for mass properties.
func _focus_hulls(o: PhysObj) -> void:
	for c: CollisionShape3D in wb._shapes_of(o):
		var hull := c.shape as ConvexPolygonShape3D
		if hull == null or c.has_meta("bench_hull"):
			continue
		var points := hull.points
		if points.size() <= 26:
			continue
		var support := PackedVector3Array()
		for i in 27:
			if i == 13:
				continue
			var axis := Vector3(i % 3 - 1, (i / 3) % 3 - 1, i / 9 - 1)
			var best := points[0]
			for p in points:
				if p.dot(axis) > best.dot(axis):
					best = p
			if not support.has(best):
				support.append(best)
		if support.size() < 4:
			continue
		var proxy := ConvexPolygonShape3D.new()
		proxy.points = support
		proxy.margin = hull.margin
		c.set_meta("bench_hull", hull)
		c.shape = proxy


func _take(o: PhysObj) -> void:
	_home_xf[o] = o.global_transform
	o.set_held(true)
	o.collision_mask = 0
	o.collision_layer = Workbench.LAYER_FOCUS


func _give_back(o, instant := false) -> void:
	if o == null or not is_instance_valid(o) or o.is_queued_for_deletion():
		return
	for c: CollisionShape3D in wb._shapes_of(o):
		if c.has_meta("bench_hull"):
			c.shape = c.get_meta("bench_hull")
			c.remove_meta("bench_hull")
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
	_start_xf[o] = xf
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
	_flash = 0.0
	wb._base = a
	_take(a)
	_take(b)
	_layout(true)
	if wb.asm.between(a.get_meta("members"), b.get_meta("members")).is_empty():
		wb.say("These two do not connect - click another piece to swap it in, Esc to cancel")
	else:
		wb.say("Left-drag moves the active piece, right-drag turns it, middle-drag orbits, wheel zooms, S swaps, Esc exits")


## The pair is brought to the middle of the real cutting mat and lifted a little; every other piece stays where it lies.
## The first entry sets an overhead view; later offers keep whatever view the player has (no zooming out and back in).
func _layout(first := true) -> void:
	_focus_hulls(base)
	if _usable(mover):
		_focus_hulls(mover)
	# Every time (first entry, a swapped-in piece, after a join) both pieces go back to the middle of the mat, side by side
	# as the camera sees them and raised clear of it, and the camera centres on them: nothing wanders off screen.
	var yaw := VIEW_YAW if first else wb.rig.yaw
	var right := Vector3(cos(yaw), 0, -sin(yaw))
	var ra := radius(base)
	var rb := radius(mover) if _usable(mover) else 0.0
	var gap := ra + rb + 0.6
	var mid := Workbench.MAT.get_center()
	var at := Vector3(mid.x, maxf(2.6, maxf(ra, rb) + 1.2), mid.y)
	var half := 0.5 if _usable(mover) else 0.0
	_move_to(base, at - right * gap * half)
	if _usable(mover):
		_move_to(mover, at + right * gap * 0.5)
	var dist := clampf((gap + ra + rb) * 1.5 + 3.0, 7.0, 34.0)       # close-up: the pair and its connectors fill the view
	wb.rig.go(at, dist, yaw, VIEW_PITCH if first else wb.rig.pitch)


## The two roles trade places where they are: nothing jumps, the camera stays.
func swap() -> void:
	if wb.mode != "pair" or _busy or not _usable(mover) or not _usable(base):
		return
	_swap_roles()
	_drag = false
	_spin_on = null
	wb.say("Piece %s is active now: left-drag moves it, right-drag turns it" % _label(mover))


func _swap_roles() -> void:
	var t := base
	base = mover
	mover = t
	wb._base = base


func _label(o: PhysObj) -> String:
	var n: Array = []
	for k in (o.get_meta("members") as Dictionary).keys():
		n.append(str((wb.def.get("numbers", {}) as Dictionary).get(k, k)).replace("_", " "))
		if n.size() >= 2:
			break
	return ", ".join(n)


## The piece being worked: the active one, or the receiver when nothing else is chosen.
func active() -> PhysObj:
	return mover if _usable(mover) else (base if _usable(base) else null)


func _offer(o: PhysObj) -> void:
	if not _usable(o) or o == base or o == mover or _busy:
		return
	if _usable(mover):
		_give_back(mover)
	mover = o
	_take(o)
	_layout(false)
	if wb.asm.between(o.get_meta("members"), base.get_meta("members")).is_empty():
		wb.say("That piece does not connect to this one. Pick another, or Esc to finish")
	else:
		wb.say("Drag it to the assembly. Right-drag turns it, middle-drag orbits, wheel zooms")


## While two pieces are being joined each is solid to the other, until they are lined up to plug together.
func solid_partner(o: PhysObj) -> PhysObj:
	if wb.mode != "pair" or docking or _busy:
		return null
	if o == mover and _usable(base):
		return base
	if o == base and _usable(mover):
		return mover
	return null


func _frame_error() -> float:
	var a := wb._frame(mover).basis.orthonormalized()
	var b := wb._frame(base).basis.orthonormalized()
	return rad_to_deg((a * b.inverse()).get_rotation_quaternion().get_angle())


## Which connector pair is being approached, and how well.
func _judge(dt: float) -> void:
	state = ""
	joint = {}
	docking = false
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
	docking = ang < 50.0 and apart < 1.0 + 0.3 * (radius(base) + radius(mover))
	# while the mouse drags, the depth along the view is solved for the player (below), so only the sideways miss counts:
	# the colour then tells good or bad as the piece moves, exactly as it does with the keys
	var miss := apart
	if _drag:
		var view_axis := -cam.global_basis.z
		var off := pb - pa
		miss = (off - view_axis * off.dot(view_axis)).length()
	state = "green" if ang <= (12.0 if strict else 28.0) and best_d < (25.0 if strict else 50.0) and miss < (0.6 if strict else 1.5) else "yellow"
	# gentle help only once it is already nearly right: turn about the connector, never from far off
	if _drag or _spin_on != null:
		_no_assist = false
	if not strict and not _no_assist and _spin_on == null and ang < 45.0 and ang > 0.5 and best_d < 110.0:
		var q := (fb.basis.orthonormalized() * fa.basis.orthonormalized().inverse()).get_rotation_quaternion()
		spin(mover, Basis(Quaternion.IDENTITY.slerp(q, 1.0 - exp(-4.0 * dt))), pa)
	# depth is solved for the player while dragging (screen aim is enough); there is NO sideways pull: the player has to
	# bring the piece to the connector themselves (the sideways pull made pieces attach almost on their own)
	if _drag and best_d < 90.0:
		var fwd := -cam.global_basis.z
		var depth := fwd * (pb - pa).dot(fwd) * (1.0 - exp(-8.0 * dt))
		_plane += depth
		wb.slide_move(mover, depth)


func _join() -> void:
	if wb.sand_block(mover, base):
		return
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
		_layout(false)                           # the joined piece goes back to the middle, ready for the next one
		var done := _new_modules()
		_flash = 0.9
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


## The booklet's next recommended loose piece for this receiver (any compatible piece is still allowed).
func _next_candidate() -> PhysObj:
	var members: Dictionary = base.get_meta("members")
	for m in wb.kit.steps():
		for key in m.part_names:
			if members.has(key):
				continue
			for o in wb._clusters():
				if o != base and _usable(o) and (o.get_meta("members") as Dictionary).has(key) and not wb.asm.between(members, o.get_meta("members")).is_empty():
					return o
	var best: PhysObj = null
	for o in wb._clusters():
		if o != base and _usable(o) and not wb.asm.between(members, o.get_meta("members")).is_empty():
			if best == null or center(o).distance_to(center(base)) < center(best).distance_to(center(base)):
				best = o
	return best


func suggestion() -> String:
	var o := _next_candidate()
	if o == null:
		return "Nothing else fits yet"
	if (o.get_meta("members") as Dictionary).size() == 1 and not (wb.def.get("numbers", {}) as Dictionary).is_empty():
		return "Booklet suggests %s next - click it, or press N to fetch it" % _label(o)
	return "Click the next loose piece, or press N to fetch the next fitting one"


## N / the button: bring the next fitting loose piece up beside the growing assembly.
func next_piece() -> void:
	if wb.mode != "pair" or _busy or not _usable(base):
		return
	var o := _next_candidate()
	if o == null:
		wb.say("No loose piece fits this assembly right now")
		return
	_offer(o)


# Focused pieces use a private collision layer. Bench bodies never collide with
# that layer, so moving the pair cannot push or reposition the rest of the bench.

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
	var todo := wb.cleanup_list(o)
	if not todo.is_empty() and wb.owns_sander():
		wb.say("Needs cleanup (%d spots): hold F and rub the cut marks. Drag turns the piece, Esc puts it back" % todo.size())
	elif not todo.is_empty():
		wb.say("Rough cuts on this piece. A sanding tool (HobbySupply) would clean them; building with them lowers the rating")
	else:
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
			wb.rig.go(wb.home_view()[0], wb.home_view()[1], Workbench.HOME[1], Workbench.HOME[2])
		wb.refresh_coach()
		wb._changed()


# ------------------------------------------------------------------ input (only while focused)
# Controls: left-click picks the active piece, left-drag moves it, right-drag turns it (never the camera),
# middle-drag orbits the camera (Shift pans), wheel zooms, S swaps, Esc leaves. Writes to the frozen bodies
# happen in the physics tick (a transform set from an input callback is overwritten by the physics step).

func _hit(pos: Vector2) -> PhysObj:
	var h := wb._ray(pos, Workbench.LAYER_FOCUS)
	return null if h.is_empty() else h["collider"] as PhysObj


func handle(event: InputEvent) -> void:
	var rig := wb.rig
	var cam := rig.camera
	if event is InputEventMouse:
		_mouse = (event as InputEventMouse).position
	if event is InputEventMouseButton:
		var e := event as InputEventMouseButton
		match e.button_index:
			MOUSE_BUTTON_LEFT:
				if e.pressed:
					_press_at = e.position
					_press_obj = _hit(e.position)
					if wb.mode == "inspect":
						_spin_on = subject
					elif e.double_click and not _busy and wb.mode == "pair" and _usable(_press_obj) and (_press_obj == mover or _press_obj == base):
						var look := _press_obj                 # double-click: look at this piece closely
						_drag = false
						leave(false, true)
						enter_inspect(look)
					elif not _busy and (_press_obj == mover or _press_obj == base) and _usable(_press_obj):
						if _press_obj == base and _usable(mover):
							_swap_roles()                  # clicking the other piece makes it the active one
						var who := active()                # after a join there is one piece left: it can be moved too
						_drag = who != null
						if who != null:
							_plane = center(who)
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
				# always the active piece, wherever the cursor is: right-drag never orbits the camera
				_spin_on = (subject if wb.mode == "inspect" else active()) if e.pressed else null
				_spin_rel = Vector2.ZERO
			MOUSE_BUTTON_MIDDLE:
				_orbit = e.pressed and not e.shift_pressed
				_pan = e.pressed and e.shift_pressed
			MOUSE_BUTTON_WHEEL_UP, MOUSE_BUTTON_WHEEL_DOWN:
				if e.pressed:
					var up := e.button_index == MOUSE_BUTTON_WHEEL_UP
					var tgt: PhysObj = subject if wb.mode == "inspect" else active()
					if up and _usable(tgt):
						rig.target = rig.target.lerp(center(tgt), 0.25)       # zoom in toward the piece being worked, not the old centre
					rig.distance = clampf(rig.distance * (0.88 if up else 1.14), 1.5, 60.0)
					if _drag and _usable(active()):                            # zooming mid-drag: the piece stays put, the grab is re-measured
						rig._apply()
						_plane = center(active())
						_grab = _plane - _mouse_on_plane(_mouse)
	elif event is InputEventMouseMotion:
		var m := event as InputEventMouseMotion
		if _spin_on != null and is_instance_valid(_spin_on):
			_spin_rel += m.relative
		if _orbit:
			rig.yaw -= m.relative.x * 0.006
			rig.pitch = clampf(rig.pitch + m.relative.y * 0.006, 0.05, 1.5)
		elif _pan:
			var k := rig.distance * 0.0016
			rig.target += (-cam.global_basis.x * m.relative.x + cam.global_basis.y * m.relative.y) * k
	elif event is InputEventKey and event.pressed and not event.echo:
		match (event as InputEventKey).keycode:
			KEY_ESCAPE, KEY_SPACE: wb.leave_mode()
			KEY_S: swap()
			KEY_N: next_piece()
			KEY_H: wb._toggle_ghosts()
			KEY_R: reset_active()


## The mouse on the camera-facing plane through the dragged piece.
func _mouse_on_plane(pos: Vector2) -> Vector3:
	var cam := wb.rig.camera
	var p := Plane(cam.global_basis.z.normalized(), _plane)
	var hit = p.intersects_ray(cam.project_ray_origin(pos), cam.project_ray_normal(pos))
	return _plane if hit == null else hit


# ------------------------------------------------------------------ per frame

## R: the active piece goes back to the pose it had when focused assembly arranged it. Nothing is aligned or joined.
func reset_active() -> void:
	var o: PhysObj = subject if wb.mode == "inspect" else active()
	if not _usable(o) or _busy or not _start_xf.has(o):
		return
	_drag = false
	_no_assist = true
	var from := o.global_transform
	var to: Transform3D = _start_xf[o]
	# held bodies are frozen: only physics-tick writes stick; the start pose is known good, so no collision blocking
	var tw := create_tween().set_process_mode(Tween.TWEEN_PROCESS_PHYSICS)
	tw.tween_method(func(t: float):
		if is_instance_valid(o):
			o.global_transform = from.interpolate_with(to, t), 0.0, 1.0, 0.3).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	wb.say("Piece reset to where it started")


## Held keys act on the active piece only, relative to the camera: arrows turn it, Shift+arrows nudge it, Q/E roll it.
func _keys(dt: float) -> void:
	var o: PhysObj = subject if wb.mode == "inspect" else active()
	if not _usable(o) or _busy:
		return
	var cam := wb.rig.camera.global_basis
	var h := int(Input.is_key_pressed(KEY_RIGHT)) - int(Input.is_key_pressed(KEY_LEFT))
	var v := int(Input.is_key_pressed(KEY_DOWN)) - int(Input.is_key_pressed(KEY_UP))
	var roll := int(Input.is_key_pressed(KEY_Q)) - int(Input.is_key_pressed(KEY_E))
	if Input.is_key_pressed(KEY_SHIFT):
		if h != 0 or v != 0:
			wb.slide_move(o, (cam.x.normalized() * h - cam.y.normalized() * v) * 3.0 * dt)
		h = 0
		v = 0
	if h != 0 or v != 0 or roll != 0:
		_no_assist = false
		var r := Basis(cam.y.normalized(), h * 2.0 * dt) * Basis(cam.x.normalized(), v * 2.0 * dt) * Basis(cam.z.normalized(), roll * 2.0 * dt)
		spin(o, r)


func _physics_process(dt: float) -> void:
	if wb == null or (wb.mode != "pair" and wb.mode != "inspect"):
		return
	_keys(dt)
	if _spin_on != null and is_instance_valid(_spin_on):
		if _spin_rel != Vector2.ZERO:
			spin_drag(_spin_on, _spin_rel)
			_spin_rel = Vector2.ZERO
	if _drag and _usable(active()) and not _busy:
		var want := _mouse_on_plane(_mouse) + _grab
		var now := center(active())
		wb.slide_move(active(), (want - now) * (1.0 - exp(-30.0 * dt)))


func _process(dt: float) -> void:
	if wb == null:
		return
	if (wb.mode == "pair" and not _usable(base) and not _busy) or (wb.mode == "inspect" and not _usable(subject)):
		leave()
	sel = sel.filter(func(o): return _usable(o))
	_judge(dt)
	_flash = maxf(0.0, _flash - dt)
	_sync_outlines()
	_show_hint()


func _show_hint() -> void:
	if _hint == null and wb._hud != null:
		_hint = Label.new()
		_hint.text = "Arrows: Rotate | Q/E: Roll | Shift + Arrows: Move | R: Reset | S: Swap | Esc: Exit"
		_hint.add_theme_font_size_override("font_size", 13)
		_hint.add_theme_color_override("font_color", Color(1, 1, 1, 0.75))
		_hint.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.8))
		_hint.add_theme_constant_override("outline_size", 4)
		_hint.mouse_filter = Control.MOUSE_FILTER_IGNORE
		_hint.set_anchors_preset(Control.PRESET_CENTER_TOP)
		_hint.grow_horizontal = Control.GROW_DIRECTION_BOTH
		_hint.position.y = 6
		wb._hud.add_child(_hint)
	if _hint != null:
		_hint.visible = wb.mode == "pair"


# ------------------------------------------------------------------ silhouette outlines

func _outline_mat(style: String) -> ShaderMaterial:
	if not _mats.has(style):
		var sh := Shader.new()
		sh.code = OUTLINE_SHADER
		var m := ShaderMaterial.new()
		m.shader = sh
		m.set_shader_parameter("col", OUTLINE_COLORS["ready" if style == "ready" else style])
		m.set_shader_parameter("pulse", 1.0 if style == "ready" else 0.0)
		_mats[style] = m
	return _mats[style]


## What should be outlined right now: selection white; the connection test overrides it while a piece is near.
func _wanted() -> Dictionary:
	var want := {}
	if wb.done:
		return want
	if wb.mode == "bench":
		for o in sel:
			want[o] = "sel"
	elif wb.mode == "pair":
		for o in [base, mover]:
			if _usable(o):
				want[o] = "sel"
		if state != "" and _usable(mover) and _usable(base):
			var style: String = {"red": "red", "yellow": "yellow", "green": "ready"}[state]
			want[mover] = style
			want[base] = style
		elif _flash > 0.0 and _usable(base):
			want[base] = "ready"
	return want


## Each member mesh gets a child hull with the same mesh, pushed out along its normals in screen space.
func _sync_outlines() -> void:
	var want := _wanted()
	var keep := {}
	for o in want:
		for key in (o.get_meta("members") as Dictionary).keys():
			var mi: MeshInstance3D = wb.kit.parts.get(key)
			if mi == null or not is_instance_valid(mi):
				continue
			keep[mi] = true
			var rec = _outlines.get(mi)
			if rec == null or not is_instance_valid(rec[0]):
				var ol := MeshInstance3D.new()
				ol.mesh = mi.mesh
				ol.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
				mi.add_child(ol)
				rec = [ol, ""]
				_outlines[mi] = rec
			if rec[1] != want[o]:
				rec[0].material_override = _outline_mat(want[o])
				rec[1] = want[o]
	for mi in _outlines.keys():
		if not keep.has(mi):
			var rec: Array = _outlines[mi]
			if is_instance_valid(rec[0]):
				rec[0].queue_free()
			_outlines.erase(mi)
