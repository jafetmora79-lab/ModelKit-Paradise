class_name MagnaFitBench
extends Node3D
## Isolated MagnaFit test bench: loose parts on a table, roots fixed, drag/rotate/snap/disassemble.
## Mouse only: left-drag a part = move it. While holding a part: right-drag = turn it, wheel = roll it.
## No part held: right-drag = orbit, wheel = zoom. Right-click a seated part = pull it off.
## Buttons: difficulty, Straighten (turns the selected part to the right orientation), Show next, Reset.

signal seated(part: String)
signal rejected(part: String, reason: String)
signal detached(part: String)

var kit_dir := "res://assets/kits/lion_magnafit/"
var glb_name := "lion_pilot.glb"
const ALBEDO := "res://assets/kits/lion/lion_albedo.png"

var fit := MagnaFit.new()
var kit: Node3D                       # scaled holder (kit space x10)
var parts: Dictionary = {}            # name -> MeshInstance3D (transform is kit space)
var is_seated: Dictionary = {}
var held := ""
var final_xf: Dictionary = {}              # seated part -> final seated transform (tween end point)
var sel := ""                         # last picked loose part (for the Straighten button)
var hint_part := ""
var hint_mat: StandardMaterial3D
var btns: Dictionary = {}
var move_dir := Vector3.ZERO
var last_pos := Vector3.ZERO
var cam: Camera3D
var yaw := 0.2
var pitch := -0.85
var dist := 7.2
var focus := Vector3(-3.0, -1.0, 3.0)
var marker: MeshInstance3D
var flash := 0.0
var flash_col := Color.RED
var message := ""
var msg_time := 0.0
var hud: Label
var sfx_contact: AudioStreamPlayer
var sfx_click: AudioStreamPlayer
var drag_plane_depth := 0.0
var shift_depth := false
var _alb: StandardMaterial3D
var headless := false
var tweens: Dictionary = {}


func _ready() -> void:
	# the standalone review build points this setting at the full lion; the repo project leaves it unset (pilot kit)
	if ProjectSettings.has_setting("magnafit/kit_dir"):
		kit_dir = str(ProjectSettings.get_setting("magnafit/kit_dir"))
		glb_name = str(ProjectSettings.get_setting("magnafit/glb_name", glb_name))
	for a in OS.get_cmdline_user_args():
		if a.begins_with("kit="):
			kit_dir = a.substr(4)
			glb_name = "lion_full.glb" if kit_dir.contains("full") else glb_name
	fit.difficulty = "relaxed"
	setup_world()
	load_kit()
	scatter()
	if not headless:
		build_ui()
	update_cam()


func setup_world() -> void:
	var env := WorldEnvironment.new()
	var e := Environment.new()
	e.background_mode = Environment.BG_COLOR
	e.background_color = Color(0.17, 0.17, 0.2)
	e.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	e.ambient_light_color = Color(0.8, 0.8, 0.85)
	e.ambient_light_energy = 0.75
	env.environment = e
	add_child(env)
	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-50, 30, 0)
	sun.light_energy = 1.0
	add_child(sun)
	cam = Camera3D.new()
	cam.near = 0.05
	cam.far = 200.0
	add_child(cam)
	kit = Node3D.new()
	kit.scale = Vector3.ONE * 10.0
	add_child(kit)
	# bench top (kit space: z-up model has been converted, so y is up)
	var table := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = Vector3(1.3, 0.02, 1.35)
	table.mesh = bm
	var tm := StandardMaterial3D.new()
	tm.albedo_color = Color(0.32, 0.25, 0.19)
	tm.roughness = 0.9
	table.material_override = tm
	table.name = "Bench"
	kit.add_child(table)
	marker = MeshInstance3D.new()
	var sm := SphereMesh.new()
	sm.radius = 0.5
	sm.height = 1.0
	marker.mesh = sm
	var mm := StandardMaterial3D.new()
	mm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mm.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mm.albedo_color = Color(0.3, 0.9, 1.0, 0.45)
	marker.material_override = mm
	marker.visible = false
	kit.add_child(marker)
	sfx_contact = AudioStreamPlayer.new()
	sfx_contact.stream = load("res://assets/audio/sfx/peg_1.ogg")
	sfx_contact.volume_db = -6.0
	add_child(sfx_contact)
	sfx_click = AudioStreamPlayer.new()
	sfx_click.stream = load("res://assets/audio/sfx/tick_1.ogg")
	sfx_click.volume_db = -9.0
	add_child(sfx_click)


