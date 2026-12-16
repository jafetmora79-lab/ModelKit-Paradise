class_name Workflow
extends Node
## The physical build ritual: kit box -> booklet -> sealed bags -> runners on the cutting mat -> clip -> prepared tray ->
## build on the pads -> install on the stand -> turn the page. Owns the camera states, the click areas of the bench,
## the minimal HUD, and saving/resuming the whole build. Works on top of Kit (all hand-assembly/snap/paint code is reused).

signal view_changed(name: String)

const VIEWS := ["box", "manual", "runners", "sub", "main", "inspect"]
const VIEW_NAMES := {"box": "Kit box", "manual": "Manual", "runners": "Runners", "sub": "Parts tray", "main": "Model", "inspect": "Inspect"}

var main: Node
var kit: Kit
var rig: OrbitCamera
var def: Dictionary
var box: BoxScene
var handling: BagHandling
var package_bag := 0
var manual: Manual
var diagram: Diagram
var view := "box"
var active_step := 0
var finish := ""          # "prepainted" | "unpainted"; asked once, before the box is opened
var _ask: Control
var manual_ever_opened := false
var coach: Label
var _view_buttons: Dictionary = {}
var _bar: Control
var _save_timer: Timer
var _loading := false
var mat_rect := Rect2()
var prep_center := Vector3.ZERO
var props_pos := Vector3.ZERO
var box_origin := Vector3(-30, 0, 12)
var ahead_button: Button


func save_path() -> String:
	return "user://build_%s.json" % def["id"]


func has_save() -> bool:
	return FileAccess.file_exists(save_path())


static func save_exists(id: String) -> bool:
	return FileAccess.file_exists("user://build_%s.json" % id)


## Asked once per new kit: how do the parts come out of the bags?
func ask_finish(hud: Control) -> void:
	_ask = ColorRect.new()
	(_ask as ColorRect).color = Color(0, 0, 0, 0.45)      # also swallows clicks meant for the bench
	_ask.set_anchors_preset(Control.PRESET_FULL_RECT)
	hud.add_child(_ask)
	var center := CenterContainer.new()
	center.set_anchors_preset(Control.PRESET_FULL_RECT)
	_ask.add_child(center)
	var panel := PanelContainer.new()
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.06, 0.07, 0.09, 0.96)
	sb.border_color = Color(0.95, 0.65, 0.15)
	sb.set_border_width_all(1)
	sb.set_corner_radius_all(8)
	sb.set_content_margin_all(20)
	panel.add_theme_stylebox_override("panel", sb)
	center.add_child(panel)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 12)
	panel.add_child(v)
	var t := Label.new()
	t.text = "%s - how do you want this kit?" % def["title"]
	t.add_theme_font_size_override("font_size", 20)
	v.add_child(t)
	var info := Label.new()
	info.text = "Pre-painted: the parts come in their final colours.\nUnpainted: single-colour plastic that you airbrush after the build."
	info.add_theme_font_size_override("font_size", 14)
	v.add_child(info)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 12)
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
	save()
	refresh_coach()


func _apply_finish(value: String) -> void:
	finish = value
	kit.set_finish(value == "prepainted")
	box.refresh_proxy_materials(kit)


func clear_save() -> void:
	if has_save():
		DirAccess.remove_absolute(ProjectSettings.globalize_path(save_path()))


# ------------------------------------------------------------------ setup

