class_name Workbench
extends Node
## Physical Workbench V2: one bench, every object loose. Box -> cover, booklet, bags -> torn bags -> runners -> gate cuts ->
## loose parts that plug into each other wherever they lie. Nothing is step-gated; the booklet only advises.
## Kit keeps the part/gate/paint data; BoxScene + BagHandling keep the packaging; this owns input, objects and the save.

const FLOOR_Y := 0.07
const HALF_X := 52.0                    # the whole desk; the cutting mat is only the middle of it
const HALF_Z := 34.0
const MAT := Rect2(-20.0, -15.0, 40.0, 28.0)
const BOOK := Vector2(18.0, 9.8)        # the open booklet
const BOOK_PX := Vector2i(1140, 620)
const TRAY := Vector3(14.0, 1.2, 10.0)  # organizer: width, wall height, depth
const HOME_TARGET := Vector3(0, 0, 1)
const HOME := [49.0, PI, 1.1]          # distance, yaw, pitch
const TIP := Vector3(0, 0, 2.5)        # nipper cutting point, from the body centre

var main: Node3D
var kit: Kit
var rig: OrbitCamera
var def: Dictionary
var box: BoxScene
var handling: BagHandling
var manual: Manual
var diagram: Diagram
var asm: Assembly
var sounds: WbSounds
var finish := ""
var view := "package"                   # BagHandling only tears in the close-up state; here the bench is always that
var active_step := 0
var coach: Label
var lid_on := true
var manual_out := false
var done := false

var _objs: Dictionary = {}              # uid -> PhysObj
var _bar: Control
var _row: HBoxContainer
var _ask: Control
var _display_btn: Button
var _ghost_btn: Button
var _nippers: Nippers
var _cutting := false
var _press: Dictionary = {}             # {obj, at, normal}
var _held: PhysObj
var _hold_h := 2.0
var _hold_offset := Vector3.ZERO
var _hold_vel := Vector3.ZERO
var _turning := false
var _bag_mode := false
var _cand: Dictionary = {}              # best place the held part could plug into
var _ghosts := false
var _ghost_nodes: Array[MeshInstance3D] = []
var _orbit := false
var _pan := false
var _save_timer: Timer
var _loading := false
var _shadows: Dictionary = {}           # PhysObj -> [quad, footprint]
var _shadow_tex: ImageTexture
var _lost_t := 0.0
var _book_vp: SubViewport
var _spread: MeshInstance3D
var _view_before: Array = []             # camera before reading the booklet


func save_path() -> String:
	return "user://build_%s.json" % def["id"]


static func save_exists(id: String) -> bool:
	return FileAccess.file_exists("user://build_%s.json" % id)


func clear_save() -> void:
	_loading = true                     # nothing may write it back while the scene reloads
	if FileAccess.file_exists(save_path()):
		DirAccess.remove_absolute(ProjectSettings.globalize_path(save_path()))


func look_at_bag(_i: int) -> void:      # BagHandling hook: the bench has one camera
	pass


# ------------------------------------------------------------------ setup

