extends Node3D
# Rhino leg BUILDER (exp/manufacturing-v2). Click a part, then use the buttons. No Blender needed.
# Mouse: left-drag = orbit, left-click = select part (and remember the clicked spot), right/middle-drag = pan, wheel = zoom.
# Every change is logged; "Save edits" writes docs/v2_phase2a/builder_edits.json so the changes can be replayed on other parts/legs.
const GLB := "res://assets/kits/rhino_v2/rhino_four_legs_final.glb"
const SAVE_PATH := "res://docs/v2_phase2a/builder_edits.json"

var cam: Camera3D
var yaw := 0.6
var pitch := -0.25
var dist := 5.0
var pivot := Vector3(0.0, 0.0, -1.2)
var root: Node3D
var parts: Dictionary = {}        # name -> {"mesh": MeshInstance3D, "node": Node3D (mesh or CSG combiner), "hidden": bool, "ops": Array}
var sel := ""
var hit_pos := Vector3.ZERO
var hit_nrm := Vector3.UP
var has_hit := false
var press_pos := Vector2.ZERO
var dragged := false
var edits: Array = []
var box_lines: MeshInstance3D
var marker: MeshInstance3D
# UI
var list: ItemList
var info: Label
var color_btn: ColorPickerButton
var step_spin: SpinBox
var size_spin: SpinBox
var solid_check: CheckBox
var filters := {"L": true, "R": true, "F": true, "B": true}

func _ready() -> void:
	_build_world()
	_load_parts()
	_build_ui()
	_refresh_list()
	_update_cam()

# ---------------------------------------------------------------- world
func _build_world() -> void:
	var env := WorldEnvironment.new()
	var e := Environment.new()
	e.background_mode = Environment.BG_COLOR
	e.background_color = Color(0.16, 0.18, 0.22)
	e.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	e.ambient_light_color = Color(0.75, 0.77, 0.82)
	e.ambient_light_energy = 0.7
	env.environment = e
	add_child(env)
	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-50, 35, 0)
	sun.light_energy = 1.1
	add_child(sun)
	cam = Camera3D.new()
	cam.near = 0.02
	add_child(cam)
	root = Node3D.new()
	root.scale = Vector3.ONE * 10.0
	add_child(root)
	box_lines = MeshInstance3D.new()
	box_lines.mesh = ImmediateMesh.new()
	var lm := StandardMaterial3D.new()
	lm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	lm.albedo_color = Color(1.0, 0.6, 0.1)
	lm.no_depth_test = true
	box_lines.material_override = lm
	add_child(box_lines)
	marker = MeshInstance3D.new()
	var sm := SphereMesh.new()
	sm.radius = 0.02
	sm.height = 0.04
	marker.mesh = sm
	var mm := StandardMaterial3D.new()
	mm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mm.albedo_color = Color(1, 0.1, 0.8)
	mm.no_depth_test = true
	marker.material_override = mm
	marker.visible = false
	add_child(marker)

func _load_parts() -> void:
	var ps: PackedScene = load(GLB)
	var inst := ps.instantiate()
	root.add_child(inst)
	for n in inst.get_children():
		if n is MeshInstance3D:
			n.create_trimesh_collision()
			parts[n.name] = {"mesh": n, "node": n, "hidden": false, "ops": [], "color": null}

# ---------------------------------------------------------------- camera / input
func _update_cam() -> void:
	cam.position = pivot + Vector3(cos(pitch) * sin(yaw), sin(-pitch), cos(pitch) * cos(yaw)) * dist
	cam.look_at(pivot, Vector3.UP)