func setup(m: Node, k: Kit, r: OrbitCamera, d: Dictionary, hud_parent: Control, mat: Rect2, tray_center: Vector3, props: Vector3) -> void:
	main = m
	kit = k
	rig = r
	def = d
	mat_rect = mat
	prep_center = tray_center
	props_pos = props
	_build_props()
	box = BoxScene.new()
	box.name = "KitBox"
	box.position = box_origin
	(main as Node3D).add_child(box)
	box.kit_id = KitDefs.selected
	box.build(def["title"], def.get("bags", []))
	box.set_art(kit, KitPlan.meta(def, kit.total()))
	box.fill_bags(kit)
	for i in box.bag_slots.size():
		box.bag_slots[i] = Vector3(-21.5 - (box.bag_slots.size() - 1 - i) * 5.4, 0.4, -2.0)
	box.lid_opened.connect(_on_lid_opened)
	box.booklet_removed.connect(_on_booklet_taken)
	box.bag_removed.connect(func(_i): _changed("bag out"))
	box.bag_opened.connect(_on_bag_opened)
	box.bag_changed.connect(func(): _changed("bag"))
	box.runner_taken.connect(_on_runner_taken)
	handling = BagHandling.new()
	add_child(handling)
	handling.setup(box, self)
	diagram = Diagram.new(kit)
	add_child(diagram)
	manual = Manual.new()
	hud_parent.add_child(manual)
	manual.setup(kit, diagram, self)
	manual.closed.connect(_on_manual_closed)
	manual.step_turned.connect(_on_step_turned)
	manual.page_changed.connect(func(_i): _changed("page"))
	kit.part_cut.connect(_on_cut)
	kit.part_placed.connect(func(_k, _a, _b): _changed("placed"); manual.refresh())
	kit.module_attached.connect(_on_module_attached)
	kit.paint_changed.connect(func(): _changed("paint"))
	_build_hud(hud_parent)
	_save_timer = Timer.new()
	_save_timer.one_shot = true
	_save_timer.wait_time = 0.8
	_save_timer.timeout.connect(save)
	add_child(_save_timer)
	kit.step_gate = null
	kit._refresh_locks()
	rig.enabled = false


func _build_props() -> void:
	# prepared-parts tray: a shallow tray with a rim, plus signs on the bench for each area
	var root := main as Node3D
	var tray := Node3D.new()
	tray.name = "PreparedTray"
	root.add_child(tray)
	var w := 14.5
	var d := 11.4          # one work mat: prepared parts in the back half, the assembly area in the front half
	var c := Vector3(prep_center.x, prep_center.y, prep_center.z - 2.0)
	var base := _slab(tray, Color(0.2, 0.22, 0.27), Vector3(c.x, 0.12, c.z), Vector3(w, 0.2, d))
	base.name = "TrayBase"
	for e in [[0, d / 2 - 0.15, w, 0.3], [0, -d / 2 + 0.15, w, 0.3]]:
		_slab(tray, Color(0.3, 0.33, 0.4), Vector3(c.x + e[0], 0.3, c.z + e[1]), Vector3(e[2], 0.4, e[3]))
	for sx in [-1, 1]:
		_slab(tray, Color(0.3, 0.33, 0.4), Vector3(c.x + sx * (w / 2 - 0.15), 0.3, c.z), Vector3(0.3, 0.4, d))
	_sign("PREPARED PARTS", Vector3(c.x, 0.26, c.z + d / 2 - 0.7), 0.011)
	_sign("ASSEMBLY AREA", Vector3(c.x, 0.26, c.z - 1.4), 0.012)
	_sign("RUNNER MAT", Vector3(mat_rect.position.x + mat_rect.size.x / 2.0, 0.07, mat_rect.position.y - 0.9), 0.016)
	_sign("MODEL STAND", Vector3(0, 0.06, -3.4), 0.016)
	_sign("KIT BOX", Vector3(box_origin.x, 0.06, box_origin.z - 8.0), 0.016)
	# model stand: a low display base under the stage
	var stand := _slab(root, Color(0.14, 0.15, 0.18), Vector3(0, 0.15, 0), Vector3(15, 0.3, 6))
	stand.name = "ModelStand"
	_slab(root, Color(0.93, 0.45, 0.12), Vector3(0, 0.33, -2.7), Vector3(15, 0.04, 0.2))
	# click areas (physics layer 2): selecting one flies the camera there
	_zone("box", box_origin + Vector3(-4, 0.1, 0), Vector3(22, 0.2, 18))
	_zone("runners", Vector3(mat_rect.get_center().x, 0.06, mat_rect.get_center().y), Vector3(mat_rect.size.x, 0.1, mat_rect.size.y))
	_zone("sub", c, Vector3(w + 2, 0.3, d + 2))
	_zone("main", Vector3(0, 0.2, 0), Vector3(16, 0.4, 7))
	_zone("tools", props_pos, Vector3(14, 0.4, 10))