func setup(m: Node3D, k: Kit, r: OrbitCamera, d: Dictionary, hud: Control) -> void:
	main = m
	kit = k
	rig = r
	def = d
	kit.physical = true
	kit.guided = false
	rig.enabled = false
	_build_bench_bodies()
	sounds = WbSounds.new()
	add_child(sounds)
	asm = Assembly.new(kit)
	var ref := kit.get_node_or_null("Reference") as Node3D
	if ref:
		ref.visible = false
	for key in kit.parts:
		var pb := (kit.parts[key] as Node).get_node_or_null("PickBody")
		if pb:
			pb.free()
		(kit.parts[key] as MeshInstance3D).material_overlay = null

	box = BoxScene.new()
	box.name = "KitBox"
	main.add_child(box)
	box.kit_id = KitDefs.selected
	box.build(def["title"], def.get("bags", []))
	box.set_art(kit, KitPlan.meta(def, kit.total()))
	box.fill_bags(kit)
	var body := _make("box", "box", 6.0, 0.02, 0.9, "cardboard")
	body.global_position = Vector3(34, FLOOR_Y, 8)
	box.reparent(body, false)
	box.transform = Transform3D.IDENTITY
	body.flat_only = true
	_box_shapes(body, true)
	body.set_held(false)

	var nb := _make("nippers", "nippers", 1.0, 0.05, 0.8, "runner")
	_nippers = Nippers.new()
	_nippers.position = TIP
	_nippers.scale = Vector3.ONE * 2.0
	nb.add_child(_nippers)
	nb.add_box(Vector3(0, 0, 0), Vector3(2.6, 0.6, 5.2))
	nb.global_position = Vector3(-28, 0.4, -9)
	nb.rotation.y = 0.5

	_make_tray()
	_print_mat()

	handling = BagHandling.new()
	add_child(handling)
	handling.setup(box, self)
	box.runner_taken.connect(_on_runner_taken)
	box.bag_changed.connect(func(): _changed())
	box.bag_opened.connect(func(_i): _changed())
	kit.part_cut.connect(_on_part_cut)
	kit.paint_changed.connect(_changed)

	diagram = Diagram.new(kit)
	add_child(diagram)
	_book_vp = SubViewport.new()
	_book_vp.size = BOOK_PX
	_book_vp.transparent_bg = true
	_book_vp.render_target_update_mode = SubViewport.UPDATE_DISABLED
	add_child(_book_vp)
	manual = Manual.new()
	manual.on_desk = true
	_book_vp.add_child(manual)
	manual.setup(kit, diagram, self)
	manual.closed.connect(_on_book_closed)
	manual.step_turned.connect(func(_i): _changed())
	manual.page_changed.connect(func(_i): _changed())
	_build_hud(hud)
	_save_timer = Timer.new()
	_save_timer.one_shot = true
	_save_timer.wait_time = 1.0
	_save_timer.timeout.connect(save)
	add_child(_save_timer)
	var every := Timer.new()            # things keep settling after the last click
	every.wait_time = 4.0
	every.autostart = true
	every.timeout.connect(save)
	add_child(every)
	_home(false)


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


## A soft blob under every object, on the mat.
func _shadow_for(o: PhysObj) -> Array:
	if _shadow_tex == null:
		var img := Image.create(32, 32, false, Image.FORMAT_RGBA8)
		for y in 32:
			for x in 32:
				var e := Vector2((x - 15.5) / 16.0, (y - 15.5) / 16.0).length()
				img.set_pixel(x, y, Color(0, 0, 0, clampf((1.0 - e) * 1.6, 0.0, 1.0) * 0.42))
		_shadow_tex = ImageTexture.create_from_image(img)
	var q := MeshInstance3D.new()
	var m := QuadMesh.new()
	m.orientation = PlaneMesh.FACE_Y
	q.mesh = m
	var mat := StandardMaterial3D.new()
	mat.albedo_texture = _shadow_tex
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	q.material_override = mat
	q.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	main.add_child(q)
	return [q, Vector3.ZERO, -1]


func _update_shadows() -> void:
	for o in _shadows.keys():
		if not is_instance_valid(o) or o.is_queued_for_deletion():
			(_shadows[o][0] as Node).queue_free()
			_shadows.erase(o)
	for o in _objs.values():
		if not _shadows.has(o):
			_shadows[o] = _shadow_for(o)
		var rec: Array = _shadows[o]
		var q := rec[0] as MeshInstance3D
		var p := o as PhysObj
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
		var size: Vector3 = rec[1]
		var bas := p.global_basis
		var w := absf(bas.x.x) * size.x + absf(bas.y.x) * size.y + absf(bas.z.x) * size.z
		var d := absf(bas.x.z) * size.x + absf(bas.y.z) * size.y + absf(bas.z.z) * size.z
		var lift := clampf(p.global_position.y * 0.05, 0.0, 0.5)
		q.visible = p.visible and not p.has_meta("stowed")
		q.global_position = Vector3(p.global_position.x, FLOOR_Y + 0.006, p.global_position.z)
		q.scale = Vector3(w * (1.2 + lift), 1.0, d * (1.2 + lift))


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
	if closed:
		o.add_box(Vector3(0, box.box_h / 2.0 + 0.2, 0), Vector3(w + 0.3, box.box_h + 0.4, d + 0.6))
		o.mass = 6.0
		return
	o.add_box(Vector3(0, 0.15, 0), Vector3(w, 0.3, d))
	var wall := 1.9 * box.box_h / BoxScene.BOX_H
	for s in [-1.0, 1.0]:
		o.add_box(Vector3(0, wall / 2.0, s * (d / 2.0 - 0.15)), Vector3(w, wall, 0.3))
		o.add_box(Vector3(s * (w / 2.0 - 0.15), wall / 2.0, 0), Vector3(0.3, wall, d))
	o.mass = 3.0


## While a script moves a body it collides with nothing (but can still be clicked).
func _ghost_through(o: PhysObj, on: bool) -> void:
	o.collision_mask = 0 if on else PhysObj.LAYER_OBJ | PhysObj.LAYER_FLOOR
	o.collision_layer = 0 if on else PhysObj.LAYER_OBJ