func _unhandled_input(ev: InputEvent) -> void:
	if ev is InputEventMouseButton:
		if ev.button_index == MOUSE_BUTTON_LEFT:
			if ev.pressed:
				press_pos = ev.position
				dragged = false
			elif not dragged:
				_pick(ev.position)
		elif ev.button_index == MOUSE_BUTTON_WHEEL_UP and ev.pressed:
			dist = maxf(0.5, dist * 0.9)
			_update_cam()
		elif ev.button_index == MOUSE_BUTTON_WHEEL_DOWN and ev.pressed:
			dist = minf(40.0, dist * 1.1)
			_update_cam()
	elif ev is InputEventMouseMotion:
		var left: bool = (ev.button_mask & MOUSE_BUTTON_MASK_LEFT) != 0
		var pan: bool = (ev.button_mask & (MOUSE_BUTTON_MASK_RIGHT | MOUSE_BUTTON_MASK_MIDDLE)) != 0
		if left:
			if ev.position.distance_to(press_pos) > 4.0:
				dragged = true
			if dragged:
				yaw -= ev.relative.x * 0.01
				pitch = clampf(pitch - ev.relative.y * 0.01, -1.4, 1.4)
				_update_cam()
		elif pan:
			var right := cam.global_transform.basis.x
			var up := cam.global_transform.basis.y
			pivot += (-right * ev.relative.x + up * ev.relative.y) * dist * 0.0015
			_update_cam()
	elif ev is InputEventKey and ev.pressed and ev.keycode == KEY_R:
		yaw = 0.6; pitch = -0.25; dist = 5.0; pivot = Vector3(0.0, 0.0, -1.2); _update_cam()

func _pick(pos: Vector2) -> void:
	var from := cam.project_ray_origin(pos)
	var to := from + cam.project_ray_normal(pos) * 100.0
	var q := PhysicsRayQueryParameters3D.create(from, to)
	var r := get_world_3d().direct_space_state.intersect_ray(q)
	if r.is_empty():
		return
	var body: Node = r["collider"]
	var mi: Node = body.get_parent()
	if mi == null or not parts.has(mi.name):
		return
	hit_pos = r["position"]
	hit_nrm = r["normal"]
	has_hit = true
	marker.global_position = hit_pos
	marker.visible = true
	select_part(String(mi.name))

func select_part(n: String) -> void:
	sel = n
	for i in list.item_count:
		if list.get_item_text(i) == n:
			list.select(i)
	_update_box()
	_update_info()

func _update_box() -> void:
	var im: ImmediateMesh = box_lines.mesh
	im.clear_surfaces()
	if sel == "" or not parts.has(sel):
		return
	var node: Node3D = parts[sel]["node"]
	var bb: AABB = node.get_aabb()
	var xf: Transform3D = node.global_transform
	im.surface_begin(Mesh.PRIMITIVE_LINES)
	var c: Array[Vector3] = []
	for i in 8:
		c.append(xf * (bb.position + Vector3(bb.size.x * (i & 1), bb.size.y * ((i >> 1) & 1), bb.size.z * ((i >> 2) & 1))))
	for pr in [[0,1],[2,3],[4,5],[6,7],[0,2],[1,3],[4,6],[5,7],[0,4],[1,5],[2,6],[3,7]]:
		im.surface_add_vertex(c[pr[0]])
		im.surface_add_vertex(c[pr[1]])
	im.surface_end()