func _slab(parent: Node3D, col: Color, pos: Vector3, size: Vector3) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var b := BoxMesh.new()
	b.size = size
	mi.mesh = b
	var m := StandardMaterial3D.new()
	m.albedo_color = col
	m.roughness = 0.7
	mi.material_override = m
	mi.position = pos
	parent.add_child(mi)
	return mi


func _sign(text: String, pos: Vector3, px: float) -> void:
	var l := Label3D.new()
	l.text = text
	l.pixel_size = px
	l.font_size = 64
	l.modulate = Color(0.85, 0.92, 0.88, 0.75)
	l.shaded = false
	l.rotation_degrees = Vector3(-90, 180, 0)
	l.position = pos
	l.visible = false          # floating labels are gone: the name shows as a tooltip when hovering the area
	(main as Node3D).add_child(l)


func _zone(name: String, pos: Vector3, size: Vector3) -> void:
	var b := StaticBody3D.new()
	b.collision_layer = 2
	b.collision_mask = 0
	b.set_meta("zone", name)
	var sh := CollisionShape3D.new()
	var bx := BoxShape3D.new()
	bx.size = size
	sh.shape = bx
	b.add_child(sh)
	b.position = pos
	(main as Node3D).add_child(b)


# ------------------------------------------------------------------ camera states

func view_params(v: String) -> Array:
	var step := current_step_module()
	match v:
		"package":
			var at := box.bag_slots[package_bag]
			# the bag lies across the screen, mouth to the right, filling most of it
			var reach := maxf(box.bag_half(package_bag) * 2.0 * 0.5, box.bag_width(package_bag) * 0.87) + 0.85
			return [Vector3(at.x + 0.75, 0.0, at.z - 0.7), reach, PI * 0.5 + 0.2, 1.0]
		"box":
			return [box_origin + Vector3(8, 0, -4.5), 33.0, PI, 0.95]
		"manual":
			return [box.table_pos + Vector3(0, 0, 0), 12.0, PI, 1.2]
		"runners":
			var bb := AABB()
			var first := true
			for rn in kit.runner_open:
				if not kit.runner_open[rn]:
					continue
				for k in kit.runner_parts[rn]:
					var b: AABB = (kit.tray_xf[k] as Transform3D) * (kit.parts[k] as MeshInstance3D).get_aabb()
					bb = b if first else bb.merge(b)
					first = false
			if first:
				bb = AABB(Vector3(mat_rect.get_center().x, 0, mat_rect.get_center().y), Vector3(10, 0, 6))
			var c := bb.get_center()
			return [Vector3(c.x, 0, c.z), clampf(maxf(bb.size.x * 0.62, bb.size.z * 1.1) + 5.0, 9.0, 40.0), PI, 1.5]
		"sub":
			var pad: Vector3 = Vector3(4, 0, -9)
			if step != null:
				pad = step.center if step.in_place else step.pad_pos
			var mid := (prep_center + Vector3(pad.x, 0, pad.z)) * 0.5
			var span := maxf(absf(prep_center.x - pad.x) * 0.5 + 8.0, 14.0)
			return [Vector3(mid.x, 0, mid.z), span * 1.05, PI, 1.25]
		"main":
			if step != null:
				var pad2: Vector3 = step.pad_pos if not step.in_place else step.center
				var mid2: Vector3 = (step.center + pad2) * 0.5
				return [Vector3(mid2.x, 1.5, mid2.z), maxf(14.0, step.center.distance_to(pad2) * 1.5 + 9.0), PI + 0.3, 0.55]
			return [def["stage_center"], def["stage_dist"], PI + 0.3, 0.45]
		"inspect":
			return [def["stage_center"], def["stage_dist"], rig.yaw, 0.35]
		"tools":
			return [props_pos, 18.0, PI, 0.9]
		"paint":
			return [def["stage_center"], def["finish_dist"], PI + 0.4, 0.3]
	return [def["stage_center"], def["stage_dist"], PI, 0.4]