func load_kit() -> void:
	var meta: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(kit_dir + "kit_meta.json"))
	var inst: Node = (load(kit_dir + glb_name) as PackedScene).instantiate()
	_alb = StandardMaterial3D.new()
	_alb.albedo_texture = load(ALBEDO)
	_alb.roughness = 0.85
	_alb.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
	var rest := {}
	for n in inst.get_children():
		if n is MeshInstance3D:
			var mi: MeshInstance3D = n
			rest[String(mi.name)] = mi.transform
			inst.remove_child(mi)
			kit.add_child(mi)
			mi.transform = rest[String(mi.name)]
			# exterior = original Meshy texture (real PNG); interior stays the plastic material from the file
			for s in mi.mesh.get_surface_count():
				var mat: Material = mi.mesh.surface_get_material(s)
				if mat == null or not String(mat.resource_name).begins_with("INT_"):
					mi.set_surface_override_material(s, _alb)
			parts[String(mi.name)] = mi
	inst.queue_free()
	fit.load_meta(meta, rest)
	for p in parts:
		is_seated[p] = false
	for r in fit.roots:
		is_seated[r] = true
	# lift so the lowest point of the assembled pilot rests on the bench
	var low := 1e9
	for p in parts:
		var b: AABB = (rest[p] as Transform3D) * (parts[p] as MeshInstance3D).get_aabb()
		low = minf(low, b.position.y)
	kit.get_node("Bench").position = Vector3(-0.3, low - 0.011, 0.3)


func rest_xf(p: String) -> Transform3D:
	return fit.rest[p]


func part_center(p: String) -> Vector3:
	return (parts[p] as MeshInstance3D).transform * (parts[p] as MeshInstance3D).get_aabb().get_center()


## put loose parts on the bench with a twist about the vertical axis
func scatter(seed_v: int = 7) -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_v
	var table_y: float = kit.get_node("Bench").position.y + 0.01
	var loose: Array = []
	for p in parts:
		if not is_seated[p]:
			loose.append(p)
	loose.sort()
	var i := 0
	for p in loose:
		var mi: MeshInstance3D = parts[p]
		var bb: AABB = mi.get_aabb()
		var yawr := rng.randf_range(-PI, PI)
		var pitchr := rng.randf_range(-0.35, 0.35)
		var b := Basis(Vector3.UP, yawr) * Basis(Vector3.RIGHT, pitchr) * (rest_xf(p) as Transform3D).basis
		var col := i % 4
		var row := i / 4
		var pos := Vector3(-0.55 + col * 0.2, 0.0, 0.34 + row * 0.2)
		var ctr_local := bb.get_center()
		var xf := Transform3D(b, Vector3.ZERO)
		var half := (xf * bb).size.y * 0.5
		xf.origin = pos - xf.basis * ctr_local + Vector3(0, table_y + half - pos.y, 0)
		mi.transform = xf
		is_seated[p] = false
		i += 1
	for r in fit.roots:
		(parts[r] as MeshInstance3D).transform = rest_xf(r)
		is_seated[r] = true
	held = ""
	_refresh_hud()


# ------------------------------------------------------------------ core logic (no input, used by tests)
func parent_now(c: Dictionary) -> Transform3D:
	# a seated parent that is still easing in counts as already at its final pose, so a child never seats against a half-arrived parent
	if final_xf.has(c["parent"]) and is_seated[c["parent"]]:
		return final_xf[c["parent"]]
	return (parts[c["parent"]] as MeshInstance3D).transform


