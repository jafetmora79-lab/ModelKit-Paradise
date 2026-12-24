class_name Workbench
extends Node
## Physical Workbench V2: one bench, every object loose. Box -> cover, booklet, bags -> torn bags -> runners -> gate cuts ->
## loose parts that plug into each other wherever they lie. Nothing is step-gated; the booklet only advises.
## Kit keeps the part/gate/paint data; BoxScene + BagHandling keep the packaging; this owns input, objects and the save.

const FLOOR_Y := 0.07
## Centimetres per bench unit. Kits, runners, box and tools are built in bench units, so on screen they are this much larger than
## their numbers. The room is authored in centimetres and drawn at 1 / KIT_SCALE; nothing in the build code is rescaled.
const KIT_SCALE := 2.25
const HALF_X := 240.0 / KIT_SCALE / 2.0 - 1.0        # the 240 x 110 cm desk, play area inside a rim
const HALF_Z := 110.0 / KIT_SCALE / 2.0 - 1.0
const MAT := Rect2(-60.0 / KIT_SCALE, -51.6 / KIT_SCALE, 120.0 / KIT_SCALE, 70.0 / KIT_SCALE)     # 120 x 70 cm, towards the player
const NIPPER_SIZE := 13.0 / (6.5 * KIT_SCALE)       # 13 cm long whatever the kit scale
const NIPPER_HOME := Vector3(-75.0 / KIT_SCALE, 0.55, -25.0 / KIT_SCALE)
const TRAY_HOME := Vector2(-85.0 / KIT_SCALE, 12.0 / KIT_SCALE)
const ZOOM_MAX := 150.0 / KIT_SCALE                  # furthest the wheel goes: the same distance in the room
const BOOK := Vector2(18.0, 9.8)        # the open booklet
const BOOK_PX := Vector2i(1140, 620)
## Legacy drag-to-snap. Off: normal dragging never connects pieces (the code stays for a possible optional mode).
const FREE_ASSEMBLY := false
const CUT_H := 2.2                          # runner height leaves room for pieces to drop
const BUILD_AT := Vector3(7.5, 2.6, 5.5)
const TRAY := Vector3(14.0, 1.2, 10.0)  # organizer: width, wall height, depth
const HOME_TARGET := Vector3(0, 0, -4.5 / KIT_SCALE)
const HOME := [49.0 * 1.5 / KIT_SCALE, PI, 1.1]          # distance, yaw, pitch
const TIP := Vector3(0, 0, 2.5 * NIPPER_SIZE)        # nipper cutting point, from the body centre

var main: Node3D
var kit: Kit
var rig: OrbitCamera
var def: Dictionary
signal pause_requested       # Esc on the bare bench: main opens the pause menu

var box: BoxScene
var manual: Manual
var booklet: BookletHost                 # the illustrated paper booklet (classic `manual` stays as the fallback)
var _bk_step := -1                       # the step the reader was on when the booklet was last closed
var diagram: Diagram
var asm: Assembly
var sounds: WbSounds
var finish := ""
var view := "package"                   # BagHandling only tears in the close-up state; here the bench is always that
var active_step := 0
var coach: Label
var lid_on := true
var unwrap: Unwrap                     # shrink-wrap still on the box (null otherwise)
var wrap_state := {}                   # its progress, saved with the build
var lid_nested := false              # the removed cover lies upside down on the desk with the open box sitting in it
var box_parked := false              # the closed box stands on the rolling tool cabinet
var manual_out := false
var done := false
var stream: StreamManager            # HobbyLive (owned by Main); null in tests that build a bare bench
var _offline_pay := 0                # what finishing without a stream paid (saved, shown on the completion card)

var _objs: Dictionary = {}              # uid -> PhysObj
var _bar: Control
var _row: HBoxContainer
var _ask: Control
var _paint_popup: Control
var _offer_t := 0.0
var _display_btn: Button
var studio: PaintStudio                  # Paint It Myself workflow of this build (null: classic flow)
var _studio_btn: Button
var _frame_btn: Button
var _ghost_btn: Button
var _fit_btn: Button
var _gather_btn: Button
var _nest_btn: Button
var _park_btn: Button
var _nippers: Nippers
const BIN_AT := Vector3(40.0, 0.07, -28.0)         # the chute above the waste bin: the open left end of the desk as the player sees it (the drawer pod is at the other end)
const BIN_STAND := Vector3(40.0, 0.0, -28.0)       # the bin itself stands on the floor under the chute, beside the leg
const BIN_R := 4.0

var focus_build: FocusBuild
var _hud: Control
var _panel: Control
var _build_time := 0.0
var _celebrated := false
var _zoom_back: Array = []                # camera before zooming onto a held part
var _swap_btn: Button
var _next_btn: Button
var _turn_rel := Vector2.ZERO
var _cutting := false
var _cut_tw: Tween
var _nip_tw: Tween
var _press: Dictionary = {}             # {obj, at, normal}
var _held: PhysObj
var waste_bin: WasteBin
var quality: Dictionary = {}              # part key -> [gate records]: how each gate was cut, nubs left, damage (see GateQuality)
var _cut_f := 0.5                          # where the blades are on the hovered gate, as a fraction of its length from the part
var _cut_at := Vector3.ZERO
var _marker: MeshInstance3D
var _marker_mat: StandardMaterial3D
var _told_trim := false
var _hold_h := 2.0
var _hold_offset := Vector3.ZERO
var _hold_vel := Vector3.ZERO
var _turning := false
var _cand: Dictionary = {}              # best place the held part could plug into
var _ghosts := false
var _ghost_nodes: Array[MeshInstance3D] = []
var _orbit := false
var _pan := false
var _save_timer: Timer
var _loading := false
var _shadows: Dictionary = {}           # PhysObj -> [quad, footprint]
var _lost_t := 0.0
var _book_vp: SubViewport
var _spread: MeshInstance3D
var _view_before: Array = []             # camera before reading the booklet
var mode := "bench"                      # "bench" | "cut" | "build": camera and interaction state on the same desk
var _station: PhysObj                    # cut: the runner held level over the cutting area
var _nip_home := Transform3D.IDENTITY
var _gate: Dictionary = {}               # cut: the gate the jaws are on
var _base: PhysObj                       # build: the receiving assembly, held still
var _selected: PhysObj                   # last part or sub-assembly clicked
var _held_from := Vector2.ZERO
var _preview: Array[MeshInstance3D] = []
var _rings: Array[MeshInstance3D] = []
var _leave_btn: Button
var _build_btn: Button
var _move_btn: Button


func save_path() -> String:
	return Profile.build(def["id"])


static func save_exists(id: String) -> bool:
	return SafeSave.exists(Profile.build(id))


func clear_save() -> void:
	_loading = true                     # nothing may write it back while the scene reloads
	SafeSave.remove(save_path())


func look_at_bag(_i: int) -> void:      # BagHandling hook: the bench has one camera
	pass


# ------------------------------------------------------------------ setup

func setup(m: Node3D, k: Kit, r: OrbitCamera, d: Dictionary, hud: Control) -> void:
	main = m
	await FrameBudget.breathe()
	kit = k
	await FrameBudget.breathe()
	rig = r
	await FrameBudget.breathe()
	def = d
	await FrameBudget.breathe()
	kit.physical = true
	await FrameBudget.breathe()
	kit.guided = false
	await FrameBudget.breathe()
	rig.enabled = false
	await FrameBudget.breathe()
	_build_bench_bodies()
	await FrameBudget.breathe()
	sounds = WbSounds.new()
	await FrameBudget.breathe()
	add_child(sounds)
	await FrameBudget.breathe()
	asm = Assembly.new(kit)
	await FrameBudget.breathe()
	var ref := kit.get_node_or_null("Reference") as Node3D
	await FrameBudget.breathe()
	if ref:
		ref.visible = false
	for key in kit.parts:
		var pb := (kit.parts[key] as Node).get_node_or_null("PickBody")
		if pb:
			pb.free()
		(kit.parts[key] as MeshInstance3D).material_overlay = null

	box = BoxScene.new()
	await FrameBudget.breathe()
	box.name = "KitBox"
	await FrameBudget.breathe()
	main.add_child(box)
	await FrameBudget.breathe()
	box.kit_id = KitDefs.selected
	await FrameBudget.breathe()
	box.build(def["title"], def.get("bags", []))
	await FrameBudget.breathe()
	await box.fill_bags(kit)
	await FrameBudget.breathe()
	box.set_art(kit, KitPlan.meta(def, kit.total()))
	await FrameBudget.breathe()
	var body := _make("box", "box", 6.0, 0.02, 0.9, "cardboard")
	await FrameBudget.breathe()
	body.global_transform = _box_home()
	await FrameBudget.breathe()
	box.reparent(body, false)
	await FrameBudget.breathe()
	box.transform = Transform3D.IDENTITY
	await FrameBudget.breathe()
	body.flat_only = true
	await FrameBudget.breathe()
	_box_shapes(body, true)
	await FrameBudget.breathe()
	body.anchored = true
	await FrameBudget.breathe()
	body.set_held(false)
	await FrameBudget.breathe()
	_make_bin()
	await FrameBudget.breathe()
	focus_build = FocusBuild.new()
	await FrameBudget.breathe()
	add_child(focus_build)
	await FrameBudget.breathe()
	focus_build.setup(self)
	await FrameBudget.breathe()

	var nb := _make("nippers", "nippers", 1.0, 0.05, 0.8, "runner")
	await FrameBudget.breathe()
	_nippers = Nippers.new()
	await FrameBudget.breathe()
	_nippers.position = TIP
	await FrameBudget.breathe()
	_nippers.scale = Vector3.ONE * 2.0 * NIPPER_SIZE
	await FrameBudget.breathe()
	nb.add_child(_nippers)
	await FrameBudget.breathe()
	nb.add_box(Vector3(0, 0, 0), Vector3(2.6, 0.6, 5.2) * NIPPER_SIZE)
	await FrameBudget.breathe()
	nb.global_position = NIPPER_HOME
	await FrameBudget.breathe()
	nb.rotation.y = 0.5
	await FrameBudget.breathe()

	_make_tray()
	await FrameBudget.breathe()

	box.runner_taken.connect(_on_runner_taken)
	await FrameBudget.breathe()
	box.bag_changed.connect(func(): _changed())
	await FrameBudget.breathe()
	box.bag_opened.connect(_on_bag_emptied)
	await FrameBudget.breathe()
	kit.part_cut.connect(_on_part_cut)
	await FrameBudget.breathe()
	kit.paint_changed.connect(_changed)
	await FrameBudget.breathe()

	diagram = Diagram.new(kit)
	await FrameBudget.breathe()
	add_child(diagram)
	await FrameBudget.breathe()
	_book_vp = SubViewport.new()
	await FrameBudget.breathe()
	_book_vp.size = BOOK_PX
	await FrameBudget.breathe()
	_book_vp.transparent_bg = true
	await FrameBudget.breathe()
	_book_vp.render_target_update_mode = SubViewport.UPDATE_DISABLED
	await FrameBudget.breathe()
	add_child(_book_vp)
	await FrameBudget.breathe()
	manual = Manual.new()
	await FrameBudget.breathe()
	manual.on_desk = true
	await FrameBudget.breathe()
	_book_vp.add_child(manual)
	await FrameBudget.breathe()
	manual.setup(kit, diagram, self)
	await FrameBudget.breathe()
	manual.closed.connect(_on_book_closed)
	await FrameBudget.breathe()
	manual.step_turned.connect(func(_i): _changed())
	await FrameBudget.breathe()
	manual.page_changed.connect(func(_i): _changed())
	booklet = BookletHost.new()
	add_child(booklet)
	booklet.setup(kit, def)
	box.set_booklet_cover(booklet.cover())
	booklet.closed.connect(_on_booklet_closed)
	booklet.part_selected.connect(_locate_part)
	booklet.page_changed.connect(func(_n):
		sounds.play("paper")
		_changed())
	await FrameBudget.breathe()
	_build_hud(hud)
	await FrameBudget.breathe()
	_save_timer = Timer.new()
	await FrameBudget.breathe()
	_save_timer.one_shot = true
	await FrameBudget.breathe()
	_save_timer.wait_time = 1.0
	await FrameBudget.breathe()
	_save_timer.timeout.connect(func():
		save()                              # the save that follows something the player did
		if main != null and main.get("_player_hud") != null:
			(main.get("_player_hud") as PlayerHud).flash_saved())
	await FrameBudget.breathe()
	add_child(_save_timer)
	await FrameBudget.breathe()
	var every := Timer.new()            # things keep settling after the last click
	await FrameBudget.breathe()
	every.wait_time = 4.0
	await FrameBudget.breathe()
	every.autostart = true
	await FrameBudget.breathe()
	every.timeout.connect(save)
	await FrameBudget.breathe()
	add_child(every)
	await FrameBudget.breathe()
	_home(false)
	await FrameBudget.breathe()


func _build_bench_bodies() -> void:
	var floor_body := StaticBody3D.new()
	floor_body.collision_layer = PhysObj.LAYER_FLOOR
	floor_body.collision_mask = 0
	var mat := PhysicsMaterial.new()
	mat.friction = 0.9
	floor_body.physics_material_override = mat
	var walls := [[Vector3(0, FLOOR_Y - 2.0, 0), Vector3(HALF_X * 2 + 4, 4, HALF_Z * 2 + 4)]]
	for s in [-1.0, 1.0]:
		walls.append([Vector3(s * (HALF_X + 1.0), 10, 0), Vector3(2, 24, HALF_Z * 2 + 4)])
		walls.append([Vector3(0, 10, s * (HALF_Z + 1.0)), Vector3(HALF_X * 2 + 4, 24, 2)])
	for w in walls:
		var cs := CollisionShape3D.new()
		var sh := BoxShape3D.new()
		sh.size = w[1]
		cs.shape = sh
		cs.position = w[0]
		floor_body.add_child(cs)
	main.add_child(floor_body)


func _make(uid: String, kind: String, mass: float, bounce: float, friction: float, sound: String) -> PhysObj:
	var o := PhysObj.create(uid, kind, mass, bounce, friction, sound)
	main.add_child(o)
	o.hush(1.0)
	o.landed.connect(_on_landed)
	_objs[uid] = o
	return o


## Contact shadow under every loose object (see ContactShadow): footprint shaped and turned with the object, faint and wide when
## lifted, dark where it rests. The real shadows come from the desk lamp's shadow map; this only grounds the thin contact line.
func _shadow_for(o: PhysObj) -> Array:
	var q := ContactShadow.make(main, o.kind == "part" or o.kind == "nippers")
	return [q, Vector3.ZERO, -1, Vector3.ZERO, Transform3D.IDENTITY, 0]


func _contact_strength(kind: String) -> float:
	var lv := int(Graphics.s.get("contact", 2))
	var base := 0.34 if (kind == "manual" or kind == "bag") else (0.5 if kind == "part" else 0.46)
	return base * [0.0, 0.85, 1.0, 1.1][clampi(lv, 0, 3)]


func _update_shadows() -> void:
	for o in _shadows.keys():
		if not is_instance_valid(o) or o.is_queued_for_deletion():
			(_shadows[o][0] as Node).queue_free()
			_shadows.erase(o)
	var level := int(Graphics.s.get("contact", 2))
	for o in _objs.values():
		if not _shadows.has(o):
			_shadows[o] = _shadow_for(o)
		var rec: Array = _shadows[o]
		var q := rec[0] as MeshInstance3D
		var p := o as PhysObj
		q.visible = level > 0 and p.visible and not p.has_meta("stowed")
		if not q.visible:
			continue
		if rec[2] != p.get_child_count():       # footprint from the collision shapes, redone when they change
			rec[2] = p.get_child_count()
			var all := AABB()
			var first := true
			for c in p.get_children():
				if c is CollisionShape3D and (c as CollisionShape3D).shape != null:
					var b: AABB = (c as CollisionShape3D).transform * _shape_bounds((c as CollisionShape3D).shape)
					all = b if first else all.merge(b)
					first = false
			rec[1] = all.size
			rec[3] = all.get_center()
			rec[5] = -1                           # force a refit
		if p.sleeping and rec[5] == 1 and not p.held:
			continue                              # at rest and already fitted: nothing moves, nothing to redo
		var size: Vector3 = rec[1]
		var bas := p.global_basis
		var upright := bas.y.y > 0.75
		var yaw := 0.0
		var foot := Vector2.ZERO
		if upright:
			yaw = atan2(bas.x.z * -1.0, bas.x.x)
			foot = Vector2(size.x, size.z)
		else:                                     # lying on its side: the axis-aligned shadow of the rotated box
			foot = Vector2(absf(bas.x.x) * size.x + absf(bas.y.x) * size.y + absf(bas.z.x) * size.z, absf(bas.x.z) * size.x + absf(bas.y.z) * size.y + absf(bas.z.z) * size.z)
		var centre: Vector3 = p.global_transform * (rec[3] as Vector3)
		var height := p.global_position.y - _depth_below(p) - FLOOR_Y
		ContactShadow.fit(q, Vector3(centre.x, FLOOR_Y + 0.006, centre.z), yaw, foot, height, _contact_strength(p.kind) * 0.75, level, 6.0, size.y * (1.0 if upright else 0.7), false)
		rec[5] = 1 if height < 0.15 else 0


func _shape_bounds(sh: Shape3D) -> AABB:
	if sh is BoxShape3D:
		return AABB(-(sh as BoxShape3D).size / 2.0, (sh as BoxShape3D).size)
	var pts := (sh as ConvexPolygonShape3D).points
	var b := AABB(pts[0], Vector3.ZERO)
	for v in pts:
		b = b.expand(v)
	return b


func _drop_obj(o: PhysObj) -> void:
	_objs.erase(o.uid)
	o.queue_free()


func _on_landed(o: PhysObj, speed: float) -> void:
	var vol := clampf(speed * 2.0 - 16.0, -18.0, -3.0)
	if o.kind == "bag":
		box.play_crinkle()
	else:
		sounds.play(o.sound, vol)


func _box_shapes(o: PhysObj, closed: bool) -> void:
	for c in o.get_children():
		if c is CollisionShape3D:
			c.free()
	var w := box.box_w
	var d := box.box_d
	var t := BoxScene.WALL
	if closed:
		var out := box.lid_size()
		o.add_box(Vector3(0, out.y / 2.0, 0), out)
		o.mass = 6.0
		return
	o.add_box(Vector3(0, t / 2.0, 0), Vector3(w, t, d))
	var h := box.box_h - t
	for side in [-1.0, 1.0]:
		o.add_box(Vector3(0, t + h / 2.0, side * (d / 2.0 - t / 2.0)), Vector3(w, h, t))
		o.add_box(Vector3(side * (w / 2.0 - t / 2.0), t + h / 2.0, 0), Vector3(t, h, d - 2.0 * t))
	o.mass = 3.0


## Height of the cover body's centre above the bottom of the box when it is on.
func _lid_mid() -> float:
	return box.lid_size().y / 2.0


## While a script moves a body it collides with nothing (but can still be clicked).
func _ghost_through(o: PhysObj, on: bool) -> void:
	o.collision_mask = 0 if on else PhysObj.LAYER_OBJ | PhysObj.LAYER_FLOOR
	o.collision_layer = 0 if on else PhysObj.LAYER_OBJ


# ------------------------------------------------------------------ collision for manually controlled pieces
# Held pieces are frozen kinematic bodies moved by script, so the physics engine will not stop them. Every proposed move or
# turn is checked here against the bench, walls, lamp, shelf and the box/cover/organizer with the piece's own simple convex
# shapes (sweep for moves, overlap test for turns). Other loose pieces are not obstacles, so a valid join is never blocked.

const LAYER_FOCUS := 1 << 19  # query-only pair bodies; normal bench bodies do not mask this layer
const ENV_MASK := PhysObj.LAYER_FLOOR | BoxScene.LAYER | PhysObj.LAYER_OBJ | LAYER_FOCUS
var _ex_frame := -1
var _ex: Array[RID] = []


func _env_exclude(o: PhysObj) -> Array[RID]:
	var f := Engine.get_physics_frames()
	if f != _ex_frame:
		_ex_frame = f
		_ex = []
		for k in _objs:
			var x := _objs[k] as PhysObj
			if x.kind != "box" and x.kind != "lid" and x.kind != "tray":
				_ex.append(x.get_rid())
	var out: Array[RID] = _ex.duplicate()
	out.append(o.get_rid())
	if focus_build != null:
		var partner := focus_build.solid_partner(o)
		if partner != null:
			out.erase(partner.get_rid())
	return out


func _query(o: PhysObj, c: CollisionShape3D, xf: Transform3D, ex: Array[RID]) -> PhysicsShapeQueryParameters3D:
	var q := PhysicsShapeQueryParameters3D.new()
	q.shape = c.shape
	q.transform = xf * c.transform
	q.collision_mask = ENV_MASK
	q.exclude = ex
	return q