func go_view(v: String, force := false) -> void:
	if v == view and not force:
		return
	view = v
	var p := view_params(v)
	var tgt: Vector3 = p[0]
	if manual != null and manual.visible and manual.docked:
		var y: float = p[2]
		tgt += Vector3(cos(y), 0, -sin(y)) * (p[1] as float) * 0.3      # keep the action clear of the docked booklet
	rig.go(tgt, p[1], p[2], p[3])
	rig.enabled = (v == "inspect" or v == "paint" or v == "package")
	view_changed.emit(v)
	_refresh_view_buttons()


func current_step_module() -> Kit.Mod:
	var s := kit.steps()
	return s[active_step] if active_step < s.size() else null


# ------------------------------------------------------------------ the next thing to do (coach line + step logic)

func step_done(i: int) -> bool:
	return kit.steps()[i].attached


func bag_open(bi: int) -> bool:
	return box != null and bi < box.bag_state.size() and (box.bag_state[bi] == "open" or box.bag_state[bi] == "gone")


## Mouse events on the film bags (grab, tear, slide, discard). True when the event is used up.
func bag_input(cam: Camera3D, event: InputEvent) -> bool:
	if handling == null or finish == "" or (manual.visible and not manual.docked):
		return false
	var used := handling.handle(cam, event)
	if used and event is InputEventMouseButton and not event.pressed:
		_changed("bag handled")
	return used


func look_at_bag(i: int) -> void:
	package_bag = i
	go_view("package", true)
	refresh_coach()


func say(text: String) -> void:
	if coach:
		coach.text = text


func _on_runner_taken(_bi: int, runner: String) -> void:
	kit.open_runner(runner, not _loading)
	_changed("runner out")
	if manual:
		manual.refresh()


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
	return {"done": m.attached, "bag": ", ".join(bags), "runners": ", ".join(letters)}


func _needed_bags(m: Kit.Mod) -> Array:
	var out: Array = []
	for k in m.part_names:
		var bi := KitPlan.bag_of_runner(def, KitPlan.runner_letter_of(def, k))
		if not out.has(bi):
			out.append(bi)
	return out


## What the player should do now: {"text", "view", "pos"} (pos = world position for the floating hint, or ZERO).
func next_action() -> Dictionary:
	if not box.lid_open:
		return {"text": "Click the box to slide off its art sleeve", "view": "box", "pos": box.global_position + Vector3(0, 7, 0), "hint": "Slide off the sleeve"}
	if not box.booklet_taken:
		return {"text": "Take out the instruction booklet", "view": "box", "pos": box.booklet_world_pos() + Vector3(0, 3, 0), "hint": "Take the manual"}
	var m := current_step_module()
	if m == null:
		return {"text": "Build complete - paint it and take a photo", "view": "paint", "pos": Vector3.ZERO}
	var idx := active_step
	if not manual_ever_opened:
		return {"text": "Open the manual (M) and read the first page", "view": "manual", "pos": box.booklet_world_pos() + Vector3(0, 3, 0), "hint": "Read the manual"}
	for bi in _needed_bags(m):
		var st: String = box.bag_state[bi]
		if st == "box":
			return {"text": "Step %d needs %s: take it out of the box" % [idx + 1, def["bags"][bi]["name"]], "view": "box", "pos": box._bags[bi].global_position + Vector3(0, 3, 0), "hint": "Take this bag out"}
		if st == "table":
			return {"text": "Grab a top corner of %s and drag across the seal to tear it" % def["bags"][bi]["name"], "view": "package", "pos": box._bags[bi].global_position + Vector3(0, 0.5, 6.0), "hint": "Tear it open"}
		if st == "torn":
			return {"text": "Slide the runners out of %s through the open end" % def["bags"][bi]["name"], "view": "package", "pos": box._bags[bi].global_position + Vector3(0, 0.5, 6.0), "hint": "Pull a runner out"}
	var need: Array = []
	for k in m.part_names:
		if not kit.cut[k]:
			need.append(String(def["numbers"].get(k, k)))
	if need.size() > 0:
		need.sort()
		return {"text": "Clip %s off the runner with the nippers" % ", ".join(need), "view": "runners", "pos": Vector3.ZERO}
	if not m.complete():
		return {"text": "Build the %s in the assembly area of the mat: hold each piece, turn it, release to seat" % m.name if not m.in_place else "Build the %s on the stand: hold each piece, turn it, line it up" % m.name, "view": "sub" if not m.in_place else "main", "pos": Vector3.ZERO}
	if not m.attached:
		return {"text": ("Carry the finished Body to the model stand" if m.name == "Body" else "Install the finished %s on the model" % m.name), "view": "main", "pos": Vector3.ZERO}
	return {"text": "Step %d complete - open the manual (M) and turn the page" % (idx + 1), "view": "manual", "pos": Vector3.ZERO}