func evaluate(child: String) -> Dictionary:
	var c := fit.conn_for_child(child)
	if c.is_empty():
		return {}
	return fit.evaluate(c, (parts[child] as MeshInstance3D).transform, parent_now(c), is_seated[c["parent"]], move_dir)


## What happens if `p` is dropped where it is now? Returns {result, conn, ev}.
## result: ok / wrong_orientation / wrong_approach / locked / wrong_part / none / root
func judge(p: String) -> Dictionary:
	if fit.roots.has(p):
		return {"result": "root"}
	var c := fit.conn_for_child(p)
	var ev := evaluate(p)
	if not ev.is_empty():
		if ev["pos_ok"] and not ev["prereq_ok"]:
			return {"result": "locked", "conn": c, "ev": ev}
		if ev["pos_ok"] and not ev["rot_ok"]:
			return {"result": "wrong_orientation", "conn": c, "ev": ev}
		if ev["pos_ok"] and ev["rot_ok"] and not ev["approach_ok"]:
			return {"result": "wrong_approach", "conn": c, "ev": ev}
		if ev["ok"]:
			return {"result": "ok", "conn": c, "ev": ev}
	# is it sitting in somebody else's open seat?
	var mi: MeshInstance3D = parts[p]
	for o in fit.conns:
		var other: String = o["child"]
		if other == p or is_seated[other] or not is_seated[o["parent"]]:
			continue
		var seat := fit.seat_xf(o, parent_now(o))
		var want_c: Vector3 = seat * (parts[other] as MeshInstance3D).get_aabb().get_center()
		var here_c: Vector3 = mi.transform * mi.get_aabb().get_center()
		if want_c.distance_to(here_c) < max(fit.pos_tol(o) * 2.0, 0.5 * float(o["scale"])):
			return {"result": "wrong_part", "conn": o, "ev": ev}
	return {"result": "none", "conn": c, "ev": ev}


func seat(p: String, animate: bool = true) -> void:
	var c := fit.conn_for_child(p)
	var mi: MeshInstance3D = parts[p]
	var target := fit.seat_xf(c, parent_now(c))
	final_xf[p] = target
	is_seated[p] = true
	if held == p:
		held = ""
	if tweens.has(p) and tweens[p] != null and (tweens[p] as Tween).is_valid():
		(tweens[p] as Tween).kill()
	if animate and not headless:
		var from := mi.transform
		var tw := create_tween()
		tweens[p] = tw
		tw.tween_method(func(t: float): mi.transform = from.interpolate_with(target, t), 0.0, 1.0, 0.14).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
		tw.tween_callback(func(): mi.transform = target)
	else:
		mi.transform = target
	if not headless:
		sfx_contact.play()
		sfx_click.play()
	if hint_part == p:
		_clear_hint()
	flash = 0.25
	flash_col = Color(0.3, 1.0, 0.5)
	say("Connected: %s" % p)
	seated.emit(p)
	_refresh_hud()


func drop(p: String) -> Dictionary:
	var j := judge(p)
	match j["result"]:
		"ok":
			seat(p)
		"wrong_orientation", "wrong_approach", "locked", "wrong_part":
			flash = 0.35
			flash_col = Color(1.0, 0.25, 0.2)
			var msgs := {"wrong_orientation": "Not aligned: turn the part to match", "wrong_approach": "Approach from the other side",
				"locked": "Attach %s first" % (j["conn"]["parent"] if j.has("conn") and not j["conn"].is_empty() else "its parent"), "wrong_part": "That part does not go here"}
			say(msgs[j["result"]])
			rejected.emit(p, j["result"])
	held = ""
	return j