func _shapes_of(o: PhysObj) -> Array:
	return o.get_children().filter(func(c): return c is CollisionShape3D and (c as CollisionShape3D).shape != null and not (c as CollisionShape3D).disabled)


## True when the piece would not touch solid scenery at this transform.
func _clear(o: PhysObj, xf: Transform3D) -> bool:
	var space := main.get_world_3d().direct_space_state
	var ex := _env_exclude(o)
	for c in _shapes_of(o):
		if not space.intersect_shape(_query(o, c, xf, ex), 1).is_empty():
			return false
	return true


## Outward normal of the scenery under/next to this shape (zero when there is none).
func _normal_of(space: PhysicsDirectSpaceState3D, o: PhysObj, c: CollisionShape3D, ex: Array[RID], shift := Vector3.ZERO) -> Vector3:
	var q := _query(o, c, o.global_transform, ex)
	q.transform.origin += shift
	var info := space.get_rest_info(q)
	if info.is_empty():
		return Vector3.ZERO
	var n := (info["normal"] as Vector3).normalized()
	if n.dot(q.transform.origin - (info["point"] as Vector3)) < 0.0:
		n = -n
	return n


## Move by `delta`: stop at the first obstruction, then slide along it with what is left. Never stuck: a piece that already
## overlaps something may always move.
func slide_move(o: PhysObj, delta: Vector3) -> void:
	if delta.length() < 0.00001:
		return
	var space := main.get_world_3d().direct_space_state
	var ex := _env_exclude(o)
	var lifted := o.global_transform                    # resting on a surface is not "inside" it: test from just above
	lifted.origin.y += 0.06
	if not _clear(o, lifted):
		# overlapping already or overlapping already: drop only the part of the move that would go deeper, so the piece rests on the
		# surface, slides along it and can always move away
		for c in _shapes_of(o):
			var n := _normal_of(space, o, c, ex)
			if n == Vector3.ZERO:
				n = Vector3.UP
			delta -= n * minf(delta.dot(n), 0.0)
		o.global_position += delta
		return
	# fast path: overlap tests are ~100x cheaper than a swept cast. When the whole path (sampled every 0.25 units, which is
	# narrower than any piece) is clear, the sweep cannot hit anything, so skip it (this was most of the drag lag)
	var steps := maxi(1, ceili(delta.length() / 0.25))
	var open := true
	for i in range(steps, 0, -1):
		var probe := lifted
		probe.origin += delta * (float(i) / float(steps))
		if not _clear(o, probe):
			open = false
			break
	if open:
		o.global_position += delta
		return
	var rem := delta
	for it in 2:
		var xf := o.global_transform
		xf.origin.y += 0.06
		var best := 1.0
		var hit_shape: CollisionShape3D = null
		for c in _shapes_of(o):
			var q := _query(o, c, xf, ex)
			q.motion = rem
			var r := space.cast_motion(q)
			if r.size() >= 2 and r[0] < best:
				best = r[0]
				hit_shape = c
		o.global_position += rem * best
		if best >= 1.0 or hit_shape == null:
			return
		var n := _normal_of(space, o, hit_shape, ex, rem * 0.03)
		if n == Vector3.ZERO or n.dot(rem) > 0.0:
			n = -rem.normalized()
		rem = rem * (1.0 - best)
		rem -= n * minf(rem.dot(n), 0.0)
		if rem.length() < 0.0001:
			return


## Apply a turn (and the shift that goes with it) if it does not push the piece into scenery; otherwise lift it a little, or
## turn as far as is clear.
func place_checked(o: PhysObj, to: Transform3D) -> void:
	var from := o.global_transform
	if _clear(o, to) or not _clear(o, from):
		o.global_transform = to
		return
	for up in [0.1, 0.25, 0.5, 1.0]:          # low over the mat: rise just enough to finish the turn instead of getting stuck
		var raised := to
		raised.origin.y += up
		if _clear(o, raised):
			o.global_transform = raised
			return
	for t in [0.5, 0.25, 0.1]:
		var xf := from.interpolate_with(to, t)
		if _clear(o, xf):
			o.global_transform = xf
			return


## The camera never goes through the desk, the walls, the lamp or the shelf; it only slides in along its own line.
func _camera_guard() -> void:
	if mode != "pair" and mode != "inspect" and mode != "cut":
		return
	var from := rig.target
	var to := rig.camera.global_position
	var q := PhysicsRayQueryParameters3D.create(from, to)
	q.collision_mask = PhysObj.LAYER_FLOOR
	var hit := main.get_world_3d().direct_space_state.intersect_ray(q)
	if not hit.is_empty():
		var d := ((hit["position"] as Vector3) - from).length() * 0.9
		rig.distance = lerpf(rig.distance, minf(rig.distance, d), 0.3)


# ------------------------------------------------------------------ box, cover, booklet, bags

## Set something into the open box: it is placed once, stacked on what is already there, and then simply rides
## with the box. No simulation inside, so nothing can jitter, launch or shove the box.
func _store(o: PhysObj) -> void:
	var bx := _objs["box"] as PhysObj
	var half := _inside_size(bx)
	var all := _bounds_of(o)
	var yaw := roundf(wrapf(o.global_rotation.y - bx.global_rotation.y, -PI, PI) / (PI / 2.0)) * (PI / 2.0)
	var turned := absf(sin(yaw)) > 0.7
	if (all.size.z if turned else all.size.x) > half.x * 2.0 or (all.size.x if turned else all.size.z) > half.z * 2.0:
		yaw += PI / 2.0
	var box_in := Transform3D(Basis(Vector3.UP, yaw), Vector3.ZERO) * all
	var lim_x := maxf(0.0, half.x - box_in.size.x / 2.0)
	var lim_z := maxf(0.0, half.z - box_in.size.z / 2.0)
	var mid := box_in.get_center()
	var at := bx.global_transform.affine_inverse() * o.global_position
	var spots := [Vector2(clampf(at.x + mid.x, -lim_x, lim_x), clampf(at.z + mid.z, -lim_z, lim_z)),
		Vector2(-lim_x, -lim_z), Vector2(lim_x, -lim_z), Vector2(-lim_x, lim_z), Vector2(lim_x, lim_z), Vector2.ZERO]
	var best: Vector2 = spots[0]
	var floor_y := 1e9
	for sp in spots:
		var top := BoxScene.WALL
		var foot := Rect2(sp - Vector2(box_in.size.x, box_in.size.z) / 2.0, Vector2(box_in.size.x, box_in.size.z))
		for other in _objs.values():
			var p := other as PhysObj
			if p == o or not p.has_meta("stored"):
				continue
			var b: AABB = (p.get_meta("stowed") as Transform3D) * _bounds_of(p)
			if foot.intersects(Rect2(b.position.x, b.position.z, b.size.x, b.size.z)):
				top = maxf(top, b.end.y)
		if top < floor_y - 0.05:
			floor_y = top
			best = sp
	var rel := Transform3D(Basis(Vector3.UP, yaw), Vector3(best.x - mid.x, floor_y - box_in.position.y, best.y - mid.z))
	o.set_held(true)
	_ghost_through(o, true)
	var tw := create_tween()
	tw.tween_property(o, "global_transform", bx.global_transform * rel, 0.25).set_trans(Tween.TRANS_CUBIC)
	tw.tween_callback(func():
		if is_instance_valid(o) and o != _held and not lid_on:
			_mark_stored(o, rel)
			sounds.play(o.sound, -12.0)
			_changed())


func _mark_stored(o: PhysObj, rel: Transform3D) -> void:
	_stow(o, rel)
	o.set_meta("stored", true)
	o.held = false
	o.add_collision_exception_with(_objs["box"])
	o.collision_layer = PhysObj.LAYER_OBJ


func _forget_stored(o: PhysObj) -> void:
	for m in ["stored", "stowed", "holder"]:
		if o.has_meta(m):
			o.remove_meta(m)


## Whatever sticks up out of the box and would be in the way of the cover.
func _obstruction() -> PhysObj:
	var bx := _objs["box"] as PhysObj
	var inv := bx.global_transform.affine_inverse()
	var out := box.lid_size()
	for o in _objs.values():
		var p := o as PhysObj
		if p == bx or p == _held or p.kind == "lid" or p.has_meta("binned"):
			continue
		var b: AABB = (inv * p.global_transform) * _bounds_of(p)
		var m := b.get_center()
		if absf(m.x) < out.x / 2.0 and absf(m.z) < out.z / 2.0 and b.end.y > box.box_h + 0.15 and b.position.y < box.box_h * 2.0:
			return p
	return null


func _make_bin() -> void:
	waste_bin = WasteBin.new()
	main.add_child(waste_bin)
	waste_bin.build(Vector3(BIN_AT.x, BIN_AT.y, BIN_STAND.z), HobbyRoom.FLOOR / KIT_SCALE, BIN_STAND.x)


## The bin's lid follows what the player carries: open while something throwable is near the chute, closed otherwise.
## A runner with its pieces gone is just a thin frame: hard to click. While it is empty it gets a generous flat pick pad
## covering the whole sprue, so it can be grabbed anywhere and carried to the bin or moved aside.
var _pad_t := 0.0


func _tick_pads(dt: float) -> void:
	_pad_t -= dt
	if _pad_t > 0.0:
		return
	_pad_t = 0.25
	for k in _objs:
		var o := _objs[k] as PhysObj
		if o.kind != "runner" or not o.has_meta("rn"):
			continue
		var pad := o.get_node_or_null("Pad") as CollisionShape3D
		var want := _runner_empty(o.get_meta("rn")) and not o.has_meta("binned")
		if want and pad == null:
			var size: Vector3 = o.get_meta("frame_size")
			pad = o.add_box(o.get_meta("frame_off"), Vector3(size.x + 1.4, maxf(size.y, 0.9), size.z + 1.4))
			pad.name = "Pad"
		elif not want and pad != null:
			o.remove_child(pad)
			pad.queue_free()


func _tick_bin(dt: float) -> void:
	if waste_bin == null:
		return
	var carrying := _held != null and _held.kind != "lid" and _disposable(_held)
	var near := false
	if carrying:
		near = Vector2(_held.global_position.x - BIN_AT.x, _held.global_position.z - BIN_AT.z).length() < BIN_R * 2.6 or _aiming_at_bin()
	waste_bin.update(dt, carrying, near, carrying)


## The mouse points at the waste bin (its lid or any part of its body): dropping now throws the held rubbish away, however far the item is.
func _aiming_at_bin() -> bool:
	if waste_bin == null or rig == null or rig.camera == null:
		return false
	var pos := get_viewport().get_mouse_position()
	return waste_bin.aimed_at(rig.camera.project_ray_origin(pos), rig.camera.project_ray_normal(pos))


func _disposable(o: PhysObj) -> bool:
	if o.kind == "runner":
		return _runner_empty(o.get_meta("rn"))
	if o.kind == "bag":
		var i := int(o.uid.trim_prefix("bag"))
		return box.bag_state[i] == "open" or box.bag_state[i] == "gone" or (box.bag_state[i] == "torn" and (box.bag_out[i] as Array).size() >= (box._bag_proxies[i] as Array).size())
	return false


## Thrown away: kept (hidden) so the save and the booklet still know about it.
func _bin_it(o: PhysObj) -> void:
	_forget_stored(o)
	o.set_meta("binned", true)
	o.set_held(true)
	_ghost_through(o, true)
	o.global_position = BIN_AT + Vector3(0, 0.3, 0)
	o.visible = false


## Things lying in a container travel with it; under the box cover they are also hidden.
func _stow_contents(hide: bool, holder := "box") -> void:
	var c := _objs[holder] as PhysObj
	var inv := c.global_transform.affine_inverse()
	var top := box.box_h + 0.5 if holder == "box" else TRAY.y + 3.0
	for o in _objs.values():
		var p := o as PhysObj
		if p == c or p.kind == "lid" or p == _held or p.has_meta("binned"):
			continue
		if p.has_meta("stowed"):
			if hide and p.has_meta("stored") and p.get_meta("holder") == holder:
				p.visible = false
				p.collision_layer = 0
			continue
		var l := inv * p.global_position
		if _within(c, p.global_position) and l.y > -0.5 and l.y < top:
			_stow(p, inv * p.global_transform)
			p.set_meta("holder", holder)
			p.visible = not hide


func _stow(o: PhysObj, rel: Transform3D) -> void:
	o.set_meta("stowed", rel)
	o.set_meta("holder", "box")
	o.freeze = true
	o.collision_layer = 0
	o.collision_mask = 0


func _unstow_all() -> void:
	for o in _objs.values():
		var p := o as PhysObj
		if p.has_meta("stored"):                      # put away on purpose: still neatly in the box
			p.visible = true
			p.collision_layer = PhysObj.LAYER_OBJ
		elif p.has_meta("stowed"):
			p.remove_meta("stowed")
			p.collision_layer = PhysObj.LAYER_OBJ
			p.collision_mask = PhysObj.LAYER_OBJ | PhysObj.LAYER_FLOOR
			p.visible = true
			p.freeze = false
			p.sleeping = false
			p.hush()


## The art cover comes off the box as its own object, starting exactly where it was.
func take_lid() -> PhysObj:
	var bx := _objs["box"] as PhysObj
	var lid := _make("lid", "lid", 1.2, 0.02, 0.8, "cardboard")
	lid.flat_only = true
	var mid := _lid_mid()
	lid.global_transform = bx.global_transform * Transform3D(Basis(Vector3.UP, box.lid_yaw), Vector3(0, mid, 0))
	box._lid.reparent(lid, false)
	box._lid.transform = Transform3D(Basis.IDENTITY, Vector3(0, -mid, 0))
	box._set_clickable(box._lid, false)
	var out := box.lid_size()
	var t := BoxScene.WALL
	lid.add_box(Vector3(0, mid - t / 2.0, 0), Vector3(out.x, t, out.z))
	var h := box.box_h - 0.05
	var y := 0.05 + h / 2.0 - mid
	for side in [-1.0, 1.0]:
		lid.add_box(Vector3(0, y, side * (out.z / 2.0 - t / 2.0)), Vector3(out.x, h, t))
		lid.add_box(Vector3(side * (out.x / 2.0 - t / 2.0), y, 0), Vector3(t, h, out.z - 2.0 * t))
	lid.add_collision_exception_with(bx)        # the walls slide past each other; lifting clears them before any sideways move
	lid_on = false
	box.lid_open = true
	_box_shapes(bx, false)
	_unstow_all()
	sounds.play("box_open")
	_changed()
	return lid


## Space saver: the removed cover goes upside down on the desk and the open box sits inside it, so the pair needs one footprint.
## Press again to put the cover back beside the box.
func toggle_nest() -> void:
	if _cat_in_box():
		return
	if box_parked or lid_on or not _objs.has("lid") or not _objs.has("box") or _held != null:
		say("Take the cover off first (and put the box on the desk) to nest it under the box")
		return
	var bx := _objs["box"] as PhysObj
	var lid := _objs["lid"] as PhysObj
	if lid_nested:
		lid_nested = false
		lid.anchored = false
		lid.set_held(true)
		lid.global_transform = Transform3D(Basis(Vector3.UP, bx.global_rotation.y), _clamp_desk(bx.global_position + bx.global_basis.x * (box.lid_size().x + 1.5) + Vector3(0, _lid_mid() + 0.05, 0)))
		lid.add_collision_exception_with(bx)
		lid.set_held(false)
		lid.sleeping = false
		bx.sleeping = false
		say("Cover back on the desk")
		_changed()
		return
	lid_nested = true
	var yaw := bx.global_rotation.y
	lid.set_held(true)
	for other in lid.get_collision_exceptions():
		lid.remove_collision_exception_with(other)
	lid.global_transform = Transform3D(Basis(Vector3.UP, yaw) * Basis(Vector3.RIGHT, PI), Vector3(bx.global_position.x, bx.global_position.y + _lid_mid() + 0.02, bx.global_position.z))
	lid.anchored = true
	lid.freeze = true
	bx.set_held(true)
	bx.global_position += Vector3(0, BoxScene.WALL + 0.15, 0)
	bx.set_held(false)
	bx.sleeping = false
	sounds.play("cardboard")
	say("Cover tucked under the box")
	_changed()


func _clamp_desk(p: Vector3) -> Vector3:
	return Vector3(clampf(p.x, -HALF_X + box.lid_size().x / 2.0, HALF_X - box.lid_size().x / 2.0), p.y, clampf(p.z, -HALF_Z + box.lid_size().z / 2.0, HALF_Z - box.lid_size().z / 2.0))


## The closed box can stand on top of the kit shelves when the desk is needed.
func toggle_park_box() -> void:
	if unwrap != null or _cat_in_box():
		return
	var hub = main.get("hub")
	var cart: Node3D = null
	if hub != null:
		cart = hub.room.placed.get("kit_shelf") as Node3D
	var bx := _objs.get("box") as PhysObj
	if bx == null or _held != null:
		return
	if box_parked:
		box_parked = false
		bx.remove_meta("parked")
		bx.anchored = false
		bx.set_held(true)
		bx.global_transform = Transform3D(Basis(Vector3.UP, 0.0), Vector3(20.0, FLOOR_Y + 0.1, 4.0))
		bx.set_held(false)
		_ghost_through(bx, false)
		say("Box back on the desk")
		_changed()
		return
	if cart == null:
		say("The kit shelves are the box's parking place")
		return
	if not lid_on:
		say("Close the box first: it stands on the cabinet with its cover on")
		return
	var ab: AABB = hub.bounds("kit_shelf")
	var top := Vector3(ab.get_center().x, ab.end.y + 0.05, ab.get_center().z)
	if ab.size.x < box.lid_size().x * 0.8 or ab.size.z < box.lid_size().z * 0.6:
		top.x = ab.get_center().x                   # a small cabinet top: centred, the box may overhang a little
	box_parked = true
	bx.set_meta("parked", true)
	bx.set_held(true)
	_ghost_through(bx, true)
	bx.anchored = true
	bx.global_transform = Transform3D(Basis(Vector3.UP, PI / 2.0), top)
	bx.freeze = true
	say("Box parked on the cabinet")
	_changed()


## The cover released roughly over the box lines up above it and slides straight down over the walls.
func _try_close(lid: PhysObj) -> bool:
	var bx := _objs["box"] as PhysObj
	var flat := Vector2(lid.global_position.x - bx.global_position.x, lid.global_position.z - bx.global_position.z)
	var turn := angle_difference(bx.global_rotation.y, lid.global_rotation.y)
	if flat.length() > 4.0 or absf(sin(turn)) > 0.45:
		return false
	var yaw := 0.0 if absf(turn) < PI / 2.0 else PI
	var blocker := _obstruction()
	if blocker != null:
		sounds.play("thud", -6.0)
		var aside := lid.global_transform
		aside.origin = bx.global_position + bx.global_basis.x * (box.lid_size().x + 1.5) + Vector3(0, _lid_mid() + 0.05, 0)
		lid.set_held(true)
		_ghost_through(lid, true)
		var back := create_tween()
		back.tween_property(lid, "global_transform", aside, 0.4).set_trans(Tween.TRANS_CUBIC)
		back.tween_callback(func():
			_ghost_through(lid, false)
			lid.add_collision_exception_with(bx)
			lid.set_held(false))
		say("The cover will not close - something is sticking out of the box")
		get_tree().create_timer(0.1).timeout.connect(func(): say("The cover will not close - something is sticking out of the box"))
		return true
	lid.kind = "busy"
	bx.kind = "busy"
	lid.set_held(true)
	_ghost_through(lid, true)
	bx.set_held(true)
	var seat := bx.global_transform * Transform3D(Basis(Vector3.UP, yaw), Vector3(0, _lid_mid(), 0))
	var above := seat.translated(Vector3(0, box.box_h + 0.4, 0))
	sounds.play("box_close")
	var tw := create_tween()
	tw.tween_property(lid, "global_transform", above, 0.25).set_trans(Tween.TRANS_CUBIC)
	tw.tween_property(lid, "global_transform", seat, 0.55).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
	tw.tween_callback(func():
		_stow_contents(true)
		box.lid_yaw = yaw
		box._lid.reparent(box, false)
		box._lid.transform = Transform3D(Basis(Vector3.UP, yaw), Vector3.ZERO)
		box._set_clickable(box._lid, true)
		_drop_obj(lid)
		lid_on = true
		box.lid_open = false
		bx.kind = "box"
		_box_shapes(bx, true)
		bx.set_held(false)
		_changed())
	return true


func take_manual() -> PhysObj:
	var o := _make("manual", "manual", 0.8, 0.02, 0.9, "paper")
	o.flat_only = true
	o.global_transform = Transform3D(box._booklet.global_basis.orthonormalized(), box._booklet.global_position)
	box._booklet.reparent(o, true)
	box._set_clickable(box._booklet, false)
	o.add_box(Vector3.ZERO, Vector3(7.4, 0.26, 10.0))
	manual_out = true
	box.booklet_taken = true
	sounds.play("paper")
	_changed()
	return o