# ------------------------------------------------------------------ box, cover, booklet, bags

## Things lying in a container travel with it; under the box cover they are also hidden.
func _stow_contents(hide: bool, holder := "box") -> void:
	var c := _objs[holder] as PhysObj
	var inv := c.global_transform.affine_inverse()
	var top := box.box_h + 0.5 if holder == "box" else TRAY.y + 3.0
	for o in _objs.values():
		var p := o as PhysObj
		if p == c or p.kind == "lid" or p == _held or p.has_meta("stowed"):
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
		if p.has_meta("stowed"):
			p.remove_meta("stowed")
			p.collision_layer = PhysObj.LAYER_OBJ
			p.collision_mask = PhysObj.LAYER_OBJ | PhysObj.LAYER_FLOOR
			p.visible = true
			p.freeze = false
			p.sleeping = false
			p.hush()


## The art cover comes off the box as its own object.
func take_lid() -> PhysObj:
	var bx := _objs["box"] as PhysObj
	var lid := _make("lid", "lid", 1.2, 0.02, 0.8, "cardboard")
	lid.flat_only = true
	lid.global_transform = bx.global_transform * Transform3D(Basis.IDENTITY, Vector3(0, box.box_h + 1.0, 0))     # clear of the tray walls
	box._lid.reparent(lid, false)
	box._lid.transform = Transform3D(Basis.IDENTITY, Vector3(0, -box.box_h / 2.0 - 0.2, 0))
	box._set_clickable(box._lid, false)
	var w := box.box_w + 0.3
	var d := box.box_d + 0.6
	lid.add_box(Vector3(0, box.box_h / 2.0 + 0.05, 0), Vector3(w, 0.3, d))
	for s in [-1.0, 1.0]:
		lid.add_box(Vector3(0, 0, s * (d / 2.0 - 0.1)), Vector3(w, box.box_h, 0.2))
		lid.add_box(Vector3(s * (w / 2.0 - 0.1), 0, 0), Vector3(0.2, box.box_h, d - 0.6))
	lid_on = false
	box.lid_open = true
	_box_shapes(bx, false)
	_unstow_all()
	sounds.play("cardboard")
	_changed()
	return lid


## The cover dropped squarely back over the box goes on again.
func _try_close(lid: PhysObj) -> bool:
	var bx := _objs["box"] as PhysObj
	var flat := Vector2(lid.global_position.x - bx.global_position.x, lid.global_position.z - bx.global_position.z)
	if flat.length() > 4.0 or absf(sin(lid.global_rotation.y - bx.global_rotation.y)) > 0.45:
		return false
	box._lid.reparent(box, false)
	box._lid.transform = Transform3D.IDENTITY
	box._set_clickable(box._lid, true)
	_drop_obj(lid)
	_stow_contents(true)
	lid_on = true
	box.lid_open = false
	_box_shapes(bx, true)
	sounds.play("cardboard")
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
	o.global_position = Vector3(-33, FLOOR_Y, 8)


## Faint printed areas on the cutting mat. Suggestions only: nothing reads them back.
func _print_mat() -> void:
	var ink := StandardMaterial3D.new()
	ink.albedo_color = Color(0.92, 0.95, 0.85, 0.6)
	ink.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	ink.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	# screen left is +x
	for area in [["PREPARED PARTS", Rect2(-19, -1, 13, 13)], ["CUTTING", Rect2(-9, -14, 18, 11)], ["ASSEMBLY", Rect2(-4, -1, 23, 13)]]:
		var r: Rect2 = area[1]
		var c := r.get_center()
		for line in [[Vector2(c.x, r.position.y), Vector2(r.size.x, 0.12)], [Vector2(c.x, r.end.y), Vector2(r.size.x, 0.12)],
				[Vector2(r.position.x, c.y), Vector2(0.12, r.size.y)], [Vector2(r.end.x, c.y), Vector2(0.12, r.size.y)]]:
			var mi := MeshInstance3D.new()
			var q := PlaneMesh.new()
			q.size = line[1]
			mi.mesh = q
			mi.material_override = ink
			mi.position = Vector3((line[0] as Vector2).x, 0.056, (line[0] as Vector2).y)
			main.add_child(mi)
		var t := Label3D.new()
		t.text = area[0]
		t.font_size = 48
		t.pixel_size = 0.016
		t.outline_size = 0
		t.modulate = ink.albedo_color
		t.shaded = false
		t.position = Vector3(c.x, 0.06, r.position.y + 0.7)
		t.rotation_degrees = Vector3(-90, 180, 0)
		main.add_child(t)