func refresh_coach() -> void:
	var a := next_action()
	if coach:
		coach.text = a["text"]
	if box and is_instance_valid(box):
		# in the close-up the coach line says what to do; a floating label would only cover the bag
		if a.has("hint") and a["pos"] != Vector3.ZERO and view != "package":
			box.show_hint(a["hint"], a["pos"])
		else:
			box.show_hint("", Vector3.ZERO)


func _changed(_why: String) -> void:
	refresh_coach()
	if _loading:
		return
	if _save_timer and _save_timer.is_inside_tree():
		_save_timer.start()


func _apply_gate() -> void:
	kit.step_gate = current_step_module() if box.booklet_taken and manual_ever_opened else null
	kit._refresh_locks()


# ------------------------------------------------------------------ events

func _on_lid_opened() -> void:
	_changed("lid")
	if not _loading:
		go_view("box", true)


func _on_booklet_taken() -> void:
	_changed("booklet")
	if not _loading:
		open_manual(0)


func _on_bag_opened(bi: int) -> void:
	for rn in kit.runner_nodes:
		var l := KitPlan.runner_letter_of(def, (kit.runner_parts[rn] as Array)[0])
		if (def["bags"][bi]["runners"] as Array).has(l):
			kit.open_runner(rn, not _loading)
	_changed("bag open")
	if not _loading:
		go_view("runners", true)
	if manual:
		manual.refresh()


func _on_cut(_k: String) -> void:
	_changed("cut")
	manual.refresh()
	var m := current_step_module()
	if _loading or m == null or kit.prep_ahead:
		return
	for k in m.part_names:
		if not kit.cut[k]:
			return
	if not manual.visible or manual.docked:
		await get_tree().create_timer(0.5).timeout
		go_view("sub", true)


func _on_module_attached(_n: String, _a: int, _t: int) -> void:
	_changed("attached")
	manual.refresh()
	if not _loading:
		go_view("main", true)
		var s := kit.steps()
		if active_step < s.size() and s[active_step].attached and coach:
			coach.text = "Step %d complete - open the manual (M) and turn the page" % (active_step + 1)


func _on_step_turned(step_index: int) -> void:
	if step_index == active_step:
		active_step += 1
		_apply_gate()
		_changed("step")


func _on_manual_closed() -> void:
	if manual.docked:
		pass
	_changed("manual closed")


func open_manual(at := -1) -> void:
	manual_ever_opened = true
	var page := at
	if page < 0:
		page = manual.index
	manual.open_book(page, false)
	go_view("manual", true)
	_apply_gate()
	_changed("manual")