# ------------------------------------------------------------------ the open booklet

func _open_book() -> void:
	if booklet != null and booklet.usable():
		_open_booklet()
		return
	if manual.visible or not _objs.has("manual"):
		return
	var o := _objs["manual"] as PhysObj
	var yaw := o.global_rotation.y
	o.global_rotation = Vector3(0, yaw, 0)
	o.global_position.y = maxf(o.global_position.y, FLOOR_Y + 0.2)
	manual.open_book(manual.index, false)
	_book_vp.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	if _spread == null:
		_spread = MeshInstance3D.new()
		var q := PlaneMesh.new()
		q.size = BOOK
		_spread.mesh = q
		var m := StandardMaterial3D.new()
		m.albedo_texture = _book_vp.get_texture()
		m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA_SCISSOR
		m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		_spread.material_override = m
		_spread.rotation.y = PI            # upright for a reader on the near side
		_spread.position.y = 0.16
		o.add_child(_spread)
	_spread.visible = true
	box._booklet.visible = false
	_manual_shape(o, true)


## The step the build is on, for the booklet (-1: every module built). Painting booth: modules stay apart until the paint is done.
func _booklet_step() -> int:
	for i in kit.steps().size():
		if not step_done(i):
			return i
	return -1


var _told_pages := false


func _open_booklet() -> void:
	if booklet.is_open():
		return
	var step := _booklet_step()
	var at := booklet.page_of_step(step)
	if studio != null and studio.stage != "final" and step < 0:
		at = 2                                      # modules are built and wait for paint: the part index, not the final check
	elif _bk_step == step and booklet.page > 1:
		at = booklet.page                           # same step as when it was closed: back to the page being read
	booklet.open_book(at)
	if not _told_pages:
		_told_pages = true
		booklet.say("Drag a page to turn it")
	say("Drag a page, use the arrow keys or the buttons to turn pages. The wheel zooms. Esc or Close puts the booklet down. Click a part ID to find it.")


func _on_booklet_closed() -> void:
	_bk_step = _booklet_step()
	sounds.play("paper")
	_changed()


## A part ID clicked in the booklet: say where that part is right now. Reading never clips, fits or completes anything.
func _locate_part(id: String) -> void:
	var key := ""
	for k in kit.parts:
		if String(def["numbers"].get(k, "")) == id:
			key = k
			break
	if key == "":
		return
	var rn := KitPlan.runner_letter_of(def, key)
	var nice := key.replace("_", " ")
	if bool(kit.cut.get(key, false)):
		booklet.say("%s (%s) is already clipped from runner %s" % [id, nice, rn])
		return
	var bi := KitPlan.bag_of_runner(def, rn)
	var where := "on runner %s" % rn
	if not bag_open(bi):
		where = "on runner %s in %s (still sealed)" % [rn, String(def["bags"][bi]["name"])]
	booklet.say("%s %s: %s" % [id, nice, where])


func _on_book_closed() -> void:
	_book_vp.render_target_update_mode = SubViewport.UPDATE_DISABLED
	if _spread != null:
		_spread.visible = false
	box._booklet.visible = true
	if _objs.has("manual"):
		_manual_shape(_objs["manual"], false)
	_look_back()
	sounds.play("paper")
	_changed()


func _manual_shape(o: PhysObj, open: bool) -> void:
	for c in o.get_children():
		if c is CollisionShape3D:
			c.free()
	o.add_box(Vector3.ZERO, Vector3(BOOK.x, 0.26, BOOK.y) if open else Vector3(7.4, 0.26, 10.0))
	o.sleeping = false


## M / double-click: open it and lean in; again to sit back. The booklet stays where and as you left it.
func read_book() -> void:
	if not manual_out:
		say("Take the booklet out of the box first")
		return
	if booklet != null and booklet.usable():
		if booklet.is_open():
			booklet.close_book()
		else:
			_open_booklet()
			sounds.play("paper")
			_changed()
		return
	if manual.visible and not _view_before.is_empty():
		_look_back()
		return
	_open_book()
	sounds.play("paper")
	var o := _objs["manual"] as PhysObj
	_view_before = [rig.target, rig.distance, rig.yaw, rig.pitch]
	rig.go(o.global_position, 9.0, PI + o.global_rotation.y, 1.54)
	say("Click the page buttons or use the arrow keys. M sits back, X closes the booklet")
	_changed()


func _look_back() -> void:
	if not _view_before.is_empty():
		rig.go(_view_before[0], _view_before[1], _view_before[2], _view_before[3])
		_view_before = []


## A click on the open pages is passed to the booklet's own buttons.
func _click_page(point: Vector3) -> void:
	var l := _spread.global_transform.affine_inverse() * point
	var px := Vector2((l.x / BOOK.x + 0.5) * BOOK_PX.x, (l.z / BOOK.y + 0.5) * BOOK_PX.y)
	var move := InputEventMouseMotion.new()
	move.position = px
	move.global_position = px
	_book_vp.push_input(move, true)
	for down in [true, false]:
		var e := InputEventMouseButton.new()
		e.button_index = MOUSE_BUTTON_LEFT
		e.pressed = down
		e.position = px
		e.global_position = px
		_book_vp.push_input(e, true)
	sounds.play("paper", -10.0, 1.1)
	_changed()


# ------------------------------------------------------------------ organizer tray and mat printing

func _make_tray() -> void:
	var o := _make("tray", "tray", 3.0, 0.02, 0.9, "runner")
	o.flat_only = true
	var shell := StandardMaterial3D.new()
	shell.albedo_color = Color(0.55, 0.66, 0.78, 0.55)
	shell.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	shell.roughness = 0.25
	var base := StandardMaterial3D.new()
	base.albedo_color = Color(0.80, 0.83, 0.86)
	base.roughness = 0.4
	var w := TRAY.x
	var h := TRAY.y
	var d := TRAY.z
	var pieces := [[Vector3(0, 0.12, 0), Vector3(w, 0.24, d), base]]
	for x in [-w / 2.0 + 0.12, -w / 6.0, w / 6.0, w / 2.0 - 0.12]:           # three columns
		pieces.append([Vector3(x, h / 2.0 + 0.1, 0), Vector3(0.24, h, d), shell])
	for z in [-d / 2.0 + 0.12, 0.0, d / 2.0 - 0.12]:                         # two rows
		pieces.append([Vector3(0, h / 2.0 + 0.1, z), Vector3(w, h, 0.24), shell])
	for p in pieces:
		var mi := MeshInstance3D.new()
		var b := BoxMesh.new()
		b.size = p[1]
		mi.mesh = b
		mi.material_override = p[2]
		mi.position = p[0]
		o.add_child(mi)
		o.add_box(p[0], p[1])
	o.global_position = Vector3(TRAY_HOME.x, FLOOR_Y, TRAY_HOME.y)



# ------------------------------------------------------------------ containers (the open box and the tray)

## [half width, half depth, wall top] in the container's own frame.
func _inside_size(c: PhysObj) -> Vector3:
	if c.kind == "tray":
		return Vector3(TRAY.x / 2.0, TRAY.y + 0.1, TRAY.z / 2.0)
	return Vector3(box.box_w / 2.0 - BoxScene.WALL, box.box_h, box.box_d / 2.0 - BoxScene.WALL)


func _containers() -> Array:
	var out: Array = []
	if _objs.has("box") and not lid_on:
		out.append(_objs["box"])
	if _objs.has("tray"):
		out.append(_objs["tray"])
	return out


func _within(c: PhysObj, world: Vector3, margin := 0.0) -> bool:
	var half := _inside_size(c)
	var l := c.global_transform.affine_inverse() * world
	return absf(l.x) < half.x + margin and absf(l.z) < half.z + margin


## The open container this footprint is over, or null.
func _container_under(world: Vector3, ignore: PhysObj) -> PhysObj:
	for c in _containers():
		if c != ignore and _within(c, world):
			return c
	return null


## A ray that landed on a container's floor or inner wall belongs to what is lying in it; its outside belongs to itself.
func _through_container(hit: Dictionary, pos: Vector2) -> Dictionary:
	var c := hit["collider"] as PhysObj
	if c == null or not _containers().has(c):
		return hit
	var inv := c.global_transform.affine_inverse()
	var l := inv * (hit["position"] as Vector3)
	var n := inv.basis * (hit["normal"] as Vector3)
	if absf(n.y) < 0.5 and n.x * l.x + n.z * l.z > 0.0:
		return hit
	var from := rig.camera.project_ray_origin(pos)
	var q := PhysicsRayQueryParameters3D.create(from, from + rig.camera.project_ray_normal(pos) * 500.0)
	q.collision_mask = PhysObj.LAYER_OBJ | BoxScene.LAYER
	q.exclude = [c.get_rid()]
	var next := main.get_world_3d().direct_space_state.intersect_ray(q)
	return next if not next.is_empty() and _within(c, next["position"]) else hit


## Lowest point of an object below its own origin, from its collision shapes.
func _depth_below(o: PhysObj) -> float:
	var low := 0.0
	for c in o.get_children():
		if c is CollisionShape3D and (c as CollisionShape3D).shape != null:
			var b: AABB = (c as CollisionShape3D).global_transform * _shape_bounds((c as CollisionShape3D).shape)
			low = maxf(low, o.global_position.y - b.position.y)
	return low


## Letting go over a container: lie level, and turn a long bag or runner the way it fits.
func _settle_into(o: PhysObj, c: PhysObj) -> void:
	if o.kind != "bag" and o.kind != "runner":
		return
	var all := AABB()
	var first := true
	for n in o.get_children():
		if n is CollisionShape3D:
			var b: AABB = (n as CollisionShape3D).transform * _shape_bounds((n as CollisionShape3D).shape)
			all = b if first else all.merge(b)
			first = false
	var half := _inside_size(c)
	var rel := wrapf(o.global_rotation.y - c.global_rotation.y, -PI, PI)
	var turned := absf(sin(rel)) > 0.707
	var span_x := all.size.z if turned else all.size.x
	var span_z := all.size.x if turned else all.size.z
	if (span_x > half.x * 2.0 - 0.6 or span_z > half.z * 2.0 - 0.6):
		turned = not turned
	var yaw := roundf(rel / PI) * PI if not turned else (PI / 2.0 if rel >= 0.0 else -PI / 2.0)
	o.global_rotation = Vector3(0, c.global_rotation.y + yaw, 0)
	o.axis_lock_angular_x = true
	o.axis_lock_angular_z = true


func take_bag(i: int) -> PhysObj:
	var node := box.bag_node(i)
	var o := _make("bag%d" % i, "bag", 0.5, 0.0, 0.8, "crinkle")
	o.flat_only = true
	o.global_transform = Transform3D(node.global_basis.orthonormalized(), node.global_position)
	node.reparent(o, true)
	box._set_clickable(node, false)
	o.add_box(Vector3(0, BagDrape.FLOOR + box.bag_thickness(i) / 2.0, 0), Vector3(box.bag_width(i), box.bag_thickness(i), box.bag_half(i) * 2.0))
	if box.bag_state[i] == "box":
		box.bag_state[i] = "table"
	box.play_crinkle()
	_changed()
	return o


# ------------------------------------------------------------------ runners

## Moves runner `rn` (frame, tabs and uncut parts) into its own body. Returns the body and the runner's flat-sheet centre.
func _make_runner(rn: String) -> PhysObj:
	var grp := kit.runner_nodes[rn] as Node3D
	var meshes: Array[MeshInstance3D] = []
	_meshes_of(grp, meshes)
	var keys: Array = (kit.runner_parts[rn] as Array).filter(func(k): return not kit.cut[k])
	var bounds := AABB()
	var first := true
	for mi in meshes:
		var b: AABB = mi.global_transform * mi.get_aabb()
		bounds = b if first else bounds.merge(b)
		first = false
	var centre := bounds.get_center()
	var o := _make("r:" + rn, "runner", 1.2, 0.08, 0.7, "runner")
	o.global_transform = Transform3D(Basis.IDENTITY, centre)
	o.set_meta("centre", centre)
	o.set_meta("rn", rn)
	o.set_meta("frame_size", bounds.size)
	o.set_meta("frame_off", bounds.get_center() - centre)
	var holder := Node3D.new()
	holder.name = "Holder"
	o.add_child(holder)
	grp.reparent(holder, true)
	grp.visible = true
	for mi in meshes:
		var size := mi.get_aabb().size
		if maxf(size.x, maxf(size.y, size.z)) > 1.5:
			var xf := o.global_transform.affine_inverse() * mi.global_transform
			o.add_box(xf * mi.get_aabb().get_center(), size, xf.basis.orthonormalized())
	var shapes := {}
	for k in keys:
		var mi := kit.parts[k] as MeshInstance3D
		mi.reparent(holder, false)
		mi.transform = Transform3D(Basis.IDENTITY, -centre) * (kit.tray_xf[k] as Transform3D)
		mi.visible = true
		shapes[k] = o.add_box(mi.transform * mi.get_aabb().get_center(), mi.get_aabb().size, mi.transform.basis)
	o.set_meta("shapes", shapes)
	kit.runner_open[rn] = true
	return o


func _meshes_of(n: Node, out: Array[MeshInstance3D]) -> void:
	for c in n.get_children():
		if c is MeshInstance3D and (c as MeshInstance3D).mesh != null:
			out.append(c)
		_meshes_of(c, out)


func _on_runner_taken(i: int, rn: String) -> void:
	if _objs.has("r:" + rn) or not kit.runner_nodes.has(rn):
		return
	var proxy: Node3D = null
	for j in box._bag_proxies[i].size():
		var p := box.runner_proxy(i, j)
		if String(p.name) == "Runner_" + rn:
			proxy = p
	var o := _make_runner(rn)
	var centre: Vector3 = o.get_meta("centre")
	var from := proxy.global_transform
	var start := Transform3D(from.basis.orthonormalized(), from * centre)
	proxy.visible = false
	o.global_transform = start
	enter_cut(o)
	sounds.play("runner", -6.0, 0.9)
	_changed()


## An empty bag lies flat, so it takes no room back in the box.
func _on_bag_emptied(i: int) -> void:
	var o := _objs.get("bag%d" % i) as PhysObj
	if o != null:
		for ch in o.get_children():
			if ch is CollisionShape3D:
				ch.free()
		o.add_box(Vector3(0, BagDrape.FLOOR + 0.15, 0), Vector3(box.bag_width(i), 0.3, box.bag_half(i) * 2.0))
		o.sleeping = false
		if o != _held:
			# an emptied bag is rubbish: it goes by itself (the player never has to carry it to the bin)
			box.discard(i, true)
			var bag_ref: WeakRef = weakref(o)
			get_tree().create_timer(0.4).timeout.connect(func():
				var bag := bag_ref.get_ref() as PhysObj
				if bag != null and not bag.has_meta("binned"):
					_bin_it(bag)
					_changed())
	_changed()


# ------------------------------------------------------------------ cutting


## Close the jaws on one gate. In cutting mode the nippers stay in your hand; otherwise they reach in and go home.
func _cut(gate: Dictionary) -> void:
	var key: String = gate["part"]
	var rn := kit.runner_of_part(key)
	var rec: Dictionary = (kit._gates[key] as Array)[gate["idx"]]
	var half = rec.get("part")
	if _cutting or rec["cut"] or half == null or not is_instance_valid(half):
		return
	_cutting = true
	var runner := _objs["r:" + rn] as PhysObj
	var live := mode == "cut"
	var nb := _objs["nippers"] as PhysObj
	var home := nb.global_transform
	var tier := Supplies.cutter_tier(main.col)
	var f := _cut_f if live else 0.18                  # the automatic cut from the old paths is a clean one
	var at := _cut_at if live else (half as Node3D).global_position
	var result := GateQuality.classify(f, tier)
	var info := _cut_info(key, rec, f)
	if not live:
		nb.set_held(true)
		_ghost_through(nb, true)
	var tw := create_tween()
	_cut_tw = tw
	tw.tween_property(nb, "global_transform", _jaws_at(half as Node3D, at), 0.08).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	tw.tween_callback(sounds.play.bind("jaw", -8.0))
	tw.tween_property(_nippers, "opening", 0.0, 0.08).set_ease(Tween.EASE_IN)
	tw.tween_callback(func():
		_cut_sound(result)                           # only the snip: the piece is heard when it lands on the mat (_on_landed)
		kit.hover_gate({})
		_gate = {}
		kit.clip_gate(key, gate["idx"])
		_record_cut(key, result, f, info)
		_stream_cut(key, int(gate["idx"]), result, live)
		if runner != _station:
			runner.sleeping = false
		_changed())
	tw.tween_interval(0.05)
	tw.tween_property(_nippers, "opening", 1.0, 0.07)
	if not live:
		tw.tween_property(nb, "global_transform", home, 0.22).set_trans(Tween.TRANS_CUBIC)
		tw.tween_callback(func():
			_ghost_through(nb, false)
			nb.set_held(false))
	tw.tween_callback(func():
		_cutting = false
		if runner == _station and _runner_empty(rn):
			var done := create_tween()
			done.tween_interval(0.6)                 # let the last piece land
			done.tween_callback(func():
				if mode == "cut" and _station == runner:
					leave_mode()
					say("Runner empty - nippers put away. Drag the runner back into the box whenever you like")))


# ------------------------------------------------------------------ precision cutting, nubs and sanding

## The gate's two ends in world space: where it leaves the runner and where it sinks into the part.
func _gate_segment(rec: Dictionary) -> Array:
	var rail = rec.get("rail")
	var half = rec.get("part")
	if rail == null or half == null or not is_instance_valid(rail) or not is_instance_valid(half):
		return []
	var h := half as Node3D
	return [(rail as Node3D).global_position, h.global_position + h.global_basis.y * float(rec.get("pfull", 0.3))]


## What the nub of this cut will look like, in the part's local coordinates (taken before the gate's own mesh goes away).
func _cut_info(key: String, rec: Dictionary, f: float) -> Dictionary:
	var seg := _gate_segment(rec)
	var mi := kit.parts[key] as MeshInstance3D
	if seg.is_empty() or mi == null:
		return {}
	var sc := maxf(mi.global_basis.get_scale().x, 0.0001)
	var a_loc: Vector3 = (mi.global_basis.inverse() * ((seg[1] as Vector3) - (seg[0] as Vector3))).normalized()
	a_loc = -a_loc                                       # pointing from the part towards the runner
	var tip: Vector3 = mi.to_local(seg[1]) + a_loc * 0.07
	var stub := ((seg[1] as Vector3) - (seg[0] as Vector3)).length() * f / sc
	return {"p": tip, "a": a_loc, "stub": stub}


func _record_cut(key: String, result: String, f: float, info: Dictionary) -> void:
	if info.is_empty() or not kit.parts.has(key):
		return
	var recs: Array = quality.get(key, [])
	recs.append(GateQuality.make_record(result, f, info["p"], info["a"], info["stub"], RunnerBuilder.R_GATE_TIP))
	quality[key] = recs
	_refresh_quality(key)
	if result == "rough" and not _told_trim:
		_told_trim = true
		say("A nub is left on that piece. Hold it and press V to trim, F to sand: it will not hurt the rating once cleaned")
	elif result == "close" or result == "damage":
		say("Too close: that left a mark on the part")


func _refresh_quality(key: String) -> void:
	if kit.parts.has(key) and quality.has(key):
		GateQuality.refresh(kit.parts[key] as MeshInstance3D, quality[key], _nub_mat(key))


func _nub_mat(key: String) -> Material:
	var m := kit._plastic_override(key)
	if m != null:
		return m
	return RunnerBuilder.plastic_material(kit.runner_color.get(kit.runner_of_part(key), Color(0.7, 0.72, 0.75)), 0.025)


## One sound per cut, by result: a crisp high snap (perfect), the normal snip, a heavier crack (rough), a dull crunch (damage).
func _cut_sound(result: String) -> void:
	var key := "snip"
	match result:
		"perfect": sounds.play(key, -3.0, randf_range(1.15, 1.3))
		"good": sounds.play(key, -3.0)
		"rough": sounds.play(key, -2.0, 0.78)
		"close": sounds.play(key, -3.5, 0.85)
		_: sounds.play(key, -4.0, 0.62)
	if result == "perfect" and _marker != null:
		_marker_mat.albedo_color = Color(0.25, 1.0, 0.45, 1.0)
		_marker.visible = true
		create_tween().tween_property(_marker_mat, "albedo_color:a", 0.0, 0.4)