# ---------------------------------------------------------------- UI
func _build_ui() -> void:
	var cl := CanvasLayer.new()
	add_child(cl)
	var left := PanelContainer.new()
	left.position = Vector2(6, 6)
	left.custom_minimum_size = Vector2(250, 0)
	cl.add_child(left)
	var lv := VBoxContainer.new()
	left.add_child(lv)
	var fl := HBoxContainer.new()
	lv.add_child(fl)
	for k in [["L", "Left"], ["R", "Right"], ["F", "Front"], ["B", "Rear"]]:
		var cb := CheckBox.new()
		cb.text = k[1]
		cb.button_pressed = true
		cb.toggled.connect(func(on: bool): filters[k[0]] = on; _refresh_list())
		fl.add_child(cb)
	list = ItemList.new()
	list.custom_minimum_size = Vector2(240, 420)
	list.item_selected.connect(func(i: int): select_part(list.get_item_text(i)))
	lv.add_child(list)
	var right := PanelContainer.new()
	right.anchor_left = 1.0
	right.anchor_right = 1.0
	right.offset_left = -270
	right.offset_right = -6
	right.offset_top = 6
	cl.add_child(right)
	var rv := VBoxContainer.new()
	right.add_child(rv)
	info = Label.new()
	info.text = "Click a part."
	info.autowrap_mode = TextServer.AUTOWRAP_WORD
	rv.add_child(info)
	_btn(rv, "Hide / show part", toggle_hidden)
	_btn(rv, "Delete part (hide + remember)", delete_part)
	_btn(rv, "Show all parts", show_all)
	rv.add_child(HSeparator.new())
	var pl := Label.new()
	pl.text = "PAINT"
	rv.add_child(pl)
	color_btn = ColorPickerButton.new()
	color_btn.color = Color(0.8, 0.2, 0.1)
	color_btn.custom_minimum_size = Vector2(0, 28)
	rv.add_child(color_btn)
	solid_check = CheckBox.new()
	solid_check.text = "Solid colour (otherwise tints the texture)"
	rv.add_child(solid_check)
	_btn(rv, "Paint selected part", paint_part)
	_btn(rv, "Remove paint", unpaint_part)
	rv.add_child(HSeparator.new())
	var tl := Label.new()
	tl.text = "TRIM / ADD  (click the part first: the pink dot marks the spot)"
	tl.autowrap_mode = TextServer.AUTOWRAP_WORD
	rv.add_child(tl)
	var sr := HBoxContainer.new()
	rv.add_child(sr)
	var sl := Label.new()
	sl.text = "Size (mm game):"
	sr.add_child(sl)
	size_spin = SpinBox.new()
	size_spin.min_value = 1
	size_spin.max_value = 200
	size_spin.value = 20
	sr.add_child(size_spin)
	_btn(rv, "Cut a notch here (box)", add_cutter)
	_btn(rv, "Cut a round hole here", add_hole)
	_btn(rv, "Add a peg here", add_peg)
	_btn(rv, "Undo last cut/peg on part", undo_op)
	rv.add_child(HSeparator.new())
	var ml := Label.new()
	ml.text = "MOVE / TURN selected part"
	rv.add_child(ml)
	var mr := HBoxContainer.new()
	rv.add_child(mr)
	var stl := Label.new()
	stl.text = "Step:"
	mr.add_child(stl)
	step_spin = SpinBox.new()
	step_spin.min_value = 0.1
	step_spin.max_value = 50
	step_spin.step = 0.1
	step_spin.value = 2.0
	mr.add_child(step_spin)
	var g := GridContainer.new()
	g.columns = 4
	rv.add_child(g)
	for a in [["X-", Vector3(-1, 0, 0)], ["X+", Vector3(1, 0, 0)], ["Y-", Vector3(0, -1, 0)], ["Y+", Vector3(0, 1, 0)], ["Z-", Vector3(0, 0, -1)], ["Z+", Vector3(0, 0, 1)]]:
		_btn(g, a[0], func(): move_part(a[1]))
	for a in [["Rot X", Vector3.RIGHT], ["Rot Y", Vector3.UP], ["Rot Z", Vector3.BACK]]:
		_btn(g, a[0], func(): turn_part(a[1]))
	_btn(rv, "Reset this part", reset_part)
	rv.add_child(HSeparator.new())
	_btn(rv, "SAVE EDITS (so Claude can replay them)", save_edits)

func _btn(parent: Node, text: String, cb: Callable) -> void:
	var b := Button.new()
	b.text = text
	b.pressed.connect(cb)
	parent.add_child(b)

func _refresh_list() -> void:
	list.clear()
	var names: Array = parts.keys()
	names.sort()
	for n in names:
		var s := String(n)
		var side := s.substr(0, 1)
		var rest := s.substr(2)
		var rear := rest.length() > 2 and rest.substr(0, 1) == "R" and rest.substr(1, 1).is_valid_int()
		if not filters.get(side, true):
			continue
		if not filters["B" if rear else "F"]:
			continue
		list.add_item(s)
	_update_info()

