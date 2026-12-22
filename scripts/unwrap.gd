class_name Unwrap
extends Node3D
## Shrink-wrap on a new retail box: flip it, two diagonal cuts, pull the film off, box upright again (wrap/seal.gd).
## A stand-in copy of the closed cover carries the film; the real box is hidden meanwhile and comes back untouched.
## Progress is kept in Workbench.wrap_state, which is part of the build save.

const Seal := preload("res://wrap/seal.gd")
const OVERHEAD := 1.36            # camera pitch over the underside

## Script-driven test runs (godot -s) open boxes through code; they get the wrap only when they ask for it.
static var enabled := not ("-s" in OS.get_cmdline_args() or "--script" in OS.get_cmdline_args())

var wf: Workbench
var seal: Node3D
var _anchor: Node3D               # where the stand-in is; the turner under it is rotated and raised by the seal
var _turner: Node3D
var _guide: Control
var _flip_btn: Button
var _quick_btn: Button
var _hidden: Array[Button] = []
var _phase := -1
var _dragging := false
var _from: Array = []              # the player's view when the box started to turn: the camera eases away from it


static func attach(w: Workbench, data: Dictionary) -> Unwrap:
	var u := Unwrap.new()
	u.wf = w
	w.add_child(u)
	u._build(data)
	return u


## True from the flip until the box is upright again: no box handling, no leaving the bench.
func busy() -> bool:
	return seal.phase > Seal.SEALED and seal.phase < Seal.DONE


func _build(data: Dictionary) -> void:
	var box := wf.box
	var size := box.lid_size()
	_anchor = Node3D.new()
	_anchor.name = "Unwrap"
	wf.main.add_child(_anchor)
	_turner = Node3D.new()
	_anchor.add_child(_turner)
	var proxy := Node3D.new()
	proxy.rotation.y = PI             # cancels the anchor's half turn: the print faces the way the real box does
	_turner.add_child(proxy)
	var lid := box._lid.duplicate() as Node3D
	for c in lid.get_children():
		if c is CollisionObject3D:
			c.free()
	proxy.add_child(lid)
	var bottom := MeshInstance3D.new()          # the sleeve is open underneath; upside down that would show
	var slab := BoxMesh.new()
	slab.size = Vector3(size.x, 0.12, size.z)
	bottom.mesh = slab
	bottom.material_override = RetailPackage.card_material(Color(0.60, 0.44, 0.27))
	bottom.position.y = 0.07
	proxy.add_child(bottom)
	_place(0.0)
	seal = Seal.new()
	_turner.add_child(seal)
	seal.sound.connect(_play)
	seal.setup(size, data)
	seal.removed.connect(_finish)
	box.visible = false

	_guide = Control.new()
	_guide.set_anchors_preset(Control.PRESET_FULL_RECT)
	_guide.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_guide.draw.connect(_draw_guide)
	wf._hud.add_child(_guide)
	_flip_btn = wf.add_tool_button("Flip box", func(): seal.turn())
	_quick_btn = wf.add_tool_button("Quick unwrap", func(): seal.quick())
	for b in [_flip_btn, _quick_btn]:
		(b.get_parent() as Control).move_child(b, 0 if b == _flip_btn else 1)
	for c in _quick_btn.get_parent().get_children():
		if c is Button and c != _flip_btn and c != _quick_btn and not (c as Button).text.get_slice(" (", 0) in ["Bench view", "Sound", "Pause"]:
			_hidden.append(c)
	wf.wrap_state = seal.state()
	_phase = seal.phase


## 0 = where the real box stands, 1 = over the clear cutting mat.
func _place(f: float) -> void:
	var body := wf._objs["box"] as Node3D
	var spot := Vector3(Workbench.MAT.get_center().x, body.global_position.y, Workbench.MAT.get_center().y)
	_anchor.global_position = body.global_position.lerp(spot, f) + Vector3(0, 0.075, 0)
	_anchor.rotation.y = lerp_angle(body.global_rotation.y + PI, PI, f)


func _away() -> bool:
	var hub = wf.main.get("hub")
	return hub != null and hub.away()


func _process(_dt: float) -> void:
	if FrameBudget.loading or seal == null:
		return
	if not wf.lid_on:                 # the box was opened some other way: nothing left to unwrap
		_finish()
		return
	var f := smoothstep(0.0, 1.0, float(seal.flip))
	_place(f)
	var here := not _away()
	if not busy():
		_from = [wf.rig.target, wf.rig.distance, wf.rig.yaw, wf.rig.pitch]
	elif here:
		_camera(f)
	for o in wf._shadows:             # the box's soft shadow waits where the box will come back to
		if o == wf._objs.get("box") and busy():
			(wf._shadows[o][0] as Node3D).visible = false
	for b in _hidden:
		b.visible = false
	_flip_btn.visible = seal.phase == Seal.SEALED
	_quick_btn.visible = seal.phase < Seal.RETURN
	_guide.visible = here
	_guide.queue_redraw()
	if seal.phase != _phase or (_dragging and not seal.dragging):
		_phase = seal.phase
		wf.wrap_state = seal.state()
		wf.refresh_coach()
		wf.save()
	_dragging = seal.dragging
	wf.wrap_state = seal.state()