## The contact point of the blades on the gate under the cursor, coloured by the aiming help.
func _update_marker(best: Dictionary) -> void:
	if _marker == null:
		_marker = MeshInstance3D.new()
		var sp := SphereMesh.new()
		sp.radius = 0.1
		sp.height = 0.2
		sp.radial_segments = 10
		sp.rings = 5
		_marker.mesh = sp
		_marker_mat = StandardMaterial3D.new()
		_marker_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		_marker_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		_marker_mat.no_depth_test = true
		_marker_mat.render_priority = 5
		_marker.material_override = _marker_mat
		_marker.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		main.add_child(_marker)
		_marker.visible = false
	if best.is_empty() or _cutting:
		if best.is_empty():
			_marker.visible = false
		return
	_marker.visible = true
	_marker.global_position = best["at"]
	_marker_mat.albedo_color = GateQuality.hint_color(1.0 - float(best["u"]), Supplies.cutter_tier(main.col))


## The piece the player is working on for trimming and sanding: what is held, or the piece being inspected.
func _quality_target() -> PhysObj:
	var o: PhysObj = _held
	if o == null and (mode == "inspect" or mode == "pair") and focus_build != null:
		o = focus_build.active()
	if o == null:
		o = _selected
	return o if o != null and is_instance_valid(o) and o.kind == "part" and o.has_meta("members") else null


func _members_with_nub(o: PhysObj, min_n: int) -> Array:
	var out := []
	for k in (o.get_meta("members") as Dictionary):
		for i in (quality.get(k, []) as Array).size():
			if int(quality[k][i]["n"]) >= min_n:
				out.append([k, i])
	return out


## Key V: trim a big nub down with the nippers (the second stage of cutting far from the part).
func trim_nub() -> void:
	var o := _quality_target()
	if o == null:
		say("Hold a cut-off piece first (or inspect it with I), then press V to trim its nub")
		return
	var hit := _members_with_nub(o, 2)
	if hit.is_empty():
		say("Nothing to trim on this piece")
		return
	quality[hit[0][0]][hit[0][1]]["n"] = 1
	sounds.play("snip", -4.0, 0.9)
	_quality_changed(hit[0][0])
	say("Trimmed. Rub it with F held, or tap F, to sand what is left")


## Records of a piece that still need cleaning: [[key, index], ...]
func cleanup_list(o: PhysObj) -> Array:
	var out := []
	if o == null or not o.has_meta("members"):
		return out
	for k in (o.get_meta("members") as Dictionary):
		for i in (quality.get(k, []) as Array).size():
			if GateQuality.needs_cleanup(quality[k][i]):
				out.append([k, i])
	return out


func owns_sander() -> bool:
	return main != null and main.col != null and Supplies.sander(main.col) != ""


## Owners of a sanding tool must clean an imperfect piece before it goes into an assembly; everyone else may build with it
## (the defects then count against the craftsmanship rating). True when the pair is refused.
func sand_block(a: PhysObj, b: PhysObj) -> bool:
	if not owns_sander():
		return false
	for o in [a, b]:
		var todo := cleanup_list(o)
		if not todo.is_empty():
			say("This piece needs cleanup before it can be assembled: hold F and rub the marked spot (%d left)" % todo.size())
			sounds.play("thud", -10.0, 1.3)
			return true
	return false


## One sanding stroke on record [key, index]. Nubs shrink a step per stroke, close cuts and damage get smoothed in two strokes
## (the missing plastic stays missing). Strokes on a clean surface can leave a dull patch in Standard/Precision.
func sand_stroke(at: Array = []) -> void:
	var o := _quality_target()
	if o == null:
		say("Hold a cut-off piece first (or inspect it with I), then hold F and rub the spot")
		return
	if not owns_sander():
		say("You need a sanding tool for that (HobbySupply): files or sheets")
		return
	var todo := cleanup_list(o)
	sounds.play("sand", -9.0, randf_range(0.95, 1.1))
	if not todo.is_empty():
		var pick: Array = at
		if pick.is_empty():
			pick = _nearest_todo(o, get_viewport().get_mouse_position(), 130.0)
		if pick.is_empty():
			say("Move the mouse onto a cyan dot (a spot that needs sanding), then press F")
			return
		var k: String = pick[0]
		var r: Dictionary = quality[k][pick[1]]
		_sand_dust(k, r)
		if int(r.get("n", 0)) > 0:
			r["n"] = int(r["n"]) - 1
		else:
			r["s"] = int(r.get("s", 0)) + 1
		_quality_changed(k)
		_stream_fix(k, int(pick[1]))
		if cleanup_list(o).is_empty():
			_piece_cleaned()
			say("Clean. Ready for assembly")
		else:
			say("Sanding...")
		return
	var over := int(o.get_meta("over", 0)) + 1
	o.set_meta("over", over)
	if over < 3 or GateQuality.assist() == "Relaxed":
		say("Already smooth")
		return
	for k in (o.get_meta("members") as Dictionary):
		for r in (quality.get(k, []) as Array):
			if int(r.get("b", 0)) < 2:
				r["b"] = int(r.get("b", 0)) + 1
				o.set_meta("over", 0)
				_quality_changed(k)
				say("Over-sanded: that left a dull patch")
				return


## A sheet of sandpaper is used up per piece cleaned; files last.
func _piece_cleaned() -> void:
	if main.col.tools.has("file_set"):
		return
	main.col.supplies["sanding_sticks"] = maxi(Supplies.count(main.col, "sanding_sticks") - 1, 0)
	main.col.save()


var _dust_mat: StandardMaterial3D


## A few specks of plastic dust where the nub is (shared material, freed when done).
func _sand_dust(key: String, r: Dictionary) -> void:
	var mi := kit.parts.get(key) as MeshInstance3D
	if mi == null:
		return
	var pa: Array = r["p"]
	var at := mi.global_transform * Vector3(pa[0], pa[1], pa[2])
	if _dust_mat == null:
		_dust_mat = StandardMaterial3D.new()
		_dust_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		_dust_mat.albedo_color = Color(0.92, 0.92, 0.9, 0.8)
		_dust_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		_dust_mat.billboard_mode = BaseMaterial3D.BILLBOARD_ENABLED
	var p := CPUParticles3D.new()
	var q := QuadMesh.new()
	q.size = Vector2(0.05, 0.05)
	q.material = _dust_mat
	p.mesh = q
	p.amount = 10
	p.lifetime = 0.5
	p.one_shot = true
	p.explosiveness = 0.9
	p.direction = Vector3.UP
	p.spread = 70.0
	p.initial_velocity_min = 0.3
	p.initial_velocity_max = 0.9
	p.gravity = Vector3(0, -1.5, 0)
	p.emitting = true
	main.add_child(p)
	p.global_position = at
	get_tree().create_timer(0.9).timeout.connect(p.queue_free)


var _rub_px := 0.0
var _sand_mark: MeshInstance3D


## A cyan dot on the spot F would sand (nearest the cursor), only while that piece has spots left and a sander is owned.
func _update_sand_mark() -> void:
	var at := []
	var o := _quality_target() if mode != "cut" and owns_sander() else null
	if o != null:
		at = _nearest_todo(o, get_viewport().get_mouse_position(), 130.0)
	if at.is_empty():
		if _sand_mark != null:
			_sand_mark.visible = false
		return
	if _sand_mark == null:
		_sand_mark = MeshInstance3D.new()
		var sp := SphereMesh.new()
		sp.radius = 0.09
		sp.height = 0.18
		_sand_mark.mesh = sp
		var m := StandardMaterial3D.new()
		m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		m.albedo_color = Color(0.2, 0.9, 1.0, 0.65)
		m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		m.no_depth_test = true
		m.render_priority = 5
		_sand_mark.material_override = m
		_sand_mark.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		main.add_child(_sand_mark)
	var mi := kit.parts.get(at[0]) as MeshInstance3D
	var pa: Array = quality[at[0]][at[1]]["p"]
	_sand_mark.global_position = mi.global_transform * Vector3(pa[0], pa[1], pa[2])
	_sand_mark.visible = true


## The marked spot of piece `o` nearest to the mouse on screen ([key, index]); empty when none is within `max_d` pixels.
func _nearest_todo(o: PhysObj, mouse: Vector2, max_d: float) -> Array:
	var cam := rig.camera
	var best := []
	var best_d := max_d
	for it in cleanup_list(o):
		var mi := kit.parts.get(it[0]) as MeshInstance3D
		if mi == null:
			continue
		var pa: Array = quality[it[0]][it[1]]["p"]
		var wp: Vector3 = mi.global_transform * Vector3(pa[0], pa[1], pa[2])
		if cam.is_position_behind(wp):
			continue
		var d := cam.unproject_position(wp).distance_to(mouse)
		if d < best_d:
			best_d = d
			best = it
	return best


## Hold F and rub the mouse over the spot: every 90 px of travel near the nub is one stroke. Returns true when consumed.
func _sanding_input(event: InputEvent) -> bool:
	if event is InputEventKey and event.pressed and not event.echo:
		if event.keycode == KEY_V:
			trim_nub()
			return true
		if event.keycode == KEY_F and _quality_target() != null and mode != "cut":
			sand_stroke()
			return true
	elif event is InputEventMouseMotion and Input.is_key_pressed(KEY_F) and mode != "cut":
		var o := _quality_target()
		if o == null or not owns_sander():
			return false
		var best := _nearest_todo(o, event.position, 90.0)
		if best.is_empty():
			return false
		_rub_px += (event as InputEventMouseMotion).relative.length()
		if _rub_px >= 90.0:
			_rub_px = 0.0
			sand_stroke(best)
		return true
	return false


func _quality_changed(key: String) -> void:
	_refresh_quality(key)
	sync_quality()
	_changed()


func quality_summary() -> Dictionary:
	return GateQuality.summary(quality)


## The build's rating follows the model into MyCollection, the cabinet and Modelgram; it is recalculated on every change.
func sync_quality() -> void:
	if main == null or main.col == null or def.is_empty():
		return
	var m: Dictionary = main.col.model(String(main.col.builds.get(def["id"], "")))
	if m.is_empty():
		return
	if kit.paint_pending() and (done or _all_joined()):
		return                                  # a kit to be painted gets its rating only once it is painted
	var s := quality_summary()
	m["q"] = {"score": s["score"], "rating": s["rating"]}
	main.col.save()


func _runner_empty(rn: String) -> bool:
	return not (kit.runner_parts[rn] as Array).any(func(k): return not kit.cut[k])


## Where the nippers sit to take this gate: reaching down from the near side, jaws straddling the stalk.
func _jaws_at(half: Node3D, at_override := Vector3.INF) -> Transform3D:
	var at := half.global_position if at_override == Vector3.INF else at_override
	var axis := half.global_basis.y.normalized()
	var z := Vector3(0, -0.75, 0.65)
	z = z - axis * z.dot(axis)
	z = z.normalized() if z.length() > 0.2 else Vector3.DOWN
	var x := axis.cross(z).normalized()
	# The flat sole faces the part and the bevel faces the waste. Seat the stalk
	# 3 mm back from the point, on the edge, at the original selected cut position.
	var want := Basis(-x, -z.cross(x), z)
	var contact := TIP - Vector3.BACK * (3.0 / 36.6) * _nippers.scale.z
	return Transform3D(want, at - want * contact)


# ------------------------------------------------------------------ cutting mode

func _bounds_of(o: PhysObj) -> AABB:
	var all := AABB()
	var first := true
	for c in o.get_children():
		if c is CollisionShape3D and (c as CollisionShape3D).shape != null:
			var b: AABB = (c as CollisionShape3D).transform * _shape_bounds((c as CollisionShape3D).shape)
			all = b if first else all.merge(b)
			first = false
	return all


func enter_cut(runner: PhysObj) -> void:
	if runner == null or runner.has_meta("binned") or (runner.has_meta("stowed") and not (runner.has_meta("stored") and runner.visible)) or (mode == "cut" and _station == runner):
		return
	if _runner_empty(runner.get_meta("rn")):
		return
	leave_mode(false)
	_forget_stored(runner)
	mode = "cut"
	_station = runner
	_view_before = []
	runner.set_held(true)
	_ghost_through(runner, true)            # it travels through the box wall rather than dragging the box along
	var size := _bounds_of(runner).size
	var turn := size.z > size.x
	var at := _free_spot(Vector2(size.z, size.x) if turn else Vector2(size.x, size.z))
	at.y = maxf(CUT_H, size.y * 0.5 + 1.3)          # tall parts still hang clear of the mat
	var goal := Transform3D(Basis(Vector3.UP, PI / 2.0 if turn else 0.0), at)
	var tw := create_tween()
	tw.tween_property(runner, "global_transform", goal, 0.45).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	tw.tween_callback(func():
		if _station == runner:
			runner.collision_layer = PhysObj.LAYER_OBJ)
	var wide := maxf(size.x, size.z)
	var deep := minf(size.x, size.z)
	rig.go(at, clampf(maxf(deep / 1.2, wide / 2.2) + 2.0, 8.0, 22.0), PI, 1.52)
	var nb := _objs["nippers"] as PhysObj
	if _nip_tw != null and _nip_tw.is_running():
		_nip_tw.kill()
	else:
		_nip_home = nb.global_transform
	nb.set_held(true)
	_ghost_through(nb, true)
	_nippers.scale = Vector3.ONE * 1.4
	say("Cutting: bring the jaws to a gate (it lights up) and click. Esc to leave")


## The middle of the mat (its real rectangle), or the nearest free place around it that no loose piece is under.
func _free_spot(footprint: Vector2) -> Vector3:
	var mid := MAT.get_center()
	var loose := _clusters().filter(func(o): return not o.has_meta("stowed") and o.global_position.y < 4.0)
	for ring in 5:
		for k in (1 if ring == 0 else 8 * ring):
			var a := TAU * k / maxf(1.0, 8.0 * ring)
			var p := mid + Vector2(cos(a), sin(a)) * (ring * (footprint.length() * 0.45 + 3.0))
			p.x = clampf(p.x, MAT.position.x + footprint.x * 0.5, MAT.end.x - footprint.x * 0.5)
			p.y = clampf(p.y, MAT.position.y + footprint.y * 0.5, MAT.end.y - footprint.y * 0.5)
			var free := true
			for o in loose:
				var d: Vector3 = o.global_position - Vector3(p.x, 0, p.y)
				if absf(d.x) < footprint.x * 0.5 + 1.5 and absf(d.z) < footprint.y * 0.5 + 1.5:
					free = false
					break
			if free:
				return Vector3(p.x, 0.0, p.y)
	return Vector3(mid.x, 0.0, mid.y)


## The nippers follow the mouse and settle on the nearest gate.
func _follow_nippers(dt: float) -> void:
	if not _view_before.is_empty() or _cutting or _held != null:
		return
	var mouse := get_viewport().get_mouse_position()
	var best := {}
	var best_d := 55.0
	var rn: String = _station.get_meta("rn")
	for key in kit.runner_parts[rn]:
		if kit.cut[key]:
			continue
		var recs: Array = kit._gates.get(key, [])
		for gi in recs.size():
			var half = recs[gi].get("part")
			if recs[gi]["cut"] or half == null or not is_instance_valid(half):
				continue
			var seg := _gate_segment(recs[gi])
			if seg.is_empty():
				continue
			# the blades slide along the gate with the mouse: project the cursor on the gate's own two end points (screen space),
			# so this works for any runner rotation, camera angle and kit scale
			var a2 := rig.camera.unproject_position(seg[0])
			var b2 := rig.camera.unproject_position(seg[1])
			var ab := b2 - a2
			var u := 0.5 if ab.length_squared() < 4.0 else clampf((mouse - a2).dot(ab) / ab.length_squared(), 0.0, 1.0)
			var d := mouse.distance_to(a2.lerp(b2, u))
			if not _gate.is_empty() and _gate["part"] == key and _gate["idx"] == gi:
				d -= 14.0                       # stay on the current one unless another is clearly nearer
			if d < best_d:
				best_d = d
				best = {"part": key, "idx": gi, "node": half, "u": u, "at": (seg[0] as Vector3).lerp(seg[1], u)}
	_gate = best
	if not best.is_empty():
		_cut_f = 1.0 - float(best["u"])
		_cut_at = best["at"]
	_update_marker(best)
	kit.hover_gate({} if best.is_empty() else {"part": best["part"], "idx": best["idx"]})
	var goal: Transform3D
	if best.is_empty():
		var z := Vector3(0, -0.6, 0.8).normalized()
		var x := Vector3.UP.cross(z).normalized()
		var want := Basis(x, z.cross(x), z).rotated(z, 0.7)
		goal = Transform3D(want, _on_plane(mouse, _station.global_position.y + 0.8) - want * TIP)
	else:
		goal = _jaws_at(best["node"], best["at"])
	var nb := _objs["nippers"] as PhysObj
	nb.global_transform = nb.global_transform.interpolate_with(goal, 1.0 - exp(-18.0 * dt))


# ------------------------------------------------------------------ assembly mode

func enter_build(o: PhysObj) -> void:
	if o == null or o.kind != "part" or o.has_meta("stowed") or (mode == "build" and _base == o):
		return
	leave_mode(false)
	mode = "build"
	_base = o
	_view_before = []
	o.set_held(true)
	_ghost_through(o, true)
	var at := BUILD_AT
	at.y = maxf(BUILD_AT.y, _bounds_of(o).size.y * 0.5 + 1.2)
	var tw := create_tween()
	tw.tween_property(o, "global_transform", Transform3D(Basis.IDENTITY, at), 0.45).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	tw.tween_callback(func():
		if _base == o:
			o.collision_layer = PhysObj.LAYER_OBJ)
	var size := _bounds_of(o).size
	rig.go(at, clampf(maxf(size.x, maxf(size.y, size.z)) * 2.2 + 4.0, 6.5, 24.0), PI + 0.55, 0.62)
	say("Building: drag a fitting piece to the glowing socket and let go. Right-drag orbits, Esc to leave")


## Back to the overview. Whatever was held still is set down where it can rest.
func leave_mode(go_home := true) -> void:
	var was := mode
	if focus_build != null:
		focus_build.clear_selection()
		if was == "pair" or was == "inspect":
			focus_build.leave(go_home)
			return
	mode = "bench"
	if _marker != null:
		_marker.visible = false
	if was == "cut" and is_instance_valid(_station):
		var runner := _station
		_station = null
		_gate = {}
		kit.hover_gate({})
		if _cut_tw != null:
			_cut_tw.kill()
		_cutting = false
		_press = {}
		_turning = false
		var tw := create_tween()
		tw.tween_property(runner, "global_transform", _parked(runner), 0.4).set_trans(Tween.TRANS_CUBIC)
		tw.tween_callback(func():
			_ghost_through(runner, false)
			runner.set_held(false))
		var nb := _objs["nippers"] as PhysObj
		_nippers.scale = Vector3.ONE * 2.0 * NIPPER_SIZE
		_nippers.opening = 1.0
		_nip_tw = create_tween()
		_nip_tw.tween_property(nb, "global_transform", _nip_home, 0.35).set_trans(Tween.TRANS_CUBIC)
		_nip_tw.tween_callback(func():
			_ghost_through(nb, false)
			nb.set_held(false)
			_changed())
	elif was == "build" and is_instance_valid(_base):
		var o := _base
		_base = null
		var down := o.global_transform
		down.origin.y = FLOOR_Y + _depth_below(o) + 0.1
		var tw := create_tween()
		tw.tween_property(o, "global_transform", down, 0.3).set_trans(Tween.TRANS_CUBIC)
		tw.tween_callback(func():
			_ghost_through(o, false)
			o.set_held(false))
	_station = null
	_base = null
	_hide_preview()
	if go_home and was != "bench":
		rig.go(home_view()[0], home_view()[1], HOME[1], HOME[2])
		refresh_coach()
		_changed()


## Where a runner waits after cutting: the first free place on the desk, front strip first, clear of everything lying
## there and never over the desk edge. If the desk is full it is dropped from above the pile and lands on top of it.
func _parked(runner: PhysObj) -> Transform3D:
	var basis := runner.global_basis
	var lb := Transform3D(basis, Vector3.ZERO) * _bounds_of(runner)
	var half := Vector2(lb.size.x, lb.size.z) * 0.5 + Vector2(0.7, 0.7)
	var low := FLOOR_Y + _depth_below(runner) + 0.15
	var taken: Array[Rect2] = []
	var top := 0.0
	for o in _objs.values():
		var p := o as PhysObj
		if p == runner or p.has_meta("stowed") or p.has_meta("binned") or not p.visible or p.global_position.y > 6.0:
			continue
		var wb := (p.global_transform * _bounds_of(p))
		if wb.size == Vector3.ZERO:
			continue
		taken.append(Rect2(Vector2(wb.position.x, wb.position.z), Vector2(wb.size.x, wb.size.z)).grow(0.3))
		top = maxf(top, wb.end.y)
	var keep_out := BIN_R + 2.0                      # the waste bin is not a parking place: anything left there is thrown away
	taken.append(Rect2(Vector2(BIN_AT.x, BIN_AT.z) - Vector2.ONE * keep_out, Vector2.ONE * 2.0 * keep_out))
	var z := -HALF_Z + half.y + 0.8
	while z < HALF_Z - half.y - 0.8:
		var x := -HALF_X + half.x + 1.0
		while x < HALF_X - half.x - 1.0:
			var r := Rect2(Vector2(x, z) - half, half * 2.0)
			if not taken.any(func(t: Rect2): return t.intersects(r)):
				return Transform3D(basis, Vector3(x, low, z))
			x += 2.5
		z += 2.5
	return Transform3D(basis, Vector3(0.0, top + (low - FLOOR_Y) + 3.0, -HALF_Z * 0.5))