## pull a seated part (and everything that depends on it) off the model
func detach(p: String) -> Array:
	var out: Array = []
	if fit.roots.has(p) or not is_seated.get(p, false):
		return out
	var stack := [p]
	while not stack.is_empty():
		var q: String = stack.pop_back()
		if is_seated[q]:
			is_seated[q] = false
			out.append(q)
			var c := fit.conn_for_child(q)
			var away: Vector3 = -(c["approach"] as Vector3)
			(parts[q] as MeshInstance3D).transform.origin += away * 0.05
			detached.emit(q)
		for o in fit.conns:
			if o["parent"] == q and is_seated[o["child"]]:
				stack.append(o["child"])
	say("Removed %d part(s)" % out.size())
	_refresh_hud()
	return out


func seated_count() -> int:
	var n := 0
	for p in parts:
		if is_seated[p]:
			n += 1
	return n


func complete() -> bool:
	return seated_count() == parts.size()


func next_step() -> Dictionary:
	for c in fit.conns:
		if not is_seated[c["child"]] and is_seated[c["parent"]]:
			return c
	return {}


func say(t: String) -> void:
	message = t
	msg_time = 2.2


# ------------------------------------------------------------------ input / frame
func update_cam() -> void:
	cam.position = focus + Vector3(cos(pitch) * sin(yaw), -sin(pitch), cos(pitch) * cos(yaw)) * dist
	cam.look_at(focus)


func world_to_kit(v: Vector3) -> Vector3:
	return kit.to_local(v)


func _pick(pos: Vector2) -> String:
	var from := cam.project_ray_origin(pos)
	var dir := cam.project_ray_normal(pos)
	var best := ""
	var bd := 1e9
	for p in parts:
		var mi: MeshInstance3D = parts[p]
		var xf: Transform3D = kit.global_transform * mi.transform
		var inv := xf.affine_inverse()
		var o := inv * from
		var d := (inv.basis * dir).normalized()
		var hit: Variant = mi.get_aabb().intersects_ray(o, d)
		if hit != null:
			var dd := o.distance_to(hit)
			var wd := (xf * (hit as Vector3)).distance_to(from)
			if wd < bd:
				bd = wd
				best = p
	return best


func _unhandled_input(ev: InputEvent) -> void:
	if ev is InputEventMouseButton:
		var mb := ev as InputEventMouseButton
		if mb.button_index == MOUSE_BUTTON_LEFT:
			if mb.pressed:
				var p := _pick(mb.position)
				if p != "" and not is_seated[p]:
					held = p
					sel = p
					last_pos = part_center(p)
					move_dir = Vector3.ZERO
					drag_plane_depth = cam.global_position.distance_to(kit.global_transform * last_pos)
			elif held != "":
				drop(held)
		elif mb.button_index == MOUSE_BUTTON_RIGHT and mb.pressed and held == "":
			var p2 := _pick(mb.position)
			if p2 != "" and is_seated[p2] and not fit.roots.has(p2):
				detach(p2)
		elif mb.button_index == MOUSE_BUTTON_WHEEL_UP and mb.pressed:
			if held != "":
				turn_held(cam.global_transform.basis.z, 0.15)
			else:
				dist = maxf(1.0, dist * 0.92)
				update_cam()
		elif mb.button_index == MOUSE_BUTTON_WHEEL_DOWN and mb.pressed:
			if held != "":
				turn_held(cam.global_transform.basis.z, -0.15)
			else:
				dist = minf(12.0, dist * 1.08)
				update_cam()
	elif ev is InputEventMouseMotion:
		var mm := ev as InputEventMouseMotion
		if (mm.button_mask & MOUSE_BUTTON_MASK_RIGHT) != 0 and held == "":
			yaw -= mm.relative.x * 0.008
			pitch = clampf(pitch - mm.relative.y * 0.008, -1.4, 0.2)
			update_cam()
		elif held != "" and (mm.button_mask & MOUSE_BUTTON_MASK_RIGHT) != 0:
			turn_held(cam.global_transform.basis.y, -mm.relative.x * 0.012)
			turn_held(cam.global_transform.basis.x, -mm.relative.y * 0.012)
		elif held != "" and (mm.button_mask & MOUSE_BUTTON_MASK_LEFT) != 0:
			_drag_to(mm.position)
	elif ev is InputEventKey and ev.pressed and not ev.echo:
		var k := (ev as InputEventKey).keycode
		if k == KEY_1: set_difficulty("relaxed")
		elif k == KEY_2: set_difficulty("standard")
		elif k == KEY_3: set_difficulty("expert")
		elif k == KEY_SPACE: scatter()
		elif k == KEY_T: straighten()
		elif k == KEY_N: show_next()