func _update_info() -> void:
	if sel == "":
		info.text = "Click a part (in the 3D view or the list)."
		return
	var p: Dictionary = parts[sel]
	info.text = "Selected: %s\nhidden: %s   cuts/pegs: %d" % [sel, str(p["hidden"]), p["ops"].size()]

# ---------------------------------------------------------------- edits
func _log(kind: String, extra: Dictionary = {}) -> void:
	var e := {"op": kind, "part": sel}
	e.merge(extra)
	edits.append(e)

func toggle_hidden() -> void:
	if sel == "": return
	var p: Dictionary = parts[sel]
	p["hidden"] = not p["hidden"]
	(p["node"] as Node3D).visible = not p["hidden"]
	_log("hide" if p["hidden"] else "show")
	_update_info()

func delete_part() -> void:
	if sel == "": return
	parts[sel]["hidden"] = true
	(parts[sel]["node"] as Node3D).visible = false
	_log("delete")
	_update_info()

func show_all() -> void:
	for n in parts:
		parts[n]["hidden"] = false
		(parts[n]["node"] as Node3D).visible = true
	_log("show_all")
	_update_info()

func _material_for(col: Color, solid: bool) -> StandardMaterial3D:
	var src: Material = (parts[sel]["mesh"] as MeshInstance3D).get_active_material(0)
	var m: StandardMaterial3D = (src.duplicate() if src is StandardMaterial3D else StandardMaterial3D.new())
	m.albedo_color = col
	if solid:
		m.albedo_texture = null
	return m

func paint_part() -> void:
	if sel == "": return
	var m := _material_for(color_btn.color, solid_check.button_pressed)
	_apply_material(sel, m)
	parts[sel]["color"] = color_btn.color
	_log("paint", {"color": color_btn.color.to_html(false), "solid": solid_check.button_pressed})

func unpaint_part() -> void:
	if sel == "": return
	_apply_material(sel, null)
	parts[sel]["color"] = null
	_log("unpaint")

func _apply_material(n: String, m: Material) -> void:
	var p: Dictionary = parts[n]
	(p["mesh"] as MeshInstance3D).material_override = m
	if p["node"] != p["mesh"]:
		for c in (p["node"] as Node).get_children():
			if c is CSGMesh3D:
				c.material = m

# a part gets a CSG combiner the first time it is cut or given a peg
func _ensure_csg(n: String) -> CSGCombiner3D:
	var p: Dictionary = parts[n]
	if p["node"] != p["mesh"]:
		return p["node"]
	var mi: MeshInstance3D = p["mesh"]
	var comb := CSGCombiner3D.new()
	comb.name = n + "_csg"
	mi.get_parent().add_child(comb)
	comb.transform = mi.transform
	var cm := CSGMesh3D.new()
	cm.mesh = mi.mesh
	cm.material = mi.material_override
	comb.add_child(cm)
	mi.visible = false
	p["node"] = comb
	comb.visible = not p["hidden"]
	return comb

func _place(shape: CSGShape3D, comb: Node3D, size: float) -> void:
	# shape sits at the clicked point, its Y axis along the surface normal
	var local_pos := comb.to_local(hit_pos)
	var up := comb.global_transform.basis.inverse() * hit_nrm
	up = up.normalized()
	var ref := Vector3.RIGHT if absf(up.dot(Vector3.RIGHT)) < 0.9 else Vector3.FORWARD
	var x := ref.cross(up).normalized()
	var z := x.cross(up).normalized()
	shape.transform = Transform3D(Basis(x, up, z), local_pos)

func _size_world() -> float:
	# the size box is in "game mm" where the whole rhino is 1000 -> master unit 1.0 == 10 kit units == 1000 "mm"
	return size_spin.value / 1000.0