# ------------------------------------------------------------------ deliberate transfers

## Optional tidy-up: slide loose pieces into a row on the mat (in assembly mode: only those that fit, next to the work).
func move_pieces() -> void:
	var list: Array = _clusters().filter(func(o): return o != _base and not o.has_meta("stowed") and _container_under(o.global_position, null) == null)
	if (mode == "build" or mode == "pair") and is_instance_valid(_base):
		var mine: Dictionary = _base.get_meta("members")
		list = list.filter(func(o): return not asm.between(mine, o.get_meta("members")).is_empty())
	else:
		list = list.filter(func(o): return (o.get_meta("members") as Dictionary).size() == 1)
		var near := list.filter(func(o): return absf(o.global_position.x) < 11.0 and o.global_position.z < -2.0)
		if not near.is_empty():
			list = near
	var i := 0
	for o in list:
		var p := o as PhysObj
		var goal := p.global_transform
		if (mode == "build" or mode == "pair"):
			var at := _base.global_position
			goal.origin = Vector3(clampf(at.x + 7.0 - (i % 6) * 2.8, MAT.position.x + 1.5, MAT.end.x - 1.5), 1.2, clampf(at.z - 5.0 - (i / 6) * 2.6, MAT.position.y + 1.5, MAT.end.y - 1.5))
		else:
			goal.origin = Vector3(17.0 - (i % 8) * 2.8, 1.2, 10.0 - (i / 8) * 2.8)
		p.set_held(true)
		_ghost_through(p, true)
		var tw := create_tween()
		tw.tween_property(p, "global_position", goal.origin + Vector3(0, 2.0, 0), 0.3).set_trans(Tween.TRANS_CUBIC)
		tw.tween_property(p, "global_position", goal.origin, 0.2)
		tw.tween_callback(func():
			_ghost_through(p, false)
			p.set_held(false))
		i += 1
	say("Moved %d pieces" % i if i > 0 else "No loose pieces to move")
	_changed()


## The last gate is cut: the part leaves the runner exactly where it is, as a loose object.
func _on_part_cut(key: String) -> void:
	var mi := kit.parts[key] as MeshInstance3D
	var rn := kit.runner_of_part(key)
	var runner := _objs.get("r:" + rn) as PhysObj
	if runner:
		var shapes: Dictionary = runner.get_meta("shapes")
		if shapes.has(key):
			(shapes[key] as Node).free()
			shapes.erase(key)
	var t := kit.targets[key] as Transform3D
	var c := (t * mi.get_aabb()).get_center()
	var now := mi.global_transform
	var o := _make_cluster("p:" + key, c, now * (Transform3D(Basis.IDENTITY, -c) * t).affine_inverse())
	_add_member(o, key)
	_keep_part_on_mat(o)
	if runner:
		o.add_collision_exception_with(runner)
	o.linear_velocity = Vector3.ZERO      # no automatic motion after a cut; gravity does the rest
	o.angular_velocity = Vector3(randf_range(-0.5, 0.5), randf_range(-0.3, 0.3), randf_range(-0.5, 0.5))
	o.physics_material_override.bounce = 0.04
	o.falling = true                      # heard when it touches the mat, not at the cut
	o.free_at = Time.get_ticks_msec() / 1000.0


# ------------------------------------------------------------------ loose parts and sub-assemblies

func _make_cluster(uid: String, c: Vector3, xf: Transform3D) -> PhysObj:
	var o := _make(uid, "part", 0.1, 0.18, 0.8, "tick")
	o.mass = 0.001 + 0.05
	o.set_meta("members", {})
	o.set_meta("c", c)
	o.global_transform = xf
	return o


func _add_member(o: PhysObj, key: String) -> void:
	var mi := kit.parts[key] as MeshInstance3D
	var c: Vector3 = o.get_meta("c")
	mi.reparent(o, false)
	mi.transform = Transform3D(Basis.IDENTITY, -c) * (kit.targets[key] as Transform3D)
	mi.visible = true
	mi.material_overlay = null
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
	o.add_hull(mi.mesh, mi.transform)
	var s := mi.get_aabb().size
	var members: Dictionary = o.get_meta("members")
	var w := clampf(s.x * s.y * s.z * 0.25, 0.06, 3.0)
	o.mass = clampf(w if members.is_empty() else o.mass + w, 0.06, 8.0)
	members[key] = true
	var heavy := o.mass > 0.7
	o.sound = "set_down"
	o.physics_material_override.bounce = 0.04 if heavy else 0.18


## Assembly frame of a cluster: every member sits at frame * targets[member].
func _frame(o: PhysObj) -> Transform3D:
	return o.global_transform * Transform3D(Basis.IDENTITY, -(o.get_meta("c") as Vector3))


func _body_from_frame(o: PhysObj, f: Transform3D) -> Transform3D:
	return f * Transform3D(Basis.IDENTITY, o.get_meta("c"))


func _clusters() -> Array:
	return _objs.values().filter(func(o): return (o as PhysObj).kind == "part")


## Which joint is the player going for? Acquisition reads screen intent (depth and angle are solved for them);
## Expert keeps the strict test. `free` is where the held piece would be without any assistance.
func _find_candidate(held: PhysObj, free: Vector3) -> Dictionary:
	if not FREE_ASSEMBLY:
		return {}              # joining happens only in focused two-part assembly
	var strict := kit.preset == "expert"
	var cam := rig.camera
	var mouse := get_viewport().get_mouse_position()
	if not strict and mouse.distance_to(_held_from) < 30.0 and _cand.is_empty():
		return {}
	var mine: Dictionary = held.get_meta("members")
	var free_frame := Transform3D(held.global_basis, free) * Transform3D(Basis.IDENTITY, -(held.get_meta("c") as Vector3))
	var reach := 150.0 if mode == "build" else 90.0
	var targets: Array = [_base] if mode == "build" and is_instance_valid(_base) else _clusters()
	var best := {}
	var kept := {}
	for o in targets:
		if o == held or o.kind != "part" or o.has_meta("stowed"):
			continue
		var fo := _frame(o)
		var ang := rad_to_deg((free_frame.basis.orthonormalized() * fo.basis.orthonormalized().inverse()).get_rotation_quaternion().get_angle())
		for j in asm.between(mine, o.get_meta("members")):
			var b: Vector3 = fo * (j["point"] as Vector3)
			if cam.is_position_behind(b):
				continue
			var a: Vector3 = free_frame * (j["point"] as Vector3)
			var score := 0.0
			if strict:
				if ang > 30.0 or a.distance_to(b) > 1.5:
					continue
				score = a.distance_to(b)
			else:
				var sb := cam.unproject_position(b)
				score = minf(mouse.distance_to(sb), cam.unproject_position(a).distance_to(sb))
				var same: bool = not _cand.is_empty() and _cand["other"] == o and _cand["joint"] == j
				if score > (reach * 1.5 if same else reach):
					continue
				if same:
					kept = {"other": o, "joint": j, "score": score}
			if best.is_empty() or score < best["score"]:
				best = {"other": o, "joint": j, "score": score}
	if not kept.is_empty() and best["score"] > kept["score"] - 35.0:
		return kept                             # no flicker between neighbouring sockets
	return best


## Where the held piece will end up, and (while building) every socket that would take it.
func _show_preview() -> void:
	var assist := kit.preset != "expert"
	var used := 0
	if assist and _held != null and not _cand.is_empty():
		var f := _frame(_cand["other"])
		for key in (_held.get_meta("members") as Dictionary):
			if used >= _preview.size():
				_preview.append(_overlay_node(Color(0.45, 0.85, 1.0, 0.28), false))
			var g := _preview[used]
			g.mesh = (kit.parts[key] as MeshInstance3D).mesh
			g.global_transform = f * (kit.targets[key] as Transform3D)
			g.visible = true
			used += 1
	for i in range(used, _preview.size()):
		_preview[i].visible = false
	var rings := 0
	if assist and _held != null and _held.kind == "part":
		var spots: Array = []
		if mode == "build" and is_instance_valid(_base):
			for j in asm.between(_held.get_meta("members"), _base.get_meta("members")):
				spots.append(_frame(_base) * (j["point"] as Vector3))
		elif not _cand.is_empty():
			spots.append(_frame(_cand["other"]) * (_cand["joint"]["point"] as Vector3))
		for p in spots:
			if rings >= _rings.size():
				var ring := _overlay_node(Color(1.0, 0.75, 0.25, 0.85), true)
				var t := TorusMesh.new()
				t.inner_radius = 0.2
				t.outer_radius = 0.27
				ring.mesh = t
				_rings.append(ring)
			var r := _rings[rings]
			r.visible = true
			var toward := (rig.camera.global_position - (p as Vector3)).normalized()
			var side := toward.cross(Vector3.UP).normalized()
			r.global_transform = Transform3D(Basis(side, toward, side.cross(toward)), p)      # ring faces the camera
			rings += 1
	for i in range(rings, _rings.size()):
		_rings[i].visible = false


func _overlay_node(c: Color, on_top: bool) -> MeshInstance3D:
	var g := MeshInstance3D.new()
	var m := StandardMaterial3D.new()
	m.albedo_color = c
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.no_depth_test = on_top
	g.material_override = m
	g.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	main.add_child(g)
	return g


func _hide_preview() -> void:
	for g in _preview + _rings:
		g.visible = false


## Outward insertion direction (assembly space) for the piece `mover` joining `base`.
func _out_dir(mover: PhysObj, base: PhysObj, joint: Dictionary) -> Vector3:
	var dir: Vector3 = joint["dir"]
	return dir if ((mover.get_meta("c") as Vector3) - (base.get_meta("c") as Vector3)).dot(dir) >= 0.0 else -dir




## Plug `a` (the piece in your hand) into `b`: it travels along the insertion direction; `b` stays put.
func merge(a: PhysObj, b: PhysObj, joint: Dictionary) -> void:
	var mover := a
	var base := b
	if mover == _base:
		_base = base
		base.collision_mask = 0
	mover.set_held(true)
	_ghost_through(mover, true)
	base.set_held(true)
	base.kind = "busy"
	mover.kind = "busy"
	var f := _frame(base)
	var pre := f
	pre.origin += f.basis * _out_dir(mover, base, joint) * 1.1
	var tw := create_tween()
	tw.tween_property(mover, "global_transform", _body_from_frame(mover, pre), 0.18).set_trans(Tween.TRANS_QUAD)
	tw.tween_property(mover, "global_transform", _body_from_frame(mover, f), 0.2).set_ease(Tween.EASE_IN)
	tw.tween_callback(func():
		sounds.play("connect", -2.0)          # the owner's recorded snap, once, when the piece is seated
		for key in (mover.get_meta("members") as Dictionary).keys():
			_add_member(base, key)
		_drop_obj(mover)
		base.kind = "part"
		base.hush()
		if base != _base:
			_lift_clear(base)
			base.set_held(false)
		_progress()
		_stream_join(joint)
		_changed())


## Held piece swings to match the nearest thing it can plug into (R).
func _align_held() -> void:
	if _held == null or _held.kind != "part":
		return
	var best: PhysObj = null
	for o in _clusters():
		if o != _held and not asm.between(_held.get_meta("members"), o.get_meta("members")).is_empty():
			if best == null or o.global_position.distance_to(_held.global_position) < best.global_position.distance_to(_held.global_position):
				best = o
	if best == null:
		say("Nothing loose fits this piece yet")
		return
	var xf := _held.global_transform
	xf.basis = best.global_basis.orthonormalized()
	create_tween().tween_property(_held, "global_transform", xf, 0.2)


func _progress() -> void:
	for o in _clusters():
		var members: Dictionary = o.get_meta("members")
		for key in members:
			kit.placed[key] = members.size() > 1
		if members.size() == kit.parts.size() and not done:
			_display_btn.visible = true
			if kit.paint_pending():
				say("Every part is on the model - press Display model, then paint it. It counts as complete (and is scored) after the paint")
			else:
				say("Every part is on the model - press Display model when you are ready")
			if not _celebrated and not _loading and not kit.paint_pending():
				_celebrated = true
				_celebrate.call_deferred(o)
	while active_step < kit.steps().size() and step_done(active_step):
		active_step += 1
	manual.refresh()


## The last part went on: fanfare, a look at the model, and the choice of what to do with it. Once per build.
## A kit that is painted is not complete (no score, no stream payout, no rating) until the last paint step is done.
func _celebrate_after_paint() -> void:
	if _celebrated or _loading or not done or kit == null or kit.paint_pending():
		return
	_celebrated = true
	_celebrate.call_deferred(null)           # the model is already on display: no cluster to fly the camera to


func _all_joined() -> bool:
	for o in _clusters():
		if (o.get_meta("members") as Dictionary).size() == kit.parts.size():
			return true
	return false


func _celebrate(o: PhysObj) -> void:
	leave_mode(false)
	sounds.fanfare()
	var model_ref: WeakRef = weakref(o)
	get_tree().create_timer(0.45).timeout.connect(func():
		var model := model_ref.get_ref() as PhysObj
		if model != null and not done:
			var b := _bounds_of(model)
			rig.go(model.global_transform * b.get_center(), clampf(b.size.length() * 1.4 + 3.0, 7.0, 34.0), PI + 0.5, 0.5))
	_stream_finish()
	_show_panel()
	_changed()


func _show_panel() -> void:
	_close_panel()
	var q := quality_summary()
	sync_quality()
	var actions := [["Photograph model", func():
			_close_panel()
			display_model()
			if kit.finish_pending():
				say("Finish the paint first, then press Photo")
			else:
				main._on_photo()],
		["Place in display cabinet", func(): _close_panel(); display_model(); main.on_display_model()],
		["Store model", func(): _close_panel(); display_model(); main.on_store_model()],
		["Start another project", func(): _close_panel(); display_model(); main.on_next_project()],
		["Customize and paint", func(): _close_panel(); display_model()],
		["Return to workshop", func(): _close_panel(); display_model(); _home(); main.on_leave_bench()]]
	if KitDefs.Demo.on():                                   # no custom colours there
		actions.remove_at(4)
	if ArticulationTuned.has(String(def["id"])):
		actions.insert(1, ["Move its parts", func(): _close_panel(); display_model(); main.on_play_model()])
	var card := CompleteScreen.make(def, kit.total(), int(_build_time), q, actions, stream_summary(), _completion_info())
	_hud.add_child(card)
	_panel = card


## What makes this finish worth remembering: style, date, whether it is the first of its kit, and anything it earned.
func _completion_info() -> Dictionary:
	var before := 0
	if main != null and main.col != null:
		var mine := String(main.col.builds.get(String(def["id"]), ""))
		before = main.col.models.filter(func(m): return String(m["kit"]) == String(def["id"]) and String(m["uid"]) != mine).size()
	var date := Time.get_date_dict_from_system()
	return {"style": "Painted by hand" if finish == "unpainted" else "Factory colours", "first": before == 0,
		"date": "%04d-%02d-%02d" % [date["year"], date["month"], date["day"]], "number": before + 1, "secs": int(_build_time),
		"demo": KitDefs.Demo.progress_text(main.col) if KitDefs.Demo.on() and main != null and main.col != null else ""}


func _close_panel() -> void:
	if is_instance_valid(_panel):
		_panel.queue_free()
	_panel = null


## Stand the finished model on the display spot, ready for paint, stickers and photos.
func display_model() -> void:
	leave_mode(false)
	_close_panel()
	for o in _clusters():
		if (o.get_meta("members") as Dictionary).size() == kit.parts.size():
			done = true
			_display_btn.visible = false
			kit.finish_assembly()
			_drop_obj(o)
			_changed()
			return


## Photo mode shows the model alone.
func show_loose(on: bool) -> void:
	for o in _objs.values():
		(o as Node3D).visible = on and not o.has_meta("binned")
	_bar.visible = on


# ------------------------------------------------------------------ the booklet's view of progress

func step_done(i: int) -> bool:
	if done:
		return true
	var m: Kit.Mod = kit.steps()[i]
	for o in _clusters():
		var members: Dictionary = o.get_meta("members")
		if members.has(m.part_names[0]):
			for k in m.part_names:
				if not members.has(k):
					return false
			if m.name == "Body":
				return true
			if studio != null and studio.stage != "final":
				return true                    # connections between modules are held back until the paint is done
			return members.keys().any(func(k): return (kit.mod_of[k] as Kit.Mod).name == "Body") \
				or not kit.modules.any(func(x): return x.name == "Body")
	return false


func step_state(i: int) -> Dictionary:
	var m: Kit.Mod = kit.steps()[i]
	var letters: Array = []
	var bags: Array = []
	for k in m.part_names:
		var l := KitPlan.runner_letter_of(def, k)
		if not letters.has(l):
			letters.append(l)
		var bn: String = def["bags"][KitPlan.bag_of_runner(def, l)]["name"]
		if not bags.has(bn):
			bags.append(bn)
	letters.sort()
	return {"done": step_done(i), "bag": ", ".join(bags), "runners": ", ".join(letters)}


func bag_open(bi: int) -> bool:
	return box != null and bi < box.bag_state.size() and (box.bag_state[bi] == "open" or box.bag_state[bi] == "gone")


func current_step_module() -> Kit.Mod:
	var s := kit.steps()
	return s[active_step] if active_step < s.size() else null


func toggle_manual() -> void:
	read_book()


# ------------------------------------------------------------------ camera

## The bench view. A kit whose box stands beside the mat is framed a little wider and towards it.
func home_view() -> Array:
	if box != null and _box_home().origin.x > 1.0:
		return [HOME_TARGET + Vector3(22.0 / KIT_SCALE, 0, 2.0), HOME[0] * 1.24]
	return [HOME_TARGET, HOME[0]]


func _home(smooth := true) -> void:
	leave_mode(false)
	_view_before = []
	var view := home_view()
	if smooth:
		rig.go(view[0], view[1], HOME[1], HOME[2])
	else:
		rig.target = view[0]
		rig.distance = view[1]
		rig.yaw = HOME[1]
		rig.pitch = HOME[2]


## Camera help, only when asked (button or T): look at what is being worked on. The held or selected piece if there is one,
## else every loose piece, else the runners, else the box. The player's heading is kept and any mouse input takes over.
func frame_work() -> void:
	if not Relaxed.camera_help() or not (mode == "bench" or mode == "cut"):
		return
	var list: Array = []
	if _held != null:
		list = [_held]
	elif mode == "cut" and _station != null:
		list = [_station]
	if list.is_empty():
		list = _clusters().filter(func(o): return not o.has_meta("stowed"))
	if list.is_empty():
		list = _objs.values().filter(func(o): return o.kind == "runner" and not o.has_meta("binned") and not o.has_meta("stowed"))
	if list.is_empty():
		list = [_objs["box"]]
	var all := AABB()
	for i in list.size():
		var o := list[i] as PhysObj
		var b: AABB = o.global_transform * _bounds_of(o)
		all = b if i == 0 else all.merge(b)
	_view_before = []
	rig.go(all.get_center(), clampf(all.size.length() * 1.2 + 6.0, 9.0, ZOOM_MAX), rig.yaw, clampf(rig.pitch, 0.9, 1.25))
	say("Framed. Right drag or the wheel takes the camera back at any time")


## Kept for the shared game code (kit completed -> look at the model).
func go_view(v: String, _force := false) -> void:
	if v == "paint":
		rig.go(def["stage_center"], def["finish_dist"], PI + 0.4, 0.4)
	elif v == "main":
		rig.go(def["stage_center"], def["stage_dist"], PI + 0.3, 0.55)
	else:
		_home()


func _inspect(o: PhysObj) -> void:
	var reach: float = {"box": 26.0, "lid": 26.0, "bag": 24.0, "runner": 17.0, "manual": 15.0, "nippers": 8.0}.get(o.kind, 8.0)
	if o.kind == "manual":
		read_book()
	else:
		if o.kind == "runner":
			enter_cut(o)
		elif o.kind == "part":
			focus_build.enter_inspect(o)
		else:
			rig.go(o.global_position, reach, rig.yaw, 0.9)


# ------------------------------------------------------------------ input