func _process(delta: float) -> void:
	if headless:
		return
	if held != "":
		_frame_held(delta)
	msg_time = maxf(0.0, msg_time - delta)
	flash = maxf(0.0, flash - delta)
	_update_marker()
	_refresh_hud()


func _drag_to(pos: Vector2) -> void:
	var mi: MeshInstance3D = parts[held]
	var ray_o := cam.project_ray_origin(pos)
	var ray_d := cam.project_ray_normal(pos)
	var shift := Input.is_key_pressed(KEY_SHIFT)
	var target_w := ray_o + ray_d * drag_plane_depth
	var cur_ctr := part_center(held)
	var tk := world_to_kit(target_w)
	move_dir = (tk - cur_ctr)
	if shift:
		pass
	mi.transform.origin += (tk - cur_ctr)
	# keep above the bench
	var floor_y: float = kit.get_node("Bench").position.y + 0.012
	var bb: AABB = mi.transform * mi.get_aabb()
	if bb.position.y < floor_y:
		mi.transform.origin.y += floor_y - bb.position.y


func _frame_held(delta: float) -> void:
	var c := fit.conn_for_child(held)
	if c.is_empty():
		return
	var ev := evaluate(held)
	var cap: float = fit.pos_tol(c) * MagnaFit.CAPTURE_MULT
	if ev["prereq_ok"] and ev["pos_err"] < cap and ev["rot_err"] < 60.0:
		# alignment assistance: ease toward the seat, stronger when closer
		var mi: MeshInstance3D = parts[held]
		var k: float = fit.assist() * (1.0 - ev["pos_err"] / cap) * clampf(delta * 8.0, 0.0, 1.0)
		mi.transform = mi.transform.interpolate_with(ev["want"], k)
		ev = evaluate(held)
		if ev["ok"]:
			drop(held)      # magnetic capture


func _update_marker() -> void:
	marker.visible = false
	var who := held if held != "" else hint_part
	if who == "":
		return
	var c := fit.conn_for_child(who)
	if c.is_empty() or not is_seated[c["parent"]]:
		return
	var ev := evaluate(who)
	var cap: float = fit.pos_tol(c) * MagnaFit.CAPTURE_MULT * 1.6
	if ev["pos_err"] < cap or who == hint_part:
		var want: Transform3D = ev["want"]
		marker.position = want * (c["child_pt"] as Vector3)
		var pulse := 0.6 + 0.2 * sin(Time.get_ticks_msec() * 0.012)
		marker.scale = Vector3.ONE * maxf(fit.pos_tol(c), 0.012) * pulse
		marker.visible = true


## turn the held part about its own centre by `ang` radians around a world axis
func turn_held(axis_world: Vector3, ang: float) -> void:
	if held == "":
		return
	var mi: MeshInstance3D = parts[held]
	var ctr := part_center(held)
	var kb := kit.global_transform.basis.orthonormalized().inverse()
	var axis_k := (kb * axis_world).normalized()
	var xf := mi.transform
	xf.basis = (Basis(axis_k, ang) * xf.basis).orthonormalized()
	xf.origin = ctr - xf.basis * mi.get_aabb().get_center()
	mi.transform = xf