func add_cutter() -> void:
	if sel == "" or not has_hit: return
	var comb := _ensure_csg(sel)
	var s := _size_world()
	var b := CSGBox3D.new()
	b.operation = CSGShape3D.OPERATION_SUBTRACTION
	b.size = Vector3(s, s, s)
	comb.add_child(b)
	_place(b, comb, s)
	parts[sel]["ops"].append(b)
	_log("cut_box", {"pos": [hit_pos.x, hit_pos.y, hit_pos.z], "normal": [hit_nrm.x, hit_nrm.y, hit_nrm.z], "size": s})
	_update_info()

func add_hole() -> void:
	if sel == "" or not has_hit: return
	var comb := _ensure_csg(sel)
	var s := _size_world()
	var c := CSGCylinder3D.new()
	c.operation = CSGShape3D.OPERATION_SUBTRACTION
	c.radius = s * 0.5
	c.height = s * 2.0
	c.sides = 24
	comb.add_child(c)
	_place(c, comb, s)
	parts[sel]["ops"].append(c)
	_log("cut_hole", {"pos": [hit_pos.x, hit_pos.y, hit_pos.z], "normal": [hit_nrm.x, hit_nrm.y, hit_nrm.z], "radius": s * 0.5})
	_update_info()

func add_peg() -> void:
	if sel == "" or not has_hit: return
	var comb := _ensure_csg(sel)
	var s := _size_world()
	var c := CSGCylinder3D.new()
	c.operation = CSGShape3D.OPERATION_UNION
	c.radius = s * 0.3
	c.height = s * 1.0
	c.sides = 24
	comb.add_child(c)
	_place(c, comb, s)
	c.position += (comb.global_transform.basis.inverse() * hit_nrm).normalized() * (s * 0.4)   # sticks out of the surface
	parts[sel]["ops"].append(c)
	_log("add_peg", {"pos": [hit_pos.x, hit_pos.y, hit_pos.z], "normal": [hit_nrm.x, hit_nrm.y, hit_nrm.z], "radius": s * 0.3, "length": s})
	_update_info()

func undo_op() -> void:
	if sel == "": return
	var ops: Array = parts[sel]["ops"]
	if ops.is_empty(): return
	var o: Node = ops.pop_back()
	o.queue_free()
	_log("undo")
	_update_info()

func move_part(dir: Vector3) -> void:
	if sel == "": return
	var n: Node3D = parts[sel]["node"]
	n.position += dir * (step_spin.value / 1000.0)
	(parts[sel]["mesh"] as Node3D).position = n.position
	_log("move", {"delta": [dir.x, dir.y, dir.z], "step": step_spin.value})
	_update_box()

func turn_part(axis: Vector3) -> void:
	if sel == "": return
	var n: Node3D = parts[sel]["node"]
	n.rotate(axis, deg_to_rad(5.0))
	(parts[sel]["mesh"] as Node3D).transform = n.transform
	_log("turn", {"axis": [axis.x, axis.y, axis.z], "deg": 5.0})
	_update_box()

func reset_part() -> void:
	if sel == "": return
	var p: Dictionary = parts[sel]
	for o in p["ops"]:
		o.queue_free()
	p["ops"] = []
	_log("reset")
	_update_info()

func save_edits() -> void:
	var out := {"glb": GLB, "edits": edits, "painted": {}, "hidden": []}
	for n in parts:
		if parts[n]["color"] != null:
			out["painted"][n] = (parts[n]["color"] as Color).to_html(false)
		if parts[n]["hidden"]:
			out["hidden"].append(n)
	var path := SAVE_PATH
	var f := FileAccess.open(path, FileAccess.WRITE)
	if f == null:
		path = "user://builder_edits.json"
		f = FileAccess.open(path, FileAccess.WRITE)
	if f != null:
		f.store_string(JSON.stringify(out, "  "))
		f.close()
	info.text = "Saved %d edits to %s" % [edits.size(), ProjectSettings.globalize_path(path)]
	print("BUILDER_SAVED ", ProjectSettings.globalize_path(path))