func input(event: InputEvent) -> bool:
	if finish == "":
		return true
	if unwrap != null and unwrap.blocks(event):
		return true
	var cam := rig.camera
	if _sanding_input(event):
		return true
	if (mode == "pair" or mode == "inspect") and (event is InputEventMouse or event is InputEventKey):
		if event is InputEventKey and event.keycode == KEY_C:
			return false
		focus_build.handle(event)
		return true
	if event is InputEventMouseButton:
		match event.button_index:
			MOUSE_BUTTON_LEFT:
				if done and event.pressed and kit.sticker_pending() and not kit.paint_pending():
					return false
				if done and event.pressed and kit.paint_pending() and kit.part_at(cam, event.position) != "":
					return true
				if event.pressed:
					_left_down(event)
				else:
					_left_up(event)
			MOUSE_BUTTON_RIGHT:
				rig.stop_flight()
				_turning = event.pressed and _held != null
				_orbit = event.pressed and _held == null
			MOUSE_BUTTON_MIDDLE:
				rig.stop_flight()
				_pan = event.pressed
			MOUSE_BUTTON_WHEEL_UP, MOUSE_BUTTON_WHEEL_DOWN:
				if event.pressed:
					rig.stop_flight()
					var up: bool = event.button_index == MOUSE_BUTTON_WHEEL_UP
					if _held != null and _held.kind == "part" and not event.shift_pressed:
						if _zoom_back.is_empty():
							_zoom_back = [rig.target, rig.distance]
						if up:
							rig.target = rig.target.lerp(focus_build.center(_held), 0.3)
						rig.distance = clampf(rig.distance * (0.85 if up else 1.18), 4.0, ZOOM_MAX)
						_keep_held_in_place()
					elif _held != null:
						_hold_h = clampf(_hold_h + (0.6 if up else -0.6), (FLOOR_Y + 0.2) if _held.kind == "box" else 0.6, 16.0)
					else:
						rig.distance = clampf(rig.distance * (0.9 if up else 1.1), 6.0, ZOOM_MAX)
		return true
	if event is InputEventMouseMotion:
		if _turning and _held != null:
			_turn(event.relative)
		elif _orbit:
			rig.yaw -= event.relative.x * 0.006
			rig.pitch = clampf(rig.pitch + event.relative.y * 0.006, 0.3, 1.5)
		elif _pan:
			var k := rig.distance * 0.0016
			var right := cam.global_basis.x
			var fwd := Vector3(-cam.global_basis.z.x, 0, -cam.global_basis.z.z).normalized()
			rig.target += (-right * event.relative.x + fwd * event.relative.y) * k
			rig.target.x = clampf(rig.target.x, -HALF_X, HALF_X)
			rig.target.z = clampf(rig.target.z, -HALF_Z, HALF_Z)
		elif _held == null and _press.has("done"):
			pass                                  # a finished tear owns this press until release: no carrying the bag
		elif _held == null and (_press.has("tear") or _press.has("slide")) and _bag_gesture_move(event.position):
			pass
		elif _held == null and not _press.is_empty() and event.position.distance_to(_press["at"]) > (12.0 if (_press["obj"] as PhysObj).kind == "bag" else 5.0):
			_pick_up(_press["obj"])
		elif _held == null and _press.is_empty() and mode != "cut":
			kit.hover_gate(_gate_at(event.position))
		return true
	if booklet != null and booklet.is_open():
		if event is InputEventKey and event.pressed and not event.echo and event.keycode in [KEY_M, KEY_X]:
			booklet.close_book()
		return true                               # reading: nothing else on the bench reacts
	if event is InputEventKey and event.pressed and not event.echo:
		match event.keycode:
			KEY_SPACE: _home()
			KEY_ESCAPE:
				if mode == "bench" and not manual.visible:
					pause_requested.emit()          # nothing to back out of: the pause menu
				else:
					leave_mode()
			KEY_M: toggle_manual()
			KEY_X:
				if manual.visible:
					manual.close_book()
			KEY_LEFT:
				if manual.visible:
					manual.turn(-1)
			KEY_RIGHT:
				if manual.visible:
					manual.turn(1)
			KEY_R: _align_held()
			KEY_Q: _roll(0.26)
			KEY_E: _roll(-0.26)
			KEY_G: gather()
			KEY_T: frame_work()
			KEY_V: trim_nub()
			KEY_F: sand_stroke()
			KEY_I:
				var look: PhysObj = _held if _held != null else (focus_build.sel[0] if not focus_build.sel.is_empty() else _selected)
				if look != null and is_instance_valid(look) and look.kind == "part":
					if look == _held:
						_held = null
						look.set_held(false)
					focus_build.enter_inspect(look)
			KEY_H: _toggle_ghosts()
			_: return event.keycode != KEY_C          # the old station keys do nothing on the bench
		return true
	return false


func _gate_at(pos: Vector2) -> Dictionary:
	var g := kit.pick_gate(rig.camera, pos)
	var rid: String = "" if g.is_empty() else "r:" + kit.runner_of_part(g["part"])
	if g.is_empty() or not _objs.has(rid) or (_objs[rid] as PhysObj).has_meta("stowed"):
		return {}
	return g


## True when `o` is what a click at `pos` would hit.
func _hit_check(o: PhysObj, pos: Vector2) -> bool:
	var h := _ray(pos)
	return not h.is_empty() and h["collider"] == o


func _ray(pos: Vector2, extra_mask := 0) -> Dictionary:
	var from := rig.camera.project_ray_origin(pos)
	var q := PhysicsRayQueryParameters3D.create(from, from + rig.camera.project_ray_normal(pos) * 500.0)
	q.collision_mask = PhysObj.LAYER_OBJ | BoxScene.LAYER | extra_mask
	var hit := main.get_world_3d().direct_space_state.intersect_ray(q)
	if hit.is_empty() or Input.is_key_pressed(KEY_SHIFT):      # Shift: take the container, not what is in it
		return hit
	return _through_container(hit, pos)


func _left_down(event: InputEventMouseButton) -> void:
	_press = {}
	var guides := main.get_node_or_null("Guides") as Guides      # the tutorial: only the step it is on
	if mode == "cut" and _view_before.is_empty():
		if not _gate.is_empty():
			if guides == null or guides.lets("gate"):
				_cut(_gate)
			return
	else:
		var gate := _gate_at(event.position)
		if not gate.is_empty():                  # first click on a gate brings that runner to the cutting station
			if guides != null and not guides.lets("gate"):
				return
			enter_cut(_objs["r:" + kit.runner_of_part(gate["part"])])
			return
	var hit := _ray(event.position)
	if hit.is_empty():
		return
	var body := hit["collider"] as Node
	if guides != null and not guides.lets(_press_kind(body, hit["normal"]), _press_bag_idx(body)):
		return
	var o: PhysObj = body as PhysObj
	var lid_grab := false
	if body.has_meta("act"):
		match String(body.get_meta("act")):
			"lid":
				lid_grab = (hit["normal"] as Vector3).y > 0.6     # by the top: the cover comes off; by a side: the whole box
				o = _objs["box"]
			"booklet":
				o = take_manual()
			"bag":
				o = take_bag(int(body.get_meta("bag")))
	if o == null or o.kind == "busy" or (mode == "cut" and (o == _station or o.kind == "nippers")):
		return
	if o.kind == "part":
		_selected = o
	if mode == "build" and o == _base:
		return                                   # the work stays still
	if o.kind == "box" and not (lid_grab and lid_on) and _cat_in_box():
		return
	if event.double_click and o.kind != "bag":
		_inspect(o)
		return
	if o.kind == "box" and lid_on and body.has_meta("act") == false:
		lid_grab = (hit["normal"] as Vector3).y > 0.6
	_press = {"obj": o, "at": event.position, "lid": lid_grab}
	if o.kind == "bag":
		_press_bag(o, hit["position"], event.position)
	if o.kind == "manual" and manual.visible:
		_press["page"] = hit["position"]


## What a press on this body would take hold of: "lid" (the cover, on or off the box), "box", "manual", "bag", "runner", "part"...
func _press_kind(body: Node, normal: Vector3) -> String:
	var kind: String = {"booklet": "manual"}.get(String(body.get_meta("act")), String(body.get_meta("act"))) if body.has_meta("act") else \
			((body as PhysObj).kind if body is PhysObj else "")
	return "box" if kind == "lid" and lid_on and normal.y <= 0.6 else ("lid" if kind == "box" and lid_on and normal.y > 0.6 else kind)


func _press_bag_idx(body: Node) -> int:
	if body.has_meta("bag"):
		return int(body.get_meta("bag"))
	return _bag_idx(body) if body is PhysObj and (body as PhysObj).kind == "bag" else -1


## Bags: moving is a drag on the body; tearing is a drag from the sealed upper-left corner; runners slide out of a torn bag
## toward its open mouth. Everything is in the bag's own frame, so turning the bag turns the gesture. A click does nothing.
const BAG_CORNER_PX := 90.0
const BAG_PULL_OUT := 2.0


func _bag_idx(o: PhysObj) -> int:
	return int(o.uid.trim_prefix("bag"))


## Not completely clear of the box (or stowed in it): it can be carried, not opened.
func _bag_in_box(o: PhysObj) -> bool:
	if not _objs.has("box") or o.has_meta("binned"):
		return false
	var i := _bag_idx(o)
	var reach := maxf(box.bag_width(i), box.bag_half(i) * 2.0) * 0.5
	return o.has_meta("stowed") or _within(_objs["box"], o.global_position, reach)


func _bag_plane_y(o: PhysObj) -> float:
	var i := _bag_idx(o)
	return box.bag_node(i).global_position.y + box.bag_top(i)


func _press_bag(o: PhysObj, point: Vector3, at: Vector2) -> void:
	var i := _bag_idx(o)
	var node := box.bag_node(i)
	if _bag_in_box(o):
		_press["bagmsg"] = "Take the bag out of the box first, then open it on the bench"
		return
	var l := node.to_local(point)
	match String(box.bag_state[i]):
		"table":
			var w := box.bag_width(i)
			var corner := rig.camera.unproject_position(node.to_global(Vector3(-w / 2.0, 0.0, box.bag_half(i)))).distance_to(at) < BAG_CORNER_PX
			var band := l.z > box.bag_half(i) - 3.0 and l.x < w * 0.1           # the sealed edge, left of the middle
			var seam := l.x < -w / 2.0 + 2.5 and l.z > 0.0                       # the left seam, upper half
			if (corner or band or seam) and not Input.is_key_pressed(KEY_SHIFT):
				_press["tear"] = i
				_press["ts"] = node.to_local(_on_plane(at, _bag_plane_y(o)))
				_press["tbase"] = box.pack(i).tear
			else:
				_press["bagmsg"] = "Hold the sealed upper-left edge (or the left seam) and drag to tear it open. Drag the middle to move the bag"
		"torn":
			_press["slide"] = i
			_press["ts"] = node.to_local(_on_plane(at, _bag_plane_y(o)))


## Mouse motion of a tear or a runner slide; false when the drag should simply move the bag.
func _bag_gesture_move(pos: Vector2) -> bool:
	if _bag_in_box(_press["obj"]):
		_press.erase("tear")
		_press.erase("slide")
		return false                           # inside the box a drag can only carry the bag
	var at: Vector2 = _press["at"]
	if pos.distance_to(at) < 4.0:
		return true
	if _press.has("tear"):
		var i: int = _press["tear"]
		if box.bag_state[i] != "table":
			return true
		var node := box.bag_node(i)
		var pack := box.pack(i)
		var l := node.to_local(_on_plane(pos, _bag_plane_y(_press["obj"])))
		var start: Vector3 = _press["ts"]
		if not _press.has("tearing"):
			_press["tearing"] = true
			pack.side = -1                     # always from the left corner of the sealed edge
			pack.grab = 0.45
			box.play_crinkle()
		var across := maxf((l.x - start.x) / box.bag_width(i), (start.z - l.z) / (box.bag_half(i) * 1.2))      # along the sealed edge, or down the left seam
		var base: float = _press["tbase"]
		var before := pack.segments_off()
		pack.pull = l
		if base <= 0.0:
			pack.stretch = clampf(across / 0.16, 0.0, 1.0) * (1.0 - clampf((across - 0.16) * 4.0, 0.0, 0.75))
			pack.tear = maxf(pack.tear, clampf((across - 0.16) / 0.8, 0.0, 1.0))
		else:
			pack.tear = maxf(pack.tear, clampf(base + across / 0.8, 0.0, 1.0))
		pack.grab = 0.45 + 0.35 * clampf(across, 0.0, 1.0)
		pack.refresh()
		if pack.segments_off() > before:
			box.play_rip()
		if pack.tear >= 0.97:
			_press.erase("tear")
			_press["done"] = true
			box.finish_tear(i)
			say("Torn open. Drag a runner out through the open edge")
		return true
	if _press.has("slide"):
		var i: int = _press["slide"]
		var node := box.bag_node(i)
		var j := box.runner_at(i, Vector3.ZERO)
		if j < 0:
			return false
		if not _press.has("sliding"):
			var mouth := rig.camera.unproject_position(node.to_global(Vector3(0, 0, 1))) - rig.camera.unproject_position(node.to_global(Vector3.ZERO))
			if (pos - at).normalized().dot(mouth.normalized()) < 0.7:
				_press.erase("slide")          # a drag in any other direction moves the bag
				return false
			_press["sliding"] = j
			_press["origin"] = box.runner_proxy(i, j).position
			box.play_crinkle()
		var start: Vector3 = _press["ts"]
		var l := node.to_local(_on_plane(pos, _bag_plane_y(_press["obj"])))
		var z := clampf(l.z - start.z, 0.0, 7.0)
		box.runner_proxy(i, _press["sliding"]).position = (_press["origin"] as Vector3) + Vector3(0, 0.25 * clampf(z, 0.0, 1.0), z)
		return true
	return false


## Mouse released on a bag without having picked it up.
func _bag_release(page: Dictionary) -> void:
	var o: PhysObj = page["obj"]
	var i := _bag_idx(o)
	if page.has("tearing"):
		if box.bag_state[i] == "table":
			box.relax(i)
			say("Not torn through - grab the upper-left edge again to keep tearing")
		return
	if page.has("sliding"):
		var proxy := box.runner_proxy(i, page["sliding"])
		if proxy.position.z - (page["origin"] as Vector3).z >= BAG_PULL_OUT:
			box.take_runner(i, page["sliding"], true)
		else:
			create_tween().tween_property(proxy, "position", page["origin"], 0.25)
		return
	if page.has("done"):
		return
	if page.has("bagmsg"):
		say(page["bagmsg"])
	elif page.has("slide"):
		say("Drag a runner toward the open edge to slide it out")
	if _bag_in_box(o) and not o.held:       # a plain click leaves a boxed bag exactly where it was
		o.set_held(true)
		_store(o)


## The workshop cat gets out before its box can be moved.
func _cat_in_box() -> bool:
	var cat := RoomCat.get_in(main)
	if cat == null or not cat.holds_box():
		return false
	cat.ask_out()
	say("The cat is getting out of the box first")
	return true


func _pick_up(o: PhysObj) -> void:
	focus_build.clear_selection()
	if o.kind == "lid" and lid_nested:
		say("The box sits in the cover: lift the box out, or press Lid under box again")
		return
	if o.kind == "box" and _press.get("lid", false) and lid_on:
		o = take_lid()
	_press["obj"] = o
	_forget_stored(o)
	if o.kind == "box" and not lid_on:
		_stow_contents(false)
	elif o.kind == "tray":
		_stow_contents(false, "tray")
	_held = o
	for other in o.get_collision_exceptions():
		o.remove_collision_exception_with(other)
	o.axis_lock_angular_x = false
	o.axis_lock_angular_z = false
	o.set_held(true)
	_ghost_through(o, true)               # carried above the desk: it never bulldozes anything
	_hold_h = clampf(o.global_position.y + 1.6, 1.6, 7.0)       # a small lift: carried things stay near the desk
	if o.kind == "box" or o.kind == "tray":
		_hold_h = o.global_position.y + 0.4       # big containers slide along the desk instead of hovering
	var at := _on_plane(_press["at"], _hold_h)
	_hold_offset = o.global_position - at
	_hold_offset.y = 0.0
	_held_from = _press["at"]
	if o.kind == "lid":
		_hold_h = o.global_position.y
		_hold_offset = o.global_position - _on_plane(_press["at"], _hold_h)
		_hold_offset.y = 0.0
	if mode == "build" and o.kind == "part" and is_instance_valid(_base):
		_hold_h = _base.global_position.y            # a comfortable working height, centred on the cursor
		_hold_offset = Vector3.ZERO
	if o.kind == "bag":
		box.play_crinkle()
	else:
		sounds.play("tick" if o.kind == "part" else o.sound, -14.0, 1.25)


## Zooming the camera must never move the piece in your hand: after the view changes, the cursor-to-piece offset is re-measured
## on the new view so the piece stays exactly where it is in the world (it follows the cursor again from there).
func _keep_held_in_place() -> void:
	if _held == null:
		return
	rig._apply()                                  # the camera node follows the rig at the next frame; bring it up to date now
	var at := _on_plane(get_viewport().get_mouse_position(), _hold_h)
	_hold_offset = _held.global_position - at
	_hold_offset.y = 0.0


func _on_plane(pos: Vector2, y: float) -> Vector3:
	var from := rig.camera.project_ray_origin(pos)
	var dir := rig.camera.project_ray_normal(pos)
	if dir.y > -0.02:
		return from + dir * 30.0
	return from + dir * ((y - from.y) / dir.y)


func _turn(rel: Vector2) -> void:
	_turn_rel += rel           # applied in the physics tick: a frozen body's transform set from input is overwritten


func _apply_turn(rel: Vector2) -> void:
	if _held.kind == "part":
		focus_build.spin_drag(_held, rel)
		return
	var cam := rig.camera.global_basis
	var r := Basis(Vector3.UP, rel.x * 0.012)
	if not _held.flat_only:
		r = r * Basis(cam.x, rel.y * 0.012)
	var xf := _held.global_transform
	xf.basis = (r * xf.basis).orthonormalized()
	_held.global_transform = xf


func _roll(a: float) -> void:
	if _held != null and not _held.flat_only:
		var xf := _held.global_transform
		xf.basis = (Basis(-rig.camera.global_basis.z, a) * xf.basis).orthonormalized()
		_held.global_transform = xf


func _left_up(event: InputEventMouseButton) -> void:
	var page := _press
	_press = {}
	_turning = false
	if _held == null:
		if page.has("page") and manual.visible:
			_click_page(page["page"])
		elif page.has("obj") and (page["obj"] as PhysObj).kind == "bag":
			_bag_release(page)
		elif page.has("obj") and (page["obj"] as PhysObj).kind == "part" and mode == "bench" and not done:
			var guides := main.get_node_or_null("Guides") as Guides
			var single := guides != null and guides.one_at_a_time()
			if single:
				focus_build.clear_selection()
			focus_build.tap(page["obj"])
			if single:
				refresh_coach()
		return
	var o := _held
	_held = null
	var cand := _cand
	_cand = {}
	_hide_preview()
	if not _zoom_back.is_empty():
		rig.go(_zoom_back[0], _zoom_back[1], rig.yaw, rig.pitch)
		_zoom_back = []
	if o.kind != "lid" and (Vector2(o.global_position.x - BIN_AT.x, o.global_position.z - BIN_AT.z).length() < BIN_R + 0.8 or (_disposable(o) and _aiming_at_bin())):
		if _disposable(o):
			_bin_it(o)
			if waste_bin != null:
				waste_bin.disposed()
			box._play("rustle")
			say("Thrown away")
			_changed()
			return
		o.global_position += Vector3(BIN_R + 3.0, 0, 0)
		say("That stays - only empty runners and empty bags go in the bin")
	if not lid_on and (o.kind == "runner" or o.kind == "bag" or o.kind == "manual") and _objs.has("box") and _within(_objs["box"], o.global_position):
		_store(o)
		_changed()
		return
	if o.kind == "part" and not cand.is_empty() and is_instance_valid(cand["other"]) and (cand["other"] as PhysObj).kind == "part":
		if sand_block(o, cand["other"]):
			cand = {}
		_ghost_through(o, false)
		merge(o, cand["other"], cand["joint"])
		return
	if o.kind == "lid" and _try_close(o):
		_changed()
		return
	_ghost_through(o, false)
	var into := _container_under(o.global_position, o)
	if into != null:
		_settle_into(o, into)
	if o.kind == "box":
		o.global_rotation = Vector3(0, o.global_rotation.y, 0)
		o.global_position.y = FLOOR_Y
	_lift_clear(o)
	o.set_held(false)
	if o.kind == "tray" or (o.kind == "box" and not lid_on):
		_unstow_all.call_deferred()
	o.linear_velocity = Vector3.ZERO     # no mouse velocity carried into the body
	o.angular_velocity = Vector3.ZERO
	_changed()


## Never let go of something while it pokes through the bench.
func _lift_clear(o: PhysObj) -> void:
	var low := 1e9
	for c in o.get_children():
		if c is CollisionShape3D:
			var box_shape := (c as CollisionShape3D).shape as BoxShape3D
			if box_shape:
				low = minf(low, (((c as CollisionShape3D).global_transform) * AABB(-box_shape.size / 2.0, box_shape.size)).position.y)
			else:
				low = minf(low, (c as CollisionShape3D).global_position.y - 0.3)
	if low < FLOOR_Y:
		o.global_position.y += FLOOR_Y - low + 0.02