## Straighten button: turn the selected (or next) loose part to its correct orientation, keeping its centre
func straighten(p: String = "") -> void:
	if p == "":
		p = sel
	if p == "" or is_seated.get(p, true):
		var c := next_step()
		p = c["child"] if not c.is_empty() else ""
	if p == "" or is_seated[p]:
		return
	var c2 := fit.conn_for_child(p)
	var want := fit.seat_xf(c2, parent_now(c2))
	var mi: MeshInstance3D = parts[p]
	var ctr := part_center(p)
	var target := Transform3D(want.basis, ctr - want.basis * mi.get_aabb().get_center())
	sel = p
	if headless:
		mi.transform = target
	else:
		var from := mi.transform
		var tw := create_tween()
		tw.tween_method(func(t: float): mi.transform = from.interpolate_with(target, t), 0.0, 1.0, 0.25).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	say("Straightened %s. Now drag it to the glowing spot." % p)


## Show next: tint the next part yellow and show where it goes
func show_next() -> void:
	_clear_hint()
	var c := next_step()
	if c.is_empty():
		return
	hint_part = c["child"]
	if hint_mat == null:
		hint_mat = StandardMaterial3D.new()
		hint_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		hint_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		hint_mat.albedo_color = Color(1.0, 0.9, 0.2, 0.35)
	(parts[hint_part] as MeshInstance3D).material_overlay = hint_mat
	sel = hint_part
	say("Next: %s goes on %s (yellow part)" % [c["child"], c["parent"]])


func _clear_hint() -> void:
	if hint_part != "" and parts.has(hint_part):
		(parts[hint_part] as MeshInstance3D).material_overlay = null
	hint_part = ""


func set_difficulty(d: String) -> void:
	fit.difficulty = d
	say("Difficulty: " + d)
	_refresh_hud()


func build_ui() -> void:
	var cl := CanvasLayer.new()
	add_child(cl)
	hud = Label.new()
	hud.position = Vector2(12, 10)
	hud.add_theme_font_size_override("font_size", 16)
	hud.add_theme_color_override("font_outline_color", Color.BLACK)
	hud.add_theme_constant_override("outline_size", 4)
	cl.add_child(hud)
	var bar := HBoxContainer.new()
	bar.anchor_top = 1.0
	bar.anchor_bottom = 1.0
	bar.offset_top = -52
	bar.offset_left = 12
	bar.add_theme_constant_override("separation", 8)
	cl.add_child(bar)
	for d in ["relaxed", "standard", "expert"]:
		var b := Button.new()
		b.text = d.capitalize()
		b.toggle_mode = true
		b.custom_minimum_size = Vector2(90, 40)
		b.pressed.connect(func(): set_difficulty(d))
		bar.add_child(b)
		btns[d] = b
	var sep := VSeparator.new()
	bar.add_child(sep)
	for it in [["Straighten part", straighten], ["Show next", show_next], ["Reset", scatter]]:
		var b2 := Button.new()
		b2.text = it[0]
		b2.custom_minimum_size = Vector2(130, 40)
		var f: Callable = it[1]
		b2.pressed.connect(func(): f.call())
		bar.add_child(b2)


func hud_text() -> String:
	var c := next_step()
	var t := "MagnaFit pilot   difficulty: %s   assembled %d / %d\n" % [fit.difficulty, seated_count(), parts.size()]
	if complete():
		t += "Finished. Right-click a part to pull it off, Space to reset."
	elif not c.is_empty():
		t += "Step %d: attach %s to %s\n" % [seated_count() - fit.roots.size() + 1, c["child"], c["parent"]]
		t += "Drag a part to move it.  While holding: right-drag turns it, wheel rolls it.  Stuck? press Straighten part."
	if msg_time > 0.0:
		t += "\n" + message
	return t


func _refresh_hud() -> void:
	if hud != null:
		hud.text = hud_text()
		for d in btns:
			(btns[d] as Button).button_pressed = (d == fit.difficulty)
		hud.add_theme_color_override("font_color", Color.WHITE.lerp(flash_col, clampf(flash * 3.0, 0.0, 1.0)))