func _camera(f: float) -> void:
	var view := wf.home_view()
	var mid := sin(f * PI)
	var h: float = seal.dims.y
	var spot := Vector3(Workbench.MAT.get_center().x, h, Workbench.MAT.get_center().y)
	var rig := wf.rig
	var target := (view[0] as Vector3).lerp(spot, f) + Vector3(0, mid * 2.0, 0)
	var distance := lerpf(view[1], 25.0 + h * 0.3, f) + mid * 6.0
	var yaw: float = Workbench.HOME[1]
	var pitch := lerpf(Workbench.HOME[2], OVERHEAD, f)
	# ease from wherever the player was looking; only on the way over, the way back ends on the home view
	var w := smoothstep(0.0, 0.5, float(seal.flip)) if seal.phase == Seal.TURN else 1.0
	if w < 1.0 and _from.size() == 4:
		target = (_from[0] as Vector3).lerp(target, w)
		distance = lerpf(_from[1], distance, w)
		yaw = lerp_angle(_from[2], yaw, w)
		pitch = lerpf(_from[3], pitch, w)
	rig.target = target
	rig.distance = distance
	rig.yaw = yaw
	rig.pitch = pitch


func _finish() -> void:
	if seal == null:
		return
	var was_busy: bool = busy() or seal.phase == Seal.DONE
	seal = null
	wf.wrap_state = {"stage": Seal.DONE}
	wf.box.visible = true
	_anchor.queue_free()
	_guide.queue_free()
	_flip_btn.queue_free()
	_quick_btn.queue_free()
	for b in _hidden:
		b.visible = b != wf._display_btn and b != wf._studio_btn and b != wf._leave_btn and b != wf._swap_btn and b != wf._next_btn and b != wf._build_btn
	wf.unwrap = null
	wf._press = {}
	if was_busy and not _away():
		wf._home(false)
	wf.refresh_coach()
	wf.save()
	queue_free()


func hint() -> String:
	return ["New box, still shrink-wrapped. Press Flip box (or Quick unwrap)",
		"Turning the box over...",
		"Cut 1 of 2: hold the orange dot and drag along the line",
		"Cut 2 of 2: drag from the other corner",
		"Grab the blue dot and pull to the right",
		"Turning the box back...",
		"Unwrapped"][seal.phase]


## Called by the workbench before its own input handling. True = swallowed.
func blocks(event: InputEvent) -> bool:
	if event is InputEventKey:
		return event.keycode != KEY_ESCAPE          # Escape still opens the pause menu
	if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT:
		seal.handle(event)
		return true                                   # the box cannot be picked up or opened while wrapped
	if event is InputEventMouseMotion and seal.dragging:
		seal.handle(event)
		return true
	return busy()


## A release over the interface must still let go of the cutter or the film.
func _input(event: InputEvent) -> void:
	if seal != null and seal.dragging and event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT and not event.pressed:
		seal.handle(event)


func _notification(what: int) -> void:
	if seal == null:
		return
	if what == NOTIFICATION_WM_WINDOW_FOCUS_OUT or what == NOTIFICATION_APPLICATION_FOCUS_OUT:
		seal.dragging = false
	elif what == NOTIFICATION_WM_CLOSE_REQUEST:
		wf.wrap_state = seal.state()
		wf.save()


func _play(kind: String) -> void:
	var name: String = {"click": "tick", "slice": "paper", "rip": "rip"}.get(kind, "crinkle" if randf() < 0.5 else "crinkle2")
	if wf.box._sfx.playing and (kind == "slice" or kind == "rustle"):
		return
	wf.box._play(name)


func _draw_guide() -> void:
	if seal != null and seal.phase == Seal.SEALED:      # off screen: gets the line and dot shaders ready before the first cut
		_guide.draw_line(Vector2(-90, -90), Vector2(-60, -90), Color.WHITE, 3, true)
		_guide.draw_dashed_line(Vector2(-90, -70), Vector2(-60, -70), Color.WHITE, 3, 11)
		_guide.draw_circle(Vector2(-75, -50), 8, Color.WHITE)
	if seal == null or seal.phase < Seal.CUT_A or seal.phase > Seal.PEEL:
		return
	var peeling: bool = seal.phase == Seal.PEEL
	var c := Color("60fff2") if peeling else Color("ff942e")
	var p: Vector2 = seal.project(seal.value())
	var end: Vector2 = seal.project(1.0)
	if not peeling:
		var cam := _guide.get_viewport().get_camera_3d()
		for i in 2:
			var t: float = seal.a if i == 0 else seal.b
			if t <= 0.0:
				continue
			var start: Vector3 = seal.corners[i]
			var s := cam.unproject_position(seal.to_global(start))
			var e := cam.unproject_position(seal.to_global(start.lerp(seal.corners[i + 2], t)))
			_guide.draw_line(s, e, Color("443623"), 3, true)
			_guide.draw_line(s + Vector2.DOWN * 2, e + Vector2.DOWN * 2, Color("fff3d4"), 1, true)
	_guide.draw_dashed_line(p, end, Color("142034"), 6, 11)
	_guide.draw_dashed_line(p, end, c, 3, 11)
	_guide.draw_circle(p, 14, Color("122035"))
	_guide.draw_circle(p, 10, c)
	_guide.draw_circle(end, 8, Color("122035"))
	_guide.draw_circle(end, 5, Color.WHITE)