## The cover can only move sideways once its rim is above the bottom box's walls; over the box it cannot go lower.
func _guide_lid(before: Vector3, next: Vector3, dt: float) -> Vector3:
	var bx := _objs["box"] as PhysObj
	var clear := bx.global_position.y + box.box_h + _lid_mid() + 0.35
	var over := false
	for p in [before, next]:
		var rel := bx.global_transform.affine_inverse() * (p as Vector3)
		over = over or (absf(rel.x) < box.lid_size().x and absf(rel.z) < box.lid_size().z)
	if not over:
		return next
	if before.y < clear - 0.05:
		return Vector3(before.x, move_toward(before.y, clear, 16.0 * dt), before.z)      # straight up
	return Vector3(next.x, maxf(next.y, clear), next.z)


func _physics_process(dt: float) -> void:
	if FrameBudget.loading:          # the node is in the tree while its set-up is still being spread over frames
		return
	for o in _objs.values():
		var st := o as PhysObj
		if st.has_meta("stowed") and _objs.has(st.get_meta("holder")):
			var want_xf: Transform3D = (_objs[st.get_meta("holder")] as PhysObj).global_transform * (st.get_meta("stowed") as Transform3D)
			if not st.global_transform.is_equal_approx(want_xf):       # writing an unchanged pose still wakes every body touching it
				st.global_transform = want_xf
	if _held != null:
		if _turn_rel != Vector2.ZERO:
			var r := _turn_rel
			_turn_rel = Vector2.ZERO
			_apply_turn(r)
		var mouse := get_viewport().get_mouse_position()
		var goal := _on_plane(mouse, _hold_h) + _hold_offset
		var raw_z := goal.z
		goal.x = clampf(goal.x, -HALF_X + 1, HALF_X - 1)
		goal.z = clampf(goal.z, -HALF_Z + 1, HALF_Z - 1)
		if _held.kind != "lid" and _disposable(_held) and _aiming_at_bin():
			goal = BIN_AT + Vector3(0, 3.0, 0)         # pointing at the bin: the item flies to the chute
		elif _held.kind != "lid" and _disposable(_held) and absf(goal.x - BIN_AT.x) < BIN_R * 2.6:
			# the bin stands beside the desk: only while carrying something it takes is the way to it open
			goal.z = clampf(raw_z, BIN_AT.z - 1.0, HALF_Z - 1)
		var over := _container_under(goal, _held)
		if over != null:                  # clear the walls
			goal.y = maxf(goal.y, over.global_position.y + _inside_size(over).y + _depth_below(_held) + 0.3)
		var before := _held.global_position
		var next := before.lerp(goal, 1.0 - exp(-20.0 * dt))
		if _held.kind == "lid" and _objs.has("box"):
			next = _guide_lid(before, next, dt)
		_cand = _find_candidate(_held, goal) if _held.kind == "part" else {}
		if not _cand.is_empty() and kit.preset != "expert":
			# depth and fine rotation are done for them: hover just outside the socket, along the insertion direction
			var other: PhysObj = _cand["other"]
			var f := _frame(other)
			var seat := f
			seat.origin += f.basis * _out_dir(_held, other, _cand["joint"]) * 0.9
			next = before.lerp(_body_from_frame(_held, seat).origin, 1.0 - exp(-14.0 * dt))
			if not _turning:
				var q := _held.global_basis.orthonormalized().get_rotation_quaternion()
				_held.global_basis = Basis(q.slerp(f.basis.orthonormalized().get_rotation_quaternion(), 1.0 - exp(-10.0 * dt)))
		if _held.kind == "part":
			slide_move(_held, next - before)
			if mode != "pair" and mode != "inspect":
				_keep_part_on_mat(_held)
		else:
			_held.global_position = next
		_hold_vel = (_held.global_position - before) / maxf(dt, 0.001)
	# Constrain only loose cut parts; leave packaging, tools and focused assembly alone.
	if mode != "pair" and mode != "inspect":
		for part in _clusters():
			var p := part as PhysObj
			if p != _held and not p.freeze and not p.sleeping and not p.has_meta("stowed") and not p.has_meta("binned"):
				_keep_part_on_mat(p)
	_lost_t += dt
	if _lost_t > 1.0:
		_lost_t = 0.0
		_wake_floaters()
		for o in _objs.values():
			var p: Vector3 = (o as PhysObj).global_position
			if o != _held and not (o as PhysObj).has_meta("stowed") and not (o as PhysObj).has_meta("binned") and not (o as PhysObj).has_meta("parked") and (p.y < -0.3 or absf(p.x) > HALF_X + 2 or absf(p.z) > HALF_Z + 2):
				var back := Vector3(p.x, 2.5, p.z) if absf(p.x) < HALF_X and absf(p.z) < HALF_Z else Vector3(randf_range(-3, 3), 4.0, randf_range(-3, 3))
				o.global_position = back
				o.rest()


## Safety net: a loose body that is asleep (or parked) with nothing under it is woken so gravity brings it down.
func _wake_floaters() -> void:
	for o in _objs.values():
		var p := o as PhysObj
		if p == _held or p.held or p.anchored or p.has_meta("stowed") or p.has_meta("binned") or p.has_meta("parked") or p.kind == "lid":
			continue
		if not (p.sleeping or p.freeze):
			continue
		var prm := PhysicsTestMotionParameters3D.new()
		prm.from = p.global_transform
		prm.motion = Vector3(0, -0.5, 0)
		var res := PhysicsTestMotionResult3D.new()
		if not PhysicsServer3D.body_test_motion(p.get_rid(), prm, res):
			p.freeze = false
			p.sleeping = false


## Keep the rotated footprint of a cut part inside the mat. The open box and the organizer stand off the mat: a part in
## one of them stays there, and a part in the hand may be carried across to them.
func _keep_part_on_mat(p: PhysObj) -> void:
	if p.kind != "part":
		return
	var area := MAT
	if p == _held or p.held:
		for c in _containers():
			var half := _inside_size(c)
			var at: Vector3 = (c as PhysObj).global_position
			area = area.merge(Rect2(at.x - half.x, at.z - half.z, half.x * 2.0, half.z * 2.0))
	elif _container_under(p.global_position, p) != null:
		return
	var local := _bounds_of(p)
	if not local.has_volume():
		return
	var bounds: AABB = p.global_transform * local
	var dx := 0.0
	var dz := 0.0
	if bounds.size.x <= area.size.x:
		dx = clampf(0.0, area.position.x - bounds.position.x, area.end.x - bounds.end.x)
	else:
		dx = area.get_center().x - bounds.get_center().x
	if bounds.size.z <= area.size.y:
		dz = clampf(0.0, area.position.y - bounds.position.z, area.end.y - bounds.end.z)
	else:
		dz = area.get_center().y - bounds.get_center().z
	if absf(dx) + absf(dz) < 0.0001:
		return
	p.global_position += Vector3(dx, 0.0, dz)
	if not p.held:
		var v := p.linear_velocity
		if dx != 0.0 and v.x * dx < 0.0:
			v.x = 0.0
		if dz != 0.0 and v.z * dz < 0.0:
			v.z = 0.0
		p.linear_velocity = v


## Recovery: bring loose cut parts onto the mat.
func gather() -> void:
	var parts := _clusters()
	var i := 0
	for o in parts:
		if o != _held and not o.has_meta("stowed") and _container_under(o.global_position, null) == null:
			var mid := MAT.get_center()
			o.global_position = Vector3(mid.x + ((i % 7) - 3) * 2.6, 2.0, clampf(mid.y - 8.0 + (i / 7) * 2.8, MAT.position.y + 1.0, MAT.end.y - 1.0))
			_keep_part_on_mat(o)
			o.rest()
			o.sleeping = false
			i += 1
	say("Gathered %d loose pieces" % i if i > 0 else "No loose pieces to gather")
	_changed()


## Optional guide: faint outlines where each neighbour of the held (or every loose) piece would sit.
func _toggle_ghosts() -> void:
	_ghosts = not _ghosts
	_ghost_btn.text = "Hints: %s (H)" % ("ON" if _ghosts else "OFF")
	if not _ghosts:
		for g in _ghost_nodes:
			g.visible = false


func _process(dt: float) -> void:
	if FrameBudget.loading:          # the node is in the tree while its set-up is still being spread over frames
		return
	_offer_painting(dt)
	_celebrate_after_paint()
	if _frame_btn != null:
		_frame_btn.visible = Relaxed.camera_help() and (mode == "bench" or mode == "cut")
	_tick_bin(dt)
	_tick_pads(dt)
	_update_shadows()
	_update_sand_mark()
	_camera_guard()
	if finish != "" and not done and not _celebrated:
		_build_time += dt
	if mode == "cut" and is_instance_valid(_station):
		_follow_nippers(dt)
	if mode == "build" and not is_instance_valid(_base):
		mode = "bench"
	_show_preview()
	_leave_btn.visible = mode != "bench"
	_leave_btn.text = "Finish Cutting (Esc)" if mode == "cut" else ("Put it back (Esc)" if mode == "inspect" else ("Cancel / set down (Esc)" if mode == "pair" else "Leave assembly (Esc)"))
	_swap_btn.visible = mode == "pair" and is_instance_valid(focus_build.mover)
	_next_btn.visible = mode == "pair"
	_fit_btn.visible = _swap_btn.visible and kit.preset != "expert"
	_gather_btn.visible = mode != "pair"
	_build_btn.visible = false
	_move_btn.visible = not _clusters().is_empty() and not done and mode != "inspect" and mode != "pair"
	_move_btn.text = "Bring fitting pieces" if mode == "build" else "Tidy loose"
	_studio_btn.visible = studio != null and studio.stage == "build" and mode == "bench" and studio_modules_built()
	if not _ghosts:
		for g in _ghost_nodes:
			g.visible = false
		return
	var used := 0
	var fb := focus_build
	# only the attempted connection: the active piece where it would sit against the receiver's CURRENT transform
	if mode == "pair" and is_instance_valid(fb.base) and is_instance_valid(fb.mover) and fb.mover.kind == "part" and not fb.joint.is_empty():
		var f := _frame(fb.base)
		for key in fb.mover.get_meta("members"):
			if used >= _ghost_nodes.size():
				var g := MeshInstance3D.new()
				var m := StandardMaterial3D.new()
				m.albedo_color = Color(0.3, 0.8, 1.0, 0.45)
				m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
				m.emission_enabled = true
				m.emission = Color(0.3, 0.8, 1.0)
				m.emission_energy_multiplier = 0.25
				g.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
				g.material_override = m
				main.add_child(g)
				_ghost_nodes.append(g)
			var gn := _ghost_nodes[used]
			gn.mesh = (kit.parts[key] as MeshInstance3D).mesh
			gn.global_transform = f * (kit.targets[key] as Transform3D)
			gn.visible = true
			used += 1
	for i in range(used, _ghost_nodes.size()):
		_ghost_nodes[i].visible = false


# ------------------------------------------------------------------ HUD

func _build_hud(parent: Control) -> void:
	_hud = parent
	_bar = PanelContainer.new()
	_bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_bar.anchor_top = 1.0
	_bar.anchor_bottom = 1.0
	_bar.anchor_right = 1.0
	_bar.offset_top = -80
	_bar.grow_vertical = Control.GROW_DIRECTION_BEGIN      # an extra line opens upwards, never off the screen
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.06, 0.07, 0.09, 0.75)
	sb.set_content_margin_all(6)
	_bar.add_theme_stylebox_override("panel", sb)
	parent.add_child(_bar)
	var v := VBoxContainer.new()
	v.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_bar.add_child(v)
	coach = Label.new()
	coach.add_theme_font_size_override("font_size", 15)
	coach.add_theme_color_override("font_color", Color(1.0, 0.9, 0.65))
	v.add_child(coach)
	_row = HBoxContainer.new()
	v.add_child(_row)
	add_tool_button("Manual (M)", toggle_manual)
	add_tool_button("Bench view (Space)", func(): _home())
	_gather_btn = add_tool_button("Gather loose (G)", gather)
	_frame_btn = add_tool_button("Frame my pieces (T)", frame_work)
	_frame_btn.tooltip_text = "Relaxed Mode: move the camera to show what you are working on. It only moves when you ask"
	_frame_btn.visible = false
	_frame_btn.reparent(v)                  # its own line above the toolbar, which is already full at 1280 wide
	v.move_child(_frame_btn, _row.get_index())
	_frame_btn.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	_ghost_btn = add_tool_button("Hints: OFF (H)", _toggle_ghosts)
	if Relaxed.on():                        # placement hints start switched on
		_toggle_ghosts()
	_leave_btn = add_tool_button("Leave", func(): leave_mode())
	_swap_btn = add_tool_button("Swap pieces (S)", func(): focus_build.swap())
	_swap_btn.visible = false
	_fit_btn = add_tool_button("Turn to fit (T)", func(): focus_build.turn_to_fit())
	_fit_btn.visible = false
	_next_btn = add_tool_button("Next piece (N)", func(): focus_build.next_piece())
	_next_btn.visible = false
	_build_btn = add_tool_button("Build on selected", func(): enter_build(_selected))
	_move_btn = add_tool_button("Tidy loose", move_pieces)
	for b in [_leave_btn, _build_btn, _move_btn]:
		b.visible = false
	_nest_btn = add_tool_button("Lid under box", toggle_nest)
	_park_btn = add_tool_button("Box to cabinet", toggle_park_box)
	_display_btn = add_tool_button("Display model", display_model)
	_display_btn.visible = false
	_studio_btn = add_tool_button("Move to painting station", studio_transfer)
	_studio_btn.visible = false
	var sp := Control.new()
	sp.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_row.add_child(sp)


func add_tool_button(text: String, cb: Callable) -> Button:
	var b := Button.new()
	b.text = text
	b.focus_mode = Control.FOCUS_NONE
	b.pressed.connect(cb)
	_row.add_child(b)
	return b


func say(text: String) -> void:
	if coach:
		var guides := main.get_node_or_null("Guides") as Guides if main != null else null
		coach.text = "" if guides != null and guides.explains() else text


func refresh_coach() -> void:
	var guides := main.get_node_or_null("Guides") as Guides
	if guides != null and guides.leads():             # the tutorial card says what to do; a second voice would only confuse
		say("")
		return
	if unwrap != null and unwrap.seal != null:
		say(unwrap.hint())
		return
	if manual != null and manual.visible and not _view_before.is_empty():
		say("Page buttons or arrow keys turn pages. M sits back, X closes, drag the booklet to move it")
	elif mode == "cut":
		say("Cutting: bring the jaws to a gate (it lights up) and click. Esc to leave")
	elif mode == "pair":
		say("Drag piece 2 to piece 1. Right-drag turns a piece. Green = let go to join. Esc cancels")
	elif mode == "inspect":
		say("Inspecting: drag to turn it, wheel zooms, Q/E roll. Esc to put it back")
	elif mode == "build":
		say("Building: drag a fitting piece to the glowing socket and let go. Right-drag orbits, Esc to leave")
	elif studio != null and studio.stage == "paint":
		say("Your modules are at the painting station. Click the spray booth in the room to continue painting")
	elif studio != null and studio.stage == "build" and studio_modules_built():
		say("Every module is built. Press Move to painting station (the modules are painted one by one, then joined)")
	elif done:
		say("The model is on display")
	elif lid_on:
		say("Drag the art cover off by its top (drag a side to move the whole box)")
	elif not manual_out:
		say("The booklet and bags are loose - arrange them however you like")
	elif box.bag_state.any(func(s): return s == "table") and not _objs.keys().any(func(k): return String(k).begins_with("r:")):
		say("Take a bag out of the box, then hold its sealed upper-left edge and drag to tear it open")
	else:
		say("Click two parts that fit to join them, double-click to look closely. Dragging moves a part (Shift+wheel: height)")


# ------------------------------------------------------------------ Paint It Myself (build -> painting station -> final assembly)

## A fresh unpainted build starts the new workflow when the kit supports it; otherwise it keeps the classic paint step.
func _begin_studio() -> void:
	var why := PaintStudio.unsupported_reason(self)
	if why != "":
		push_warning("Paint It Myself is not available for %s: %s" % [def["id"], why])
		return
	studio = PaintStudio.create(self)
	_studio_apply()


## Put the kit under the rules of the current stage.
func _studio_apply() -> void:
	kit.set_paint_enabled(false)                 # no whole-model paint step on the mat in this workflow
	asm.defer_cross = studio.stage != "final"
	kit.studio_painted = studio.stage == "final" and not studio.own_way
	kit._paint_refresh()
	if manual != null:
		manual.rebuild_pages()


## The cluster that holds every part of a module (null while it is not built).
func studio_cluster(module_name: String) -> PhysObj:
	for m in kit.modules:
		if m.name != module_name:
			continue
		for o in _clusters():
			var members: Dictionary = o.get_meta("members")
			if m.part_names.all(func(k): return members.has(k)):
				return o
	return null


func studio_modules_built() -> bool:
	if studio == null:
		return false
	for n in studio.module_names():
		if studio_cluster(n) == null:
			return false
	return true


## "Move to painting station": the whole tray goes together; the build keeps its identity and nothing is registered as finished.
func studio_transfer() -> void:
	if studio == null or studio.stage != "build" or not studio_modules_built():
		return
	leave_mode(false)
	studio.stage = "paint"
	_studio_apply()
	_studio_tray(true)
	save()
	if main != null and main.get("hub") != null:
		main.hub.go("paint")


## The last part of a kit to be painted is on: say so, and OK takes the modules to the booth.
func _offer_painting(dt: float) -> void:
	if is_instance_valid(_paint_popup):
		if studio == null or studio.stage != "build" or not studio_modules_built():     # taken apart, or already moved
			_paint_popup.queue_free()
			_paint_popup = null
		return
	_offer_t -= dt
	if _offer_t > 0.0:
		return
	_offer_t = 0.3
	if studio == null or studio.stage != "build" or _ask != null or _hud == null or not _press.is_empty():
		return
	if main == null or main.get("hub") == null or main.hub.away() or not studio_modules_built():
		return
	_paint_popup = ColorRect.new()
	(_paint_popup as ColorRect).color = Color(0, 0, 0, 0.45)
	_paint_popup.set_anchors_preset(Control.PRESET_FULL_RECT)
	_hud.add_child(_paint_popup)
	var center := CenterContainer.new()
	center.set_anchors_preset(Control.PRESET_FULL_RECT)
	_paint_popup.add_child(center)
	var panel := PanelContainer.new()
	center.add_child(panel)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 12)
	panel.add_child(v)
	var t := Label.new()
	t.text = "All parts are assembled.\nTime to paint the pieces!"
	t.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	v.add_child(t)
	var ok := Button.new()
	ok.name = "PaintOk"
	ok.text = "OK"
	ok.custom_minimum_size = Vector2(210, 40)
	ok.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	ok.focus_mode = Control.FOCUS_NONE
	ok.pressed.connect(func():
		_paint_popup.queue_free()
		_paint_popup = null
		_offer_t = 1.0
		studio_transfer())
	v.add_child(ok)


## "Return to workbench": only once every module is painted. The modules come back separated on the mat.
func studio_return() -> bool:
	if studio == null or studio.stage != "paint" or not studio.all_finished():
		return false
	studio.stage = "final"
	_studio_apply()
	_studio_tray(false)
	_studio_layout()
	refresh_coach()
	save()
	return true


## Hide (or show again) every module of the tray. Hidden modules keep their place in the save.
func _studio_tray(away: bool) -> void:
	for o in _clusters():
		var po := o as PhysObj
		if away and not po.has_meta("studio_away"):
			po.set_meta("studio_away", [po.collision_layer, po.freeze])
			po.visible = false
			po.collision_layer = 0
			po.freeze = true
		elif not away and po.has_meta("studio_away"):
			var was: Array = po.get_meta("studio_away")
			po.remove_meta("studio_away")
			po.visible = true
			po.collision_layer = was[0]
			po.freeze = was[1]
			po.rest()