## M: hidden -> full page -> docked reading stand -> hidden
func toggle_manual() -> void:
	if not box.booklet_taken:
		return
	if not manual.visible:
		var page := manual.page_for_step(active_step) if manual_ever_opened else 0
		open_manual(page)
	elif not manual.docked:
		manual.docked = true
		manual._layout()
		manual.open_book(manual.index, true)
		var a := next_action()
		go_view(a["view"] if a["view"] != "manual" and a["view"] != "paint" else "main", true)
	else:
		manual.close_book()


# ------------------------------------------------------------------ clicking on the bench

## Returns true if the click hit something of the bench (box, bag, booklet, area).
const ZONE_TIPS := {"box": "Kit box", "runners": "Runner mat (clip the gates here)", "sub": "Prepared parts tray", "main": "Model stand", "tools": "Tools"}


## Contextual tooltip text for whatever the mouse is over (box parts, bags, work areas); "" if nothing.
func hover_text(cam: Camera3D, pos: Vector2) -> String:
	if box == null:
		return ""
	var from := cam.project_ray_origin(pos)
	var q := PhysicsRayQueryParameters3D.create(from, from + cam.project_ray_normal(pos) * 400.0)
	q.collision_mask = BoxScene.LAYER | 2
	var hit := cam.get_world_3d().direct_space_state.intersect_ray(q)
	if hit.is_empty():
		return ""
	var body := hit["collider"] as Node
	if body.has_meta("act"):
		match String(body.get_meta("act")):
			"lid":
				return "Click to slide off the sleeve"
			"booklet":
				return "" if box.booklet_taken else "Click to take out the instruction booklet"
			"bag":
				var i := int(body.get_meta("bag"))
				return {"box": "Drag this bag out of the box", "table": "Grab a top corner and drag across the seal", "torn": "Drag a runner out through the open end",
					"open": "Empty bag - drag it away to throw it out"}.get(box.bag_state[i], "")
	if body.has_meta("zone"):
		var z := String(body.get_meta("zone"))
		if z == "main" and kit.work_spot != Vector3.ZERO:
			return "Model stand"
		return String(ZONE_TIPS.get(z, ""))
	return ""


func click_world(cam: Camera3D, pos: Vector2) -> bool:
	if finish == "":
		return true
	var from := cam.project_ray_origin(pos)
	var to := from + cam.project_ray_normal(pos) * 400.0
	var q := PhysicsRayQueryParameters3D.create(from, to)
	q.collision_mask = BoxScene.LAYER | 2
	var space := cam.get_world_3d().direct_space_state
	var hit := space.intersect_ray(q)
	if hit.is_empty():
		return false
	var body := hit["collider"] as Node
	if body.has_meta("act"):
		var meta := {}
		for k in body.get_meta_list():
			meta[k] = body.get_meta(k)
		if meta["act"] == "booklet" and box.booklet_taken:
			return false
		if meta["act"] == "booklet" and not box.booklet_taken and not box.lid_open:
			return true
		box.act(meta)
		if meta["act"] == "bag" and box.bag_state[int(meta["bag"])] != "box":
			go_view("box", true)
		return true
	if body.has_meta("zone"):
		var z := String(body.get_meta("zone"))
		if z == "box" and manual.visible:
			return false
		go_view(z, true)
		return true
	return false


func click_booklet_on_table(cam: Camera3D, pos: Vector2) -> bool:
	if not box.booklet_taken:
		return false
	var p := cam.unproject_position(box.table_pos)
	if not cam.is_position_behind(box.table_pos) and p.distance_to(pos) < 60.0:
		toggle_manual()
		return true
	return false


func key(event: InputEventKey) -> bool:
	match event.keycode:
		KEY_1: go_view("box", true)
		KEY_2:
			toggle_manual()
		KEY_3: go_view("runners", true)
		KEY_4: go_view("sub", true)
		KEY_5: go_view("main", true)
		KEY_6, KEY_V: go_view("inspect", true)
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
		_: return false
	return true


# ------------------------------------------------------------------ minimal HUD