# ------------------------------------------------------------------ containers (the open box and the tray)

## [half width, half depth, wall top] in the container's own frame.
func _inside_size(c: PhysObj) -> Vector3:
	if c.kind == "tray":
		return Vector3(TRAY.x / 2.0, TRAY.y + 0.1, TRAY.z / 2.0)
	return Vector3(box.box_w / 2.0, 1.9 * box.box_h / BoxScene.BOX_H, box.box_d / 2.0)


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
	var bag := box.bag_node(i)
	var out := bag.global_basis.z.normalized()
	var reach := box.bag_half(i) * 2.0 + 3.0 + 2.0 * (box.bag_out[i] as Array).size()      # clear of the box
	var goal := Transform3D(start.basis, bag.global_position + out * reach + Vector3(0, 3.0, 0))
	goal.origin.x = clampf(goal.origin.x, -HALF_X + 6, HALF_X - 6)
	goal.origin.z = clampf(goal.origin.z, -HALF_Z + 6, HALF_Z - 6)
	proxy.visible = false
	o.set_held(true)
	_ghost_through(o, true)
	o.global_transform = start
	var tw := create_tween().set_parallel(true)
	tw.tween_property(o, "global_transform", goal, 0.45).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	tw.chain().tween_callback(func():
		_ghost_through(o, false)
		o.set_held(false))
	sounds.play("runner", -6.0, 0.9)
	_changed()


# ------------------------------------------------------------------ cutting

func _cut(gate: Dictionary) -> void:
	var key: String = gate["part"]
	var rn := kit.runner_of_part(key)
	var rec: Dictionary = (kit._gates[key] as Array)[gate["idx"]]
	var half = rec.get("part")
	if rec["cut"] or half == null or not is_instance_valid(half):
		return
	_cutting = true
	var runner := _objs["r:" + rn] as PhysObj
	runner.set_held(true)               # steady it while the blades close
	runner.collision_layer = PhysObj.LAYER_OBJ
	var at: Vector3 = (half as Node3D).global_position
	var axis: Vector3 = (half as Node3D).global_basis.y.normalized()
	var cam_fwd := -rig.camera.global_basis.z
	var z := Vector3(cam_fwd.x, 0, cam_fwd.z).normalized() * 0.6 + Vector3.DOWN * 0.8
	z = (z - axis * z.dot(axis)).normalized()
	var x := axis.cross(z).normalized()
	var want := Basis(x, z.cross(x), z)
	var goal := Transform3D(want, at - want * TIP)
	var nb := _objs["nippers"] as PhysObj
	var home := nb.global_transform
	nb.set_held(true)
	_ghost_through(nb, true)
	_nippers.opening = 1.0
	var tw := create_tween()
	tw.tween_property(nb, "global_transform", goal, 0.18).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	tw.tween_callback(sounds.play.bind("jaw", -8.0))
	tw.tween_property(_nippers, "opening", 0.0, 0.09).set_ease(Tween.EASE_IN)
	tw.tween_callback(func():
		sounds.play("snip", -3.0)
		kit.clip_gate(key, gate["idx"])
		runner.set_held(false)
		runner.apply_central_impulse(Vector3(0, 0.6, 0) * runner.mass)
		_changed())
	tw.tween_interval(0.07)
	tw.tween_property(_nippers, "opening", 1.0, 0.08)
	tw.tween_property(nb, "global_transform", home, 0.22).set_trans(Tween.TRANS_CUBIC)
	tw.tween_callback(func():
		_ghost_through(nb, false)
		nb.set_held(false)
		_cutting = false)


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
	if runner:
		o.add_collision_exception_with(runner)
	o.linear_velocity = Vector3(randf_range(-0.8, 0.8), randf_range(1.0, 1.8), randf_range(-0.8, 0.8))
	o.angular_velocity = Vector3(randf_range(-3, 3), randf_range(-3, 3), randf_range(-3, 3))
	o.hush(0.1)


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
	o.add_hull(mi.mesh, mi.transform)
	var s := mi.get_aabb().size
	var members: Dictionary = o.get_meta("members")
	var w := clampf(s.x * s.y * s.z * 0.25, 0.06, 3.0)
	o.mass = clampf(w if members.is_empty() else o.mass + w, 0.06, 8.0)
	members[key] = true
	var heavy := o.mass > 0.7
	o.sound = "thud" if heavy else "tick"
	o.physics_material_override.bounce = 0.04 if heavy else 0.18