## Lay the returned modules out in neat rows on the mat, clear of one another and of whatever already lies there (manual,
## runners). Rows start at the far edge, which is where the box stands, and come towards the player.
func _studio_layout() -> void:
	var list: Array = _clusters().filter(func(o): return not o.has_meta("stowed") and not o.has_meta("binned"))
	var obstacles: Array = []
	for uid in _objs:
		var o := _objs[uid] as PhysObj
		if o.kind == "part" or not o.visible or o.has_meta("stowed") or o.has_meta("binned") or uid == "box" or uid == "nippers":
			continue
		var bb := _bounds_of(o)
		if bb.size != Vector3.ZERO:
			var gb: AABB = (o.global_transform * bb).grow(0.4)
			obstacles.append(AABB(Vector3(gb.position.x, 0.0, gb.position.z), Vector3(gb.size.x, 4.0, gb.size.z)))
	var sized: Array = []
	for o in list:
		sized.append([o, (o as PhysObj).global_transform * _bounds_of(o)])
	sized.sort_custom(func(a, c): return (a[1] as AABB).size.x * (a[1] as AABB).size.z > (c[1] as AABB).size.x * (c[1] as AABB).size.z)
	var gap := 2.6
	var x0 := MAT.position.x + 1.5
	var x := x0
	var z := MAT.end.y - 1.5                          # far edge of the row being filled (rows go towards the player)
	var row_d := 0.0
	var placed: Array = []
	for e in sized:
		var o := e[0] as PhysObj
		var b := e[1] as AABB
		var spot := Vector3.ZERO
		var found := false
		var guard := 0
		while not found and guard < 400:
			guard += 1
			if x + b.size.x > MAT.end.x - 1.5:
				x = x0
				z -= row_d + gap
				row_d = 0.0
			var cell := AABB(Vector3(x, 0.0, z - b.size.z), Vector3(b.size.x, 4.0, b.size.z))
			var hit := false
			for ob in obstacles + placed:
				if cell.intersects(ob):
					hit = true
					break
			if hit:
				x += 1.0
				continue
			spot = Vector3(x + b.size.x * 0.5, 0.0, z - b.size.z * 0.5)
			found = true
		var goal := o.global_position + Vector3(spot.x - b.get_center().x, 0.0, spot.z - b.get_center().z)
		goal.y = o.global_position.y - b.position.y + FLOOR_Y + 0.15
		o.global_position = goal
		o.rest()
		placed.append(AABB(Vector3(spot.x - b.size.x * 0.5, 0.0, spot.z - b.size.z * 0.5), Vector3(b.size.x, 4.0, b.size.z)).grow(0.3))
		x += b.size.x + gap
		row_d = maxf(row_d, b.size.z)


# ------------------------------------------------------------------ finish choice (asked once per kit)

func ask_finish(hud: Control) -> void:
	_ask = ColorRect.new()
	(_ask as ColorRect).color = Color(0, 0, 0, 0.45)
	_ask.set_anchors_preset(Control.PRESET_FULL_RECT)
	hud.add_child(_ask)
	var center := CenterContainer.new()
	center.set_anchors_preset(Control.PRESET_FULL_RECT)
	_ask.add_child(center)
	var panel := PanelContainer.new()
	center.add_child(panel)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 12)
	panel.add_child(v)
	var t := Label.new()
	t.text = "%s - how do you want this kit?\nPre-painted: final colours. Unpainted: one colour per runner, airbrush after the build." % def["title"]
	v.add_child(t)
	var row := HBoxContainer.new()
	v.add_child(row)
	for pair in [["Pre-painted", "prepainted"], ["Unpainted (I will paint it)", "unpainted"]]:
		var b := Button.new()
		b.text = pair[0]
		b.custom_minimum_size = Vector2(210, 40)
		b.focus_mode = Control.FOCUS_NONE
		b.pressed.connect(choose_finish.bind(pair[1]))
		row.add_child(b)


func choose_finish(value: String) -> void:
	_apply_finish(value)
	if value == "unpainted":
		_begin_studio()
	if _ask != null:
		_ask.queue_free()
		_ask = null
	refresh_coach()
	save()


func _apply_finish(value: String) -> void:
	finish = value
	kit.set_finish(value == "prepainted")
	box.refresh_proxy_materials(kit)


# ------------------------------------------------------------------ save / restore

func _changed() -> void:
	refresh_coach()
	if not _loading and _save_timer != null and _save_timer.is_inside_tree():
		_save_timer.start()


func _xf(o: Node3D) -> Array:
	return Kit._xf_to(o.global_transform)


func export_state() -> Dictionary:
	var d := {"v": 3, "kit_scale": KIT_SCALE, "kit_id": def["id"], "finish": finish, "lid_on": lid_on, "nested": lid_nested, "parked": box_parked, "lid_yaw": box.lid_yaw, "time": _build_time, "q": quality, "stream": (stream.export_state() if stream != null else {}), "offline_pay": _offline_pay, "celebrated": _celebrated, "manual_out": manual_out, "done": done,
		"page": manual.index, "book_open": manual.visible or (booklet != null and booklet.is_open()), "bk_page": (booklet.page if booklet != null else 1), "bk_step": _bk_step if not (booklet != null and booklet.is_open()) else _booklet_step(), "objs": {}, "bags": box.export_state(), "gates": {}, "runners": {}, "clusters": []}
	if studio != null:
		d["studio"] = studio.export_state()
	if not wrap_state.is_empty():
		d["wrap"] = wrap_state
	d["stowed"] = _objs.keys().filter(func(u): return (_objs[u] as PhysObj).has_meta("stowed"))
	d["stored"] = _objs.keys().filter(func(u): return (_objs[u] as PhysObj).has_meta("stored"))
	d["binned"] = _objs.keys().filter(func(u): return (_objs[u] as PhysObj).has_meta("binned"))
	for uid in _objs:
		var o := _objs[uid] as PhysObj
		if o.kind == "part" or o.kind == "busy":
			if o.has_meta("members"):
				var c: Vector3 = o.get_meta("c")
				d["clusters"].append({"m": (o.get_meta("members") as Dictionary).keys(), "c": [c.x, c.y, c.z], "xf": Kit._xf_to(focus_build.saved_xf(o)), "boxed": o.has_meta("stowed")})
		elif o.kind == "runner":
			d["runners"][o.get_meta("rn")] = Kit._xf_to(_parked(o)) if o == _station else _xf(o)
		else:
			d["objs"][uid] = Kit._xf_to(_nip_home) if uid == "nippers" and mode == "cut" else _xf(o)
	for k in kit.parts:
		var g: Array = []
		if kit.cut[k]:
			g = [true]
		else:
			for rec in kit._gates.get(k, []):
				g.append(bool(rec["cut"]))
		d["gates"][k] = g
	var ks := kit.export_state()
	d["paint"] = ks["paint"]
	d["stickers"] = ks["stickers"]
	return d


func save() -> void:
	if _loading or kit == null or finish == "" or not is_inside_tree():
		return
	SafeSave.write(save_path(), export_state())


func _place(o: PhysObj, a: Array) -> void:
	var xf := Kit._xf_from(a)
	xf.origin.x = clampf(xf.origin.x, -HALF_X + 1.0, HALF_X - 1.0)      # saves from the wider bench
	xf.origin.z = clampf(xf.origin.z, -HALF_Z + 1.0, HALF_Z - 1.0)
	o.global_transform = xf
	o.rest()


## A bench saved at another kit scale. Bench units changed size, so loose things keep their place on the desk (positions
## scale), the box, tray and nippers move to their new spots if they were still on the old ones, and whatever is in the box
## or tray goes with it. Heights and the insides of assemblies are untouched.
func _migrate_layout(d: Dictionary) -> void:
	var f := float(d.get("kit_scale", 1.0)) / KIT_SCALE
	var objs: Dictionary = d.get("objs", {})
	var inside: Array = (d.get("stored", []) as Array) + (d.get("stowed", []) as Array)
	var box_move := Transform3D.IDENTITY
	var box_was := Vector3.INF
	if objs.has("box"):
		var old := Kit._xf_from(objs["box"])
		box_was = old.origin
		var now := old
		if absf(old.origin.x) < 1.5 and old.origin.z > 8.0:
			now = _box_home()
		else:
			now.origin = Vector3(old.origin.x * f, old.origin.y, old.origin.z * f)
		box_move = now * old.affine_inverse()
	var tray_was := Vector2.INF
	var tray_by := Vector2.ZERO
	if objs.has("tray"):
		tray_was = Vector2(objs["tray"][0], objs["tray"][2])
		var home := tray_was.distance_to(Vector2(-33, 8)) < 1.5 or tray_was.distance_to(Vector2(-49, 9)) < 1.5
		tray_by = (TRAY_HOME if home else tray_was * f) - tray_was
	var move := func(a: Array, uid: String, with_box: bool) -> void:
		if uid == "box" or with_box or (uid != "tray" and uid in inside):
			var xf := box_move * Kit._xf_from(a)
			var q := xf.basis.get_rotation_quaternion()
			var v := [xf.origin.x, xf.origin.y, xf.origin.z, q.x, q.y, q.z, q.w]
			for i in 7:
				a[i] = v[i]
			return
		var at := Vector2(a[0], a[2])
		var to := at * f
		if uid == "tray" or (absf(at.x - tray_was.x) < TRAY.x / 2.0 and absf(at.y - tray_was.y) < TRAY.z / 2.0):
			to = at + tray_by
		elif uid == "nippers" and (at.distance_to(Vector2(-28, -9)) < 1.5 or at.distance_to(Vector2(-47, -13)) < 1.5):
			to = Vector2(NIPPER_HOME.x, NIPPER_HOME.z)
		a[0] = to.x
		a[2] = to.y
	for uid in objs:
		move.call(objs[uid], uid, false)
	for rn in d.get("runners", {}):
		move.call(d["runners"][rn], "r:" + String(rn), false)
	for c in d.get("clusters", []):
		move.call(c["xf"], "", bool(c.get("boxed", false)))


## Where the box stands on a fresh bench: behind the mat if it is shallow enough, otherwise beside it (screen left), turned
## lengthwise when that is needed to stay on the desk.
func _box_home() -> Transform3D:
	var z := MAT.end.y + 0.3 + box.box_d / 2.0
	if z + box.box_d / 2.0 <= HALF_Z:
		return Transform3D(Basis.IDENTITY, Vector3(0, FLOOR_Y, z))
	var turned := box.box_w > HALF_X - MAT.end.x - 0.5
	var across := box.box_d if turned else box.box_w
	var deep := box.box_w if turned else box.box_d
	var x := minf(MAT.end.x + 0.5 + across / 2.0, HALF_X - across / 2.0)
	z = HALF_Z - deep / 2.0          # at the back, where the view is widest
	return Transform3D(Basis(Vector3.UP, PI / 2.0 if turned else 0.0), Vector3(x, FLOOR_Y, z))


## Wrap the box if it is new: no earlier save of this build and not opened before, or unwrapping was interrupted.
func wrap_new_box(had_save: bool, opened: bool) -> void:
	if not Unwrap.enabled or not lid_on:
		return
	if not wrap_state.is_empty():
		if int(wrap_state.get("stage", 0)) < Unwrap.Seal.DONE:
			unwrap = Unwrap.attach(self, wrap_state)
	elif not had_save and not opened:
		unwrap = Unwrap.attach(self, {})
	if unwrap != null:
		refresh_coach()


func load_save() -> bool:
	if not save_exists(def["id"]):
		return false
	var d := SafeSave.read(save_path())
	if d.get("kit_id", "") != def["id"]:
		return false
	_loading = true
	if String(d.get("finish", "")) != "":
		_apply_finish(d["finish"])
		if d.has("studio") and String(d["finish"]) == "unpainted":
			studio = PaintStudio.create(self)
			if studio.data != null:
				studio.import_state(d["studio"])
				_studio_apply()
			else:
				studio = null
	if int(d.get("v", 1)) < 3:           # a bench from before the physical workbench: keep the finish, start it fresh
		_loading = false
		return false
	wrap_state = d.get("wrap", {})
	var objs: Dictionary = d.get("objs", {})
	if not is_equal_approx(float(d.get("kit_scale", 1.0)), KIT_SCALE):
		_migrate_layout(d)
	box.lid_yaw = float(d.get("lid_yaw", 0.0))
	box._lid.rotation.y = box.lid_yaw
	if objs.has("box"):
		_place(_objs["box"], objs["box"])
	if not d.get("lid_on", true):
		var lid := take_lid()
		if objs.has("lid"):
			_place(lid, objs["lid"])
		if d.get("nested", false):
			lid_nested = false
			get_tree().create_timer(0.8).timeout.connect(toggle_nest)
	if d.get("parked", false) and d.get("lid_on", true):
		get_tree().create_timer(1.5).timeout.connect(func(): if not box_parked: toggle_park_box())
	if d.get("manual_out", false):
		var man := take_manual()
		if objs.has("manual"):
			_place(man, objs["manual"])
	_restore_bags(d.get("bags", {}), objs)
	if objs.has("nippers"):
		_place(_objs["nippers"], objs["nippers"])
	var gates: Dictionary = d.get("gates", {})
	for k in gates:
		if not kit.parts.has(k):
			continue
		var g: Array = gates[k]
		var all: bool = not g.is_empty() and not g.has(false)
		var recs: Array = kit._gates.get(k, [])
		for gi in recs.size():
			if not recs[gi]["cut"] and (all or (gi < g.size() and g[gi])):
				kit._cut_gate_visual(recs[gi])
		if all:
			kit.cut[k] = true
			kit._free_gates(k)
	quality = d.get("q", {})                     # older saves have none: every gate counts as an ordinary cut
	for qk in quality:
		_refresh_quality(qk)
	for rn in d.get("runners", {}):
		if kit.runner_nodes.has(rn):
			var r := _make_runner(rn)
			_place(r, d["runners"][rn])
	var n := 0
	for c in d.get("clusters", []):
		var live: Array = (c["m"] as Array).filter(func(k): return kit.parts.has(k))     # parts merged since the save are gone
		if live.is_empty():
			continue
		var o := _make_cluster("s%d" % n, Vector3(c["c"][0], c["c"][1], c["c"][2]), Kit._xf_from(c["xf"]))
		n += 1
		for k in live:
			_add_member(o, k)
		if c.get("boxed", false):
			o.set_meta("boxed", true)
	_build_time = float(d.get("time", 0.0))
	_offline_pay = int(d.get("offline_pay", 0))
	if stream != null and (d.get("stream", {}) as Dictionary).size() > 0 and not stream.is_live():
		_stream_context()
		stream.import_state(d["stream"])
	_celebrated = bool(d.get("celebrated", false))
	var bxf := (_objs["box"] as PhysObj).global_transform.affine_inverse()
	for uid in d.get("stored", []):
		if _objs.has(uid):
			var p := _objs[uid] as PhysObj
			_mark_stored(p, bxf * p.global_transform)
			if lid_on:
				p.visible = false
				p.collision_layer = 0
	for uid in d.get("binned", []):
		if _objs.has(uid):
			_bin_it(_objs[uid])
	if lid_on:
		var inv := (_objs["box"] as PhysObj).global_transform.affine_inverse()
		for uid in _objs:
			var p := _objs[uid] as PhysObj
			if p.has_meta("boxed") or ((d.get("stowed", []) as Array).has(uid) and uid != "tray"):
				_stow(p, inv * p.global_transform)
				p.visible = false
	manual.index = clampi(int(d.get("page", 0)), 0, manual.pages.size() - 1)
	if studio != null and studio.stage == "paint":
		_studio_tray(true)
	_progress()
	if booklet != null and booklet.usable():
		booklet.page = maxi(1, int(d.get("bk_page", 1)))
		_bk_step = int(d.get("bk_step", -1))
	if d.get("book_open", false) and manual_out:
		_open_book()
	if d.get("done", false):
		done = true
		_celebrated = bool(d.get("celebrated", false)) or not bool((d.get("paint", {}) as Dictionary).get("enabled", false))
		_display_btn.visible = false
		kit.finish_assembly()
	kit.import_state({"paint": d.get("paint", {}), "stickers": d.get("stickers", {})})
	_loading = false
	refresh_coach()
	return true


func _restore_bags(s: Dictionary, objs: Dictionary) -> void:
	var states: Array = s.get("bags", [])
	for i in mini(states.size(), box.bag_state.size()):
		var uid := "bag%d" % i
		var pack := box.pack(i)
		pack.side = int((s.get("side", []) as Array)[i])
		pack.tear = float((s.get("tear", []) as Array)[i])
		box.bag_state[i] = states[i]
		for j in (s.get("out", []) as Array)[i]:
			(box.bag_out[i] as Array).append(int(j))
			box.runner_proxy(i, int(j)).visible = false
		if states[i] == "open" or states[i] == "gone":
			pack.tear = 1.0
			pack.emptied = 1.0
		pack.refresh()
		if objs.has(uid):
			var o := take_bag(i)
			_place(o, objs[uid])
			box.bag_state[i] = states[i]


# ------------------------------------------------------------------ HobbyLive hooks (rewards only for real, new actions)

func _cut_id(key: String, gi: int) -> String:
	return "%s#%d" % [key, gi]


func _stream_cut(key: String, gi: int, result: String, live: bool) -> void:
	var recs: Array = quality.get(key, [])
	if not recs.is_empty():
		(recs.back() as Dictionary)["gi"] = gi          # the record remembers which gate it was, for the reward id
	if stream == null or not live:                      # automatic cuts (old paths) earn nothing
		return
	stream.on_cut(_cut_id(key, gi), result)


func _stream_fix(key: String, rec_i: int) -> void:
	if stream == null:
		return
	var r: Dictionary = quality[key][rec_i]
	var res := String(r.get("r", ""))
	var fixed := (res == "rough" and int(r.get("n", 0)) == 0) or ((res == "close" or res == "damage") and int(r.get("s", 0)) >= 2)
	if fixed:
		stream.on_correct(_cut_id(key, int(r.get("gi", rec_i))))


func _stream_join(joint: Dictionary) -> void:
	if stream == null:
		return
	stream.on_join("%s|%s" % [joint["a"], joint["b"]])
	var steps := kit.steps()
	for i in steps.size():
		if step_done(i) and i < steps.size() - 1:
			stream.on_step(str(i), String(steps[i].name))


## Everything already finished when the stream starts: never paid retroactively.
func _stream_seed_ids() -> Array:
	var ids := []
	for k in quality:
		var recs: Array = quality[k]
		for i in recs.size():
			var gi := int((recs[i] as Dictionary).get("gi", i))
			ids.append("cut:" + _cut_id(k, gi))
			ids.append("fix:" + _cut_id(k, gi))
	for j in asm.joints:
		for o in _clusters():
			var m: Dictionary = o.get_meta("members")
			if m.has(j["a"]) and m.has(j["b"]):
				ids.append("join:%s|%s" % [j["a"], j["b"]])
	for i in kit.steps().size():
		if step_done(i):
			ids.append("step:%d" % i)
	return ids


func stream_start() -> void:
	if stream == null or done:
		return
	var kit_id := String(def["id"])
	var built := 0
	for m in main.col.models:
		if String((m as Dictionary).get("kit", "")) == kit_id:
			built += 1
	_stream_context()
	stream.start(kit_id, kit.total(), kit.steps().size(), built, _stream_seed_ids())
	_changed()


## What the audience may truthfully talk about: this kit, and what the player has really done before.
func _stream_context() -> void:
	if stream == null:
		return
	var kit_id := String(def["id"])
	var built := {}
	for m in main.col.models:
		built[String((m as Dictionary).get("kit", ""))] = true
	var flags := ["repeat" if built.has(kit_id) else "newkit"]
	var v := {"kit": String(def["title"])}
	var others := built.keys().filter(func(k): return k != kit_id and KitDefs.IDS.has(k))
	if not others.is_empty():
		flags.append("built_other")
		v["other"] = String(KitDefs.get_def(others.pick_random())["title"])
	var unbuilt := KitDefs.IDS.filter(func(k): return k != kit_id and not built.has(k))
	if not unbuilt.is_empty():
		v["want"] = String(KitDefs.get_def(unbuilt.pick_random())["title"])
	if finish == "unpainted":
		flags.append("unpainted")
	if kit.total() > 44:
		flags.append("hard")
	if int(main.economy.stream_meta.get("streams", 0)) >= 2:
		flags.append("veteran")
	stream.talk.context(flags, v)


func _stream_finish() -> void:
	if stream == null:
		return
	if stream.is_live():
		var q := quality_summary()
		stream.on_complete(float(q["score"]), String(q["rating"]), q, int(_build_time))
		save()                              # "paid" reaches the disk before the money does
		main.economy.save()
	elif _offline_pay == 0 and not (stream.s.has("result") and String(stream.s.get("kit", "")) == String(def["id"])):
		var q2 := quality_summary()
		var built := 0
		for m in main.col.models:
			if String((m as Dictionary).get("kit", "")) == String(def["id"]):
				built += 1
		_offline_pay = 0 if Profile.sandbox() else StreamManager.offline_payout(String(def["id"]), float(q2["score"]), built)
		save()                              # recorded as paid first: a crash here can lose the payment, never repeat it
		if not Profile.sandbox():
			main.economy.money += _offline_pay
		main.economy.save()


## What the completion card shows about the stream ({} when there was none).
func stream_summary() -> Dictionary:
	if stream != null and String(stream.s.get("kit", "")) == String(def["id"]) and stream.s.has("result"):
		return stream.s["result"]
	if _offline_pay > 0:
		return {"offline": _offline_pay}
	return {}