func _build_hud(parent: Control) -> void:
	_bar = PanelContainer.new()
	_bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_bar.anchor_top = 1.0
	_bar.anchor_bottom = 1.0
	_bar.anchor_left = 0.0
	_bar.anchor_right = 1.0
	_bar.offset_top = -92
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.06, 0.07, 0.09, 0.9)
	sb.set_content_margin_all(8)
	_bar.add_theme_stylebox_override("panel", sb)
	parent.add_child(_bar)
	var v := VBoxContainer.new()
	v.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_bar.add_child(v)
	coach = Label.new()
	coach.add_theme_font_size_override("font_size", 17)
	coach.add_theme_color_override("font_color", Color(1.0, 0.86, 0.45))
	v.add_child(coach)
	var row := HBoxContainer.new()
	v.add_child(row)
	for n in VIEWS:
		var b := Button.new()
		b.text = String(VIEW_NAMES[n])
		b.focus_mode = Control.FOCUS_NONE
		b.toggle_mode = false
		b.pressed.connect(func():
			if n == "manual":
				toggle_manual()
			else:
				go_view(n, true))
		row.add_child(b)
		_view_buttons[n] = b
	var sp := Control.new()
	sp.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(sp)
	ahead_button = Button.new()
	ahead_button.text = "Prep ahead: OFF"
	ahead_button.focus_mode = Control.FOCUS_NONE
	ahead_button.tooltip_text = "Experienced players: clip pieces of later steps too"
	ahead_button.pressed.connect(func():
		kit.prep_ahead = not kit.prep_ahead
		ahead_button.text = "Prep ahead: %s" % ("ON" if kit.prep_ahead else "OFF")
		kit._refresh_locks()
		_changed("ahead"))
	row.add_child(ahead_button)
	_refresh_view_buttons()


func add_tool_button(text: String, cb: Callable) -> Button:
	var b := Button.new()
	b.text = text
	b.focus_mode = Control.FOCUS_NONE
	b.pressed.connect(cb)
	(_bar.get_child(0).get_child(1) as Control).add_child(b)
	return b


func _refresh_view_buttons() -> void:
	for n in _view_buttons:
		(_view_buttons[n] as Button).modulate = Color(1.0, 0.8, 0.35) if n == view else Color.WHITE


# ------------------------------------------------------------------ saving and resuming

func export_state() -> Dictionary:
	return {"v": 1, "finish": finish, "kit_id": def["id"], "box": box.export_state(), "step": active_step, "page": manual.index, "read": manual_ever_opened, "view": view,
		"build": kit.export_state(), "style": kit.preset}


func save() -> void:
	if _loading or kit == null:
		return
	var f := FileAccess.open(save_path(), FileAccess.WRITE)
	if f:
		f.store_string(JSON.stringify(export_state()))
		f.close()


func load_save() -> bool:
	if not has_save():
		return false
	var f := FileAccess.open(save_path(), FileAccess.READ)
	var d = JSON.parse_string(f.get_as_text())
	f.close()
	if not (d is Dictionary) or d.get("kit_id", "") != def["id"]:
		return false
	_loading = true
	manual_ever_opened = bool(d.get("read", false))
	var chosen := String(d.get("finish", ""))
	var bs: Dictionary = d.get("box", {})
	if chosen == "" and bs.get("lid_open", false):          # saves from before the choice existed
		chosen = "unpainted" if (d.get("build", {}) as Dictionary).get("paint", {}).get("enabled", false) else "prepainted"
	if chosen != "":
		_apply_finish(chosen)
	box.apply_state(bs)
	kit.import_state(d.get("build", {}))
	active_step = clampi(int(d.get("step", 0)), 0, kit.steps().size())
	manual.index = clampi(int(d.get("page", 0)), 0, manual.pages.size() - 1)
	_apply_gate()
	_loading = false
	var vv: String = String(d.get("view", "box"))
	go_view(vv if vv != "manual" else "box", true)
	refresh_coach()
	return true


func _notification(what: int) -> void:
	if what == NOTIFICATION_WM_CLOSE_REQUEST or what == NOTIFICATION_PREDELETE:
		pass