## Assembly frame of a cluster: every member sits at frame * targets[member].
func _frame(o: PhysObj) -> Transform3D:
	return o.global_transform * Transform3D(Basis.IDENTITY, -(o.get_meta("c") as Vector3))


func _body_from_frame(o: PhysObj, f: Transform3D) -> Transform3D:
	return f * Transform3D(Basis.IDENTITY, o.get_meta("c"))


func _clusters() -> Array:
	return _objs.values().filter(func(o): return (o as PhysObj).kind == "part")


func _find_candidate(held: PhysObj) -> Dictionary:
	var best := {}
	var fh := _frame(held)
	var mine: Dictionary = held.get_meta("members")
	for o in _clusters():
		if o == held:
			continue
		var fo := _frame(o)
		var links := asm.between(mine, o.get_meta("members"))
		if links.is_empty():
			continue
		var ang := rad_to_deg((fh.basis.orthonormalized() * fo.basis.orthonormalized().inverse()).get_rotation_quaternion().get_angle())
		for j in links:
			var a: Vector3 = fh * (j["point"] as Vector3)
			var b: Vector3 = fo * (j["point"] as Vector3)
			var d := a.distance_to(b)
			var sd := 1e6
			if not (rig.camera.is_position_behind(a) or rig.camera.is_position_behind(b)):
				sd = rig.camera.unproject_position(a).distance_to(rig.camera.unproject_position(b))
			if ang < 50.0 and (d < 1.8 or (sd < 60.0 and d < 7.0)):
				var score := d + ang * 0.02 + minf(sd, 200.0) * 0.01
				if best.is_empty() or score < best["score"]:
					best = {"other": o, "joint": j, "score": score}
	return best


## Outward insertion direction (assembly space) for the piece `mover` joining `base`.
func _out_dir(mover: PhysObj, base: PhysObj, joint: Dictionary) -> Vector3:
	var dir: Vector3 = joint["dir"]
	return dir if ((mover.get_meta("c") as Vector3) - (base.get_meta("c") as Vector3)).dot(dir) >= 0.0 else -dir


## Plug two clusters together: the smaller one travels along the insertion direction into the larger.
func merge(a: PhysObj, b: PhysObj, joint: Dictionary) -> void:
	var mover := a
	var base := b
	if (a.get_meta("members") as Dictionary).size() > (b.get_meta("members") as Dictionary).size():
		mover = b
		base = a
	mover.set_held(true)
	base.set_held(true)
	base.kind = "busy"
	mover.kind = "busy"
	var f := _frame(base)
	var pre := f
	pre.origin += f.basis * _out_dir(mover, base, joint) * 0.6
	var tw := create_tween()
	tw.tween_property(mover, "global_transform", _body_from_frame(mover, pre), 0.14).set_trans(Tween.TRANS_QUAD)
	tw.tween_property(mover, "global_transform", _body_from_frame(mover, f), 0.12).set_ease(Tween.EASE_IN)
	tw.tween_callback(func():
		var kind: String = joint["kind"]
		sounds.play(kind, -2.0)
		for key in (mover.get_meta("members") as Dictionary).keys():
			_add_member(base, key)
		_drop_obj(mover)
		base.kind = "part"
		base.hush()
		base.set_held(false)
		_progress()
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
		if members.size() == kit.parts.size():
			_display_btn.visible = true
			say("Every part is on the model - press Display model when you are ready")
	while active_step < kit.steps().size() and step_done(active_step):
		active_step += 1
	manual.refresh()


## Stand the finished model on the display spot, ready for paint, stickers and photos.
func display_model() -> void:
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
		(o as Node3D).visible = on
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

func _home(smooth := true) -> void:
	_view_before = []
	if smooth:
		rig.go(HOME_TARGET, HOME[0], HOME[1], HOME[2])
	else:
		rig.target = HOME_TARGET
		rig.distance = HOME[0]
		rig.yaw = HOME[1]
		rig.pitch = HOME[2]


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
		rig.go(o.global_position, reach, rig.yaw, 0.9)


# ------------------------------------------------------------------ input

func input(event: InputEvent) -> bool:
	if finish == "":
		return true
	var cam := rig.camera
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
				_turning = event.pressed and _held != null
				_orbit = event.pressed and _held == null
			MOUSE_BUTTON_MIDDLE:
				_pan = event.pressed
			MOUSE_BUTTON_WHEEL_UP, MOUSE_BUTTON_WHEEL_DOWN:
				if event.pressed:
					var up: bool = event.button_index == MOUSE_BUTTON_WHEEL_UP
					if _held != null:
						_hold_h = clampf(_hold_h + (0.6 if up else -0.6), 0.6, 16.0)
					else:
						rig.distance = clampf(rig.distance * (0.9 if up else 1.1), 6.0, 100.0)
		return true
	if event is InputEventMouseMotion:
		if _bag_mode:
			handling.handle(cam, event)
		elif _turning and _held != null:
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
		elif _held == null and not _press.is_empty() and event.position.distance_to(_press["at"]) > 5.0:
			if _press.get("gesture", "") == "" or not _bag_drag(event.position):
				_pick_up(_press["obj"])
			else:
				handling.handle(cam, event)
		elif _held == null and _press.is_empty():
			kit.hover_gate(_gate_at(event.position))
		return true
	if event is InputEventKey and event.pressed and not event.echo:
		match event.keycode:
			KEY_SPACE: _home()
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


func _ray(pos: Vector2) -> Dictionary:
	var from := rig.camera.project_ray_origin(pos)
	var q := PhysicsRayQueryParameters3D.create(from, from + rig.camera.project_ray_normal(pos) * 500.0)
	q.collision_mask = PhysObj.LAYER_OBJ | BoxScene.LAYER
	var hit := main.get_world_3d().direct_space_state.intersect_ray(q)
	if hit.is_empty() or Input.is_key_pressed(KEY_SHIFT):      # Shift: take the container, not what is in it
		return hit
	return _through_container(hit, pos)


func _left_down(event: InputEventMouseButton) -> void:
	_press = {}
	var gate := _gate_at(event.position)
	if not gate.is_empty():
		if not _cutting:
			_cut(gate)
		return
	var hit := _ray(event.position)
	if hit.is_empty():
		return
	var body := hit["collider"] as Node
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
	if o == null or o.kind == "busy" or (_cutting and (o.kind == "runner" or o.kind == "nippers")):
		return
	if event.double_click:
		_inspect(o)
		return
	if o.kind == "box" and lid_on and body.has_meta("act") == false:
		lid_grab = (hit["normal"] as Vector3).y > 0.6
	var gesture := _bag_gesture(o, hit["position"], event.shift_pressed) if o.kind == "bag" else ""
	_press = {"obj": o, "at": event.position, "lid": lid_grab, "gesture": gesture}
	if o.kind == "manual" and manual.visible:
		_press["page"] = hit["position"]


## A press that could tear the seal or slide a runner out. Which it is (or a plain move) is decided by the drag.
func _bag_gesture(o: PhysObj, point: Vector3, shift: bool) -> String:
	var i := int(o.uid.trim_prefix("bag"))
	var l := box.bag_node(i).to_local(point)
	var half := box.bag_half(i)
	if shift:
		return ""
	if box.bag_state[i] == "table" and l.z > half - 1.5:
		return "tear"
	if box.bag_state[i] == "torn" and absf(l.x) < box.bag_width(i) / 2.0 - 0.8 and l.z > -half + 0.8:
		return "slide"
	return ""


## True when the drag turned out to be a tear or a slide and BagHandling has taken it.
func _bag_drag(to: Vector2) -> bool:
	var o := _press["obj"] as PhysObj
	var gesture: String = _press["gesture"]
	var i := int(o.uid.trim_prefix("bag"))
	var node := box.bag_node(i)
	var y := node.global_position.y + box.bag_top(i)
	var d := node.global_basis.orthonormalized().inverse() * (_on_plane(to, y) - _on_plane(_press["at"], y))
	var means_it := absf(d.x) > absf(d.z) if gesture == "tear" else d.z > absf(d.x)
	if not means_it:
		return false
	o.set_held(true)
	handling.only = i
	var press := InputEventMouseButton.new()
	press.button_index = MOUSE_BUTTON_LEFT
	press.pressed = true
	press.position = _press["at"]
	handling.handle(rig.camera, press)
	handling.only = -1
	_bag_mode = handling.mode != ""
	if not _bag_mode:
		o.set_held(false)
	return _bag_mode


func _pick_up(o: PhysObj) -> void:
	if o.kind == "box" and _press.get("lid", false) and lid_on:
		o = take_lid()
	_press["obj"] = o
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
	_hold_h = clampf(o.global_position.y + 3.0, 3.0, 14.0)
	var at := _on_plane(_press["at"], _hold_h)
	_hold_offset = o.global_position - at
	_hold_offset.y = 0.0
	if o.kind == "bag":
		box.play_crinkle()
	else:
		sounds.play(o.sound, -14.0, 1.25)


func _on_plane(pos: Vector2, y: float) -> Vector3:
	var from := rig.camera.project_ray_origin(pos)
	var dir := rig.camera.project_ray_normal(pos)
	if dir.y > -0.02:
		return from + dir * 30.0
	return from + dir * ((y - from.y) / dir.y)


func _turn(rel: Vector2) -> void:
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
	if _bag_mode:
		_bag_mode = false
		var bag := _press["obj"] as PhysObj
		handling.handle(rig.camera, event)
		handling.mode = ""
		bag.set_held(false)
		_press = {}
		_changed()
		return
	var page := _press
	_press = {}
	_turning = false
	if _held == null:
		if page.has("page") and manual.visible:
			_click_page(page["page"])
		return
	var o := _held
	_held = null
	var cand := _cand
	_cand = {}
	if o.kind == "part" and not cand.is_empty() and is_instance_valid(cand["other"]) and (cand["other"] as PhysObj).kind == "part":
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
	_lift_clear(o)
	o.set_held(false)
	if o.kind == "tray" or (o.kind == "box" and not lid_on):
		_unstow_all.call_deferred()
	o.linear_velocity = _hold_vel.limit_length(6.0)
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


func _physics_process(dt: float) -> void:
	for o in _objs.values():
		var st := o as PhysObj
		if st.has_meta("stowed") and _objs.has(st.get_meta("holder")):
			st.global_transform = (_objs[st.get_meta("holder")] as PhysObj).global_transform * (st.get_meta("stowed") as Transform3D)
	if _held != null:
		var mouse := get_viewport().get_mouse_position()
		var goal := _on_plane(mouse, _hold_h) + _hold_offset
		goal.x = clampf(goal.x, -HALF_X + 1, HALF_X - 1)
		goal.z = clampf(goal.z, -HALF_Z + 1, HALF_Z - 1)
		var over := _container_under(goal, _held)
		if over != null:                  # clear the walls
			goal.y = maxf(goal.y, over.global_position.y + _inside_size(over).y + _depth_below(_held) + 0.3)
		var before := _held.global_position
		var next := before.lerp(goal, 1.0 - exp(-20.0 * dt))
		_cand = _find_candidate(_held) if _held.kind == "part" else {}
		if not _cand.is_empty():
			# gentle help: turn to match and settle just short of the socket, along the insertion direction
			var other: PhysObj = _cand["other"]
			var f := _frame(other)
			var seat := f
			seat.origin += f.basis * _out_dir(_held, other, _cand["joint"]) * 0.35
			var want := _body_from_frame(_held, seat)
			next = next.lerp(want.origin, 0.6)
			if not _turning:
				var q := _held.global_basis.orthonormalized().get_rotation_quaternion()
				_held.global_basis = Basis(q.slerp(f.basis.orthonormalized().get_rotation_quaternion(), 1.0 - exp(-7.0 * dt)))
		_held.global_position = next
		_hold_vel = (next - before) / maxf(dt, 0.001)
	_lost_t += dt
	if _lost_t > 1.0:
		_lost_t = 0.0
		for o in _objs.values():
			var p: Vector3 = (o as PhysObj).global_position
			if o != _held and not (o as PhysObj).has_meta("stowed") and (p.y < -0.3 or absf(p.x) > HALF_X + 2 or absf(p.z) > HALF_Z + 2):
				var back := Vector3(p.x, 2.5, p.z) if absf(p.x) < HALF_X and absf(p.z) < HALF_Z else Vector3(randf_range(-3, 3), 4.0, randf_range(-3, 3))
				o.global_position = back
				o.rest()


## Recovery: bring loose parts and runners into rows in front of the camera.
func gather() -> void:
	var parts := _clusters()
	var i := 0
	for o in parts:
		if o != _held and not o.has_meta("stowed") and _container_under(o.global_position, null) == null:
			o.global_position = Vector3(clampf(rig.target.x + 8.0 - (i % 7) * 2.6, -HALF_X + 2, HALF_X - 2), 2.0, clampf(rig.target.z - 4.0 + (i / 7) * 2.8, -HALF_Z + 2, HALF_Z - 2))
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


func _process(_dt: float) -> void:
	_update_shadows()
	if not _ghosts:
		return
	var used := 0
	if _held != null and _held.kind == "part":
		var mine: Dictionary = _held.get_meta("members")
		for o in _clusters():
			if o == _held or used >= 4:
				continue
			if asm.between(mine, o.get_meta("members")).is_empty():
				continue
			var f := _frame(o)
			for key in mine:
				if used >= 24:
					break
				if used >= _ghost_nodes.size():
					var g := MeshInstance3D.new()
					var m := StandardMaterial3D.new()
					m.albedo_color = Color(0.45, 0.8, 1.0, 0.22)
					m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
					m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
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
	_bar = PanelContainer.new()
	_bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_bar.anchor_top = 1.0
	_bar.anchor_bottom = 1.0
	_bar.anchor_right = 1.0
	_bar.offset_top = -80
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
	add_tool_button("Gather loose (G)", gather)
	_ghost_btn = add_tool_button("Hints: OFF (H)", _toggle_ghosts)
	_display_btn = add_tool_button("Display model", display_model)
	_display_btn.visible = false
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
		coach.text = text


func refresh_coach() -> void:
	if manual != null and manual.visible and not _view_before.is_empty():
		say("Page buttons or arrow keys turn pages. M sits back, X closes, drag the booklet to move it")
	elif done:
		say("The model is on display")
	elif lid_on:
		say("Drag the art cover off by its top (drag a side to move the whole box)")
	elif not manual_out:
		say("The booklet and bags are loose - arrange them however you like")
	elif box.bag_state.any(func(s): return s == "table") and not _objs.keys().any(func(k): return String(k).begins_with("r:")):
		say("Drag across a bag's sealed end to tear it, then drag the runners out")
	else:
		say("Click a gate to cut it. Drag parts together to plug them in. R align, Q/E roll, wheel height")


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
	var d := {"v": 2, "kit_id": def["id"], "finish": finish, "lid_on": lid_on, "manual_out": manual_out, "done": done,
		"page": manual.index, "book_open": manual.visible, "objs": {}, "bags": box.export_state(), "gates": {}, "runners": {}, "clusters": []}
	d["stowed"] = _objs.keys().filter(func(u): return (_objs[u] as PhysObj).has_meta("stowed"))
	for uid in _objs:
		var o := _objs[uid] as PhysObj
		if o.kind == "part" or o.kind == "busy":
			if o.has_meta("members"):
				var c: Vector3 = o.get_meta("c")
				d["clusters"].append({"m": (o.get_meta("members") as Dictionary).keys(), "c": [c.x, c.y, c.z], "xf": _xf(o), "boxed": o.has_meta("stowed")})
		elif o.kind == "runner":
			d["runners"][o.get_meta("rn")] = _xf(o)
		else:
			d["objs"][uid] = _xf(o)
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
	var f := FileAccess.open(save_path(), FileAccess.WRITE)
	if f:
		f.store_string(JSON.stringify(export_state()))


func _place(o: PhysObj, a: Array) -> void:
	o.global_transform = Kit._xf_from(a)
	o.rest()


func load_save() -> bool:
	if not save_exists(def["id"]):
		return false
	var d = JSON.parse_string(FileAccess.get_file_as_string(save_path()))
	if not (d is Dictionary) or d.get("kit_id", "") != def["id"]:
		return false
	_loading = true
	if String(d.get("finish", "")) != "":
		_apply_finish(d["finish"])
	if int(d.get("v", 1)) < 2:           # a bench from before the physical workbench: keep the finish, start it fresh
		_loading = false
		return false
	var objs: Dictionary = d.get("objs", {})
	if objs.has("box"):
		_place(_objs["box"], objs["box"])
	if not d.get("lid_on", true):
		var lid := take_lid()
		if objs.has("lid"):
			_place(lid, objs["lid"])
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
	for rn in d.get("runners", {}):
		if kit.runner_nodes.has(rn):
			var r := _make_runner(rn)
			_place(r, d["runners"][rn])
	var n := 0
	for c in d.get("clusters", []):
		var o := _make_cluster("s%d" % n, Vector3(c["c"][0], c["c"][1], c["c"][2]), Kit._xf_from(c["xf"]))
		n += 1
		for k in c["m"]:
			if kit.parts.has(k):
				_add_member(o, k)
		if c.get("boxed", false):
			o.set_meta("boxed", true)
	if lid_on:
		var inv := (_objs["box"] as PhysObj).global_transform.affine_inverse()
		for uid in _objs:
			var p := _objs[uid] as PhysObj
			if p.has_meta("boxed") or ((d.get("stowed", []) as Array).has(uid) and uid != "tray"):
				_stow(p, inv * p.global_transform)
				p.visible = false
	manual.index = clampi(int(d.get("page", 0)), 0, manual.pages.size() - 1)
	_progress()
	if d.get("book_open", false) and manual_out:
		_open_book()
	if d.get("done", false):
		done = true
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
