extends Node3D
# PART BUILDER (exp/manufacturing-v2). Pick a kit, click a part, fix it with the buttons. No Blender needed.
# Mouse: left-drag = orbit, left-click = select part (and remember the clicked spot = pink dot), right/middle-drag = pan, wheel = zoom, R = reset view.
# Tools: fill holes, flatten (sculpt flat), add peg, add peg entry (socket, needs a closed part: fill holes first), cut notch, paint, move/turn.
# "Save edits" writes the edit log (docs/v2_phase2a/builder_edits.json); "Export GLB" writes the edited parts (docs/v2_phase2a/builder_export.glb).
const RHINO := "res://assets/kits/rhino_v2/rhino_four_legs_final.glb"
const SAVE_PATH := "res://docs/v2_phase2a/builder_edits.json"
const EXPORT_PATH := "res://docs/v2_phase2a/builder_export.glb"

var cam: Camera3D
var yaw := 0.6
var pitch := -0.25
var dist := 5.0
var pivot := Vector3.ZERO
var root: Node3D
var glb_path := RHINO
var parts: Dictionary = {}   # name -> {"mesh","holder","node","hidden","ops","color"}
var sel := ""
var hit_pos := Vector3.ZERO
var hit_nrm := Vector3.UP
var has_hit := false
var press_pos := Vector2.ZERO
var dragged := false
var edits: Array = []
var box_lines: MeshInstance3D
var marker: MeshInstance3D
var list: ItemList
var info: Label
var color_btn: ColorPickerButton
var step_spin: SpinBox
var size_spin: SpinBox
var peg_r_spin: SpinBox
var peg_l_spin: SpinBox
var solid_check: CheckBox
var kit_opt: OptionButton
var kit_paths: Array[String] = []
var filters := {"L": true, "R": true, "F": true, "B": true}
var is_rhino := true
var filter_row: HBoxContainer

func _ready() -> void:
	_build_world()
	_build_ui()
	var arg := ""
	for a in OS.get_cmdline_user_args():
		if a.begins_with("kit="):
			arg = a.substr(4)
	if arg != "":
		glb_path = arg
	load_kit(glb_path)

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
	cam.far = 500.0
	add_child(cam)
	root = Node3D.new()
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
	marker.mesh = sm
	var mm := StandardMaterial3D.new()
	mm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mm.albedo_color = Color(1, 0.1, 0.8)
	mm.no_depth_test = true
	marker.material_override = mm
	marker.visible = false
	add_child(marker)

func _collect_meshes(n: Node, out: Array) -> void:
	if n is MeshInstance3D:
		out.append(n)
	for c in n.get_children():
		_collect_meshes(c, out)

func load_kit(path: String) -> void:
	glb_path = path
	for c in root.get_children():
		c.queue_free()
	parts.clear()
	edits.clear()
	sel = ""
	has_hit = false
	marker.visible = false
	var ps: PackedScene = load(path)
	if ps == null:
		info.text = "Cannot load " + path
		return
	var inst: Node = ps.instantiate()
	root.add_child(inst)
	is_rhino = path == RHINO
	root.scale = Vector3.ONE * (10.0 if is_rhino else 1.0)
	filter_row.visible = is_rhino
	# kit GLBs carry an 8x8 stub texture: use the real albedo
	var tex: Texture2D = null
	if not is_rhino:
		var kit := path.get_file().split("_")[0]
		var tp := "res://assets/kits/%s/%s_albedo.png" % [kit, kit]
		if ResourceLoader.exists(tp):
			tex = load(tp)
	var meshes: Array = []
	_collect_meshes(inst, meshes)
	var bb := AABB()
	var first := true
	for m in meshes:
		var mi: MeshInstance3D = m
		var nm := String(mi.name)
		while parts.has(nm):
			nm += "_"
		var gx: Transform3D = mi.global_transform
		var holder := Node3D.new()
		holder.name = "H_" + nm
		root.add_child(holder)
		holder.global_transform = gx
		mi.get_parent().remove_child(mi)
		holder.add_child(mi)
		mi.transform = Transform3D.IDENTITY
		if tex != null:
			for s in mi.mesh.get_surface_count():
				var mat: Material = mi.mesh.surface_get_material(s)
				var m2: StandardMaterial3D = (mat.duplicate() if mat is StandardMaterial3D else StandardMaterial3D.new())
				m2.albedo_texture = tex
				m2.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
				mi.mesh.surface_set_material(s, m2)
		mi.create_trimesh_collision()
		mi.name = nm
		parts[nm] = {"mesh": mi, "holder": holder, "node": mi, "hidden": false, "ops": [], "color": null}
		var wb: AABB = holder.global_transform * mi.get_aabb()
		if first:
			bb = wb
			first = false
		else:
			bb = bb.merge(wb)
	inst.queue_free()
	pivot = bb.get_center()
	dist = maxf(0.3, bb.size.length() * 1.2)
	marker.scale = Vector3.ONE * bb.size.length() * 0.01
	_refresh_list()
	_update_cam()
	_update_box()
	info.text = "Loaded %d parts. Click one." % parts.size()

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
			dist = maxf(0.05, dist * 0.9)
			_update_cam()
		elif ev.button_index == MOUSE_BUTTON_WHEEL_DOWN and ev.pressed:
			dist = dist * 1.1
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
			var right: Vector3 = cam.global_transform.basis.x
			var up: Vector3 = cam.global_transform.basis.y
			pivot += (-right * ev.relative.x + up * ev.relative.y) * dist * 0.0015
			_update_cam()
	elif ev is InputEventKey and ev.pressed and ev.keycode == KEY_R:
		yaw = 0.6
		pitch = -0.25
		_update_cam()

func _pick(pos: Vector2) -> void:
	var from: Vector3 = cam.project_ray_origin(pos)
	var to: Vector3 = from + cam.project_ray_normal(pos) * 1000.0
	var q := PhysicsRayQueryParameters3D.create(from, to)
	var r: Dictionary = get_world_3d().direct_space_state.intersect_ray(q)
	if r.is_empty():
		return
	var body: Node = r["collider"]
	var mi: Node = body.get_parent()
	if mi == null or not parts.has(String(mi.name)):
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
	var mi: MeshInstance3D = parts[sel]["mesh"]
	var bb: AABB = mi.get_aabb()
	var xf: Transform3D = (parts[sel]["holder"] as Node3D).global_transform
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
	kit_opt = OptionButton.new()
	kit_paths.append(RHINO)
	kit_opt.add_item("Rhino legs (final)")
	var d := DirAccess.open("res://assets/kits")
	if d != null:
		var dirs: Array = Array(d.get_directories())
		dirs.sort()
		for k in dirs:
			var p := "res://assets/kits/%s/%s_parts_flat.glb" % [k, k]
			if ResourceLoader.exists(p):
				kit_paths.append(p)
				kit_opt.add_item("%s (cut parts)" % k)
	kit_opt.item_selected.connect(func(i: int): load_kit(kit_paths[i]))
	lv.add_child(kit_opt)
	filter_row = HBoxContainer.new()
	lv.add_child(filter_row)
	for k in [["L", "Left"], ["R", "Right"], ["F", "Front"], ["B", "Rear"]]:
		var cb := CheckBox.new()
		cb.text = k[1]
		cb.button_pressed = true
		cb.toggled.connect(func(on: bool):
			filters[k[0]] = on
			_refresh_list())
		filter_row.add_child(cb)
	list = ItemList.new()
	list.custom_minimum_size = Vector2(240, 480)
	list.item_selected.connect(func(i: int): select_part(list.get_item_text(i)))
	lv.add_child(list)
	var right := PanelContainer.new()
	right.anchor_left = 1.0
	right.anchor_right = 1.0
	right.offset_left = -290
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
	_btn(rv, "Show all parts", show_all)
	rv.add_child(HSeparator.new())
	_label(rv, "REPAIR  (click the spot first: pink dot)")
	_btn(rv, "FILL HOLES in this part", fill_holes)
	var br := HBoxContainer.new()
	rv.add_child(br)
	_label(br, "Brush %:")
	size_spin = _spin(br, 1, 100, 25, 1)
	_btn(rv, "FLATTEN here (sculpt flat) - press again for more", flatten_here)
	rv.add_child(HSeparator.new())
	_label(rv, "PEG / ENTRY at the pink dot")
	var pr := HBoxContainer.new()
	rv.add_child(pr)
	_label(pr, "Radius %:")
	peg_r_spin = _spin(pr, 0.5, 30, 6, 0.5)
	_label(pr, "Length %:")
	peg_l_spin = _spin(pr, 1, 60, 12, 0.5)
	_btn(rv, "ADD PEG (sticks out of the surface)", add_peg)
	_btn(rv, "ADD PEG ENTRY (socket, part must be closed)", add_socket)
	_btn(rv, "Cut a box notch (part must be closed)", add_cutter)
	_btn(rv, "Undo last peg/entry/notch", undo_op)
	rv.add_child(HSeparator.new())
	_label(rv, "PAINT")
	color_btn = ColorPickerButton.new()
	color_btn.color = Color(0.8, 0.2, 0.1)
	color_btn.custom_minimum_size = Vector2(0, 26)
	rv.add_child(color_btn)
	solid_check = CheckBox.new()
	solid_check.text = "Solid colour (else tints texture)"
	rv.add_child(solid_check)
	_btn(rv, "Paint part", paint_part)
	_btn(rv, "Remove paint", unpaint_part)
	rv.add_child(HSeparator.new())
	_label(rv, "MOVE / TURN part (step in % of part)")
	var mr := HBoxContainer.new()
	rv.add_child(mr)
	step_spin = _spin(mr, 0.1, 50, 2, 0.1)
	var g := GridContainer.new()
	g.columns = 4
	rv.add_child(g)
	for a in [["X-", Vector3(-1, 0, 0)], ["X+", Vector3(1, 0, 0)], ["Y-", Vector3(0, -1, 0)], ["Y+", Vector3(0, 1, 0)], ["Z-", Vector3(0, 0, -1)], ["Z+", Vector3(0, 0, 1)]]:
		_btn(g, a[0], func(): move_part(a[1]))
	for a in [["Rot X", Vector3.RIGHT], ["Rot Y", Vector3.UP], ["Rot Z", Vector3.BACK]]:
		_btn(g, a[0], func(): turn_part(a[1]))
	_btn(rv, "Reset part (drop all edits)", reset_part)
	rv.add_child(HSeparator.new())
	_btn(rv, "SAVE EDITS (log for Claude)", save_edits)
	_btn(rv, "EXPORT edited parts as GLB", export_glb)

func _label(parent: Node, t: String) -> void:
	var l := Label.new()
	l.text = t
	l.autowrap_mode = TextServer.AUTOWRAP_WORD
	parent.add_child(l)

func _spin(parent: Node, mn: float, mx: float, v: float, st: float) -> SpinBox:
	var s := SpinBox.new()
	s.min_value = mn
	s.max_value = mx
	s.step = st
	s.value = v
	parent.add_child(s)
	return s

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
		if is_rhino:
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
	if sel == "" or not parts.has(sel):
		info.text = "Click a part (in the 3D view or the list)."
		return
	var p: Dictionary = parts[sel]
	var holes := _boundary_edge_count(p["mesh"])
	info.text = "Selected: %s\nopen edges (holes): %d%s\nhidden: %s   pegs/entries/notches: %d" % [sel, holes, "  -> use FILL HOLES" if holes > 0 else "  (closed)", str(p["hidden"]), p["ops"].size()]

# ---------------------------------------------------------------- helpers
func _log(kind: String, extra: Dictionary = {}) -> void:
	var e := {"op": kind, "part": sel}
	e.merge(extra)
	edits.append(e)

func _part_size() -> float:
	var bb: AABB = (parts[sel]["mesh"] as MeshInstance3D).get_aabb()
	var s: Vector3 = bb.size * (parts[sel]["holder"] as Node3D).global_transform.basis.get_scale()
	return maxf(s.x, maxf(s.y, s.z))

func _wkey(v: Vector3) -> Vector3i:
	return Vector3i(roundi(v.x * 20000.0), roundi(v.y * 20000.0), roundi(v.z * 20000.0))

func _boundary_edge_count(mi: MeshInstance3D) -> int:
	var total := 0
	for s in mi.mesh.get_surface_count():
		var a: Array = mi.mesh.surface_get_arrays(s)
		total += _boundary_edges(a).size()
	return total

# returns Array of [wa, wb] directed boundary edges (welded ids)
func _boundary_edges(a: Array) -> Array:
	var v: PackedVector3Array = a[Mesh.ARRAY_VERTEX]
	var idx: PackedInt32Array = a[Mesh.ARRAY_INDEX] if a[Mesh.ARRAY_INDEX] != null else PackedInt32Array()
	if idx.is_empty():
		idx = PackedInt32Array(range(v.size()))
	var wid := {}
	var w := PackedInt32Array()
	w.resize(v.size())
	for i in v.size():
		var k := _wkey(v[i])
		if not wid.has(k):
			wid[k] = wid.size()
		w[i] = wid[k]
	var cnt := {}
	var dir := {}
	for t in range(0, idx.size(), 3):
		for e in 3:
			var x := w[idx[t + e]]
			var y := w[idx[t + (e + 1) % 3]]
			if x == y:
				continue
			var key := Vector2i(mini(x, y), maxi(x, y))
			cnt[key] = cnt.get(key, 0) + 1
			dir[key] = Vector2i(x, y)
	var out: Array = []
	for key in cnt:
		if cnt[key] == 1:
			out.append([dir[key].x, dir[key].y])
	return out

func _rebuild_mesh(mi: MeshInstance3D, arrs: Array) -> void:
	var am := ArrayMesh.new()
	for s in arrs.size():
		am.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrs[s])
		am.surface_set_material(s, mi.mesh.surface_get_material(s))
	mi.mesh = am
	for c in mi.get_children():
		if c is StaticBody3D:
			c.queue_free()
	mi.create_trimesh_collision()
	var p: Dictionary = parts[mi.name]
	if p["node"] != p["mesh"]:
		for c in (p["node"] as Node).get_children():
			if c is CSGMesh3D:
				c.mesh = am
	_update_box()

# ---------------------------------------------------------------- repair
func fill_holes() -> void:
	if sel == "": return
	var mi: MeshInstance3D = parts[sel]["mesh"]
	var out: Array = []
	var loops_total := 0
	for s in mi.mesh.get_surface_count():
		var a: Array = mi.mesh.surface_get_arrays(s)
		var res: Array = _fill_arrays(a)
		out.append(res[0])
		loops_total += res[1]
	_rebuild_mesh(mi, out)
	_log("fill_holes", {"loops": loops_total})
	_update_info()
	info.text += "\nFilled %d holes." % loops_total

func _fill_arrays(a: Array) -> Array:
	var v: PackedVector3Array = a[Mesh.ARRAY_VERTEX]
	var n: PackedVector3Array = a[Mesh.ARRAY_NORMAL] if a[Mesh.ARRAY_NORMAL] != null else PackedVector3Array()
	var uv: PackedVector2Array = a[Mesh.ARRAY_TEX_UV] if a[Mesh.ARRAY_TEX_UV] != null else PackedVector2Array()
	var idx: PackedInt32Array = a[Mesh.ARRAY_INDEX] if a[Mesh.ARRAY_INDEX] != null else PackedInt32Array()
	if idx.is_empty():
		idx = PackedInt32Array(range(v.size()))
	if n.size() != v.size():
		n.resize(v.size())
	if uv.size() != v.size():
		uv.resize(v.size())
	var be: Array = _boundary_edges(a)
	if be.is_empty():
		return [a, 0]
	# welded id -> a representative original vertex
	var wid := {}
	var rep: Array[int] = []
	for i in v.size():
		var k := _wkey(v[i])
		if not wid.has(k):
			wid[k] = rep.size()
			rep.append(i)
	var nxt := {}
	for e in be:
		nxt[e[0]] = e[1]
	var used := {}
	var loops := 0
	for e in be:
		var start: int = e[0]
		if used.has(start):
			continue
		var loop: Array[int] = []
		var cur: int = start
		var guard := 0
		while not used.has(cur) and nxt.has(cur) and guard < 100000:
			used[cur] = true
			loop.append(cur)
			cur = nxt[cur]
			guard += 1
		if cur != start or loop.size() < 3:
			continue
		var c := Vector3.ZERO
		var cuv := Vector2.ZERO
		for w in loop:
			c += v[rep[w]]
			cuv += uv[rep[w]]
		c /= loop.size()
		cuv /= loop.size()
		for i in loop.size():
			var wa: int = loop[i]
			var wb: int = loop[(i + 1) % loop.size()]
			var pa: Vector3 = v[rep[wa]]
			var pb: Vector3 = v[rep[wb]]
			# cap triangle (b, a, centre): opposite direction to the existing edge a->b
			var nn: Vector3 = (pa - pb).cross(c - pb).normalized()
			if nn == Vector3.ZERO:
				continue
			var base := v.size()
			v.append(pb); v.append(pa); v.append(c)
			n.append(nn); n.append(nn); n.append(nn)
			uv.append(cuv); uv.append(cuv); uv.append(cuv)
			idx.append(base); idx.append(base + 1); idx.append(base + 2)
		loops += 1
	var out := a.duplicate()
	out[Mesh.ARRAY_VERTEX] = v
	out[Mesh.ARRAY_NORMAL] = n
	out[Mesh.ARRAY_TEX_UV] = uv
	out[Mesh.ARRAY_INDEX] = idx
	# drop arrays that no longer match in size
	for k in [Mesh.ARRAY_COLOR, Mesh.ARRAY_TANGENT, Mesh.ARRAY_TEX_UV2, Mesh.ARRAY_BONES, Mesh.ARRAY_WEIGHTS]:
		out[k] = null
	return [out, loops]

func flatten_here() -> void:
	if sel == "" or not has_hit: return
	var mi: MeshInstance3D = parts[sel]["mesh"]
	var xf: Transform3D = mi.global_transform
	var inv: Transform3D = xf.affine_inverse()
	var radius: float = _part_size() * size_spin.value / 100.0
	var nrm: Vector3 = hit_nrm.normalized()
	var nl: Vector3 = (inv.basis * nrm).normalized()
	var out: Array = []
	var moved := 0
	for s in mi.mesh.get_surface_count():
		var a: Array = mi.mesh.surface_get_arrays(s)
		var v: PackedVector3Array = a[Mesh.ARRAY_VERTEX]
		var n: PackedVector3Array = a[Mesh.ARRAY_NORMAL]
		for i in v.size():
			var w: Vector3 = xf * v[i]
			var d: float = w.distance_to(hit_pos)
			if d < radius:
				var f: float = 1.0 - d / radius
				var wgt: float = clampf(f * f * 1.6, 0.0, 1.0)
				var sd: float = (w - hit_pos).dot(nrm)
				w -= nrm * sd * wgt
				v[i] = inv * w
				if n.size() == v.size():
					n[i] = n[i].lerp(nl, wgt).normalized()
				moved += 1
		a[Mesh.ARRAY_VERTEX] = v
		if n.size() == v.size():
			a[Mesh.ARRAY_NORMAL] = n
		out.append(a)
	_rebuild_mesh(mi, out)
	_log("flatten", {"pos": [hit_pos.x, hit_pos.y, hit_pos.z], "normal": [nrm.x, nrm.y, nrm.z], "radius": radius, "vertices": moved})
	info.text = "Flattened %d vertices." % moved

# ---------------------------------------------------------------- peg / entry / notch
func _ensure_csg(n: String) -> CSGCombiner3D:
	var p: Dictionary = parts[n]
	if p["node"] != p["mesh"]:
		return p["node"]
	var mi: MeshInstance3D = p["mesh"]
	var comb := CSGCombiner3D.new()
	comb.name = n + "_csg"
	(p["holder"] as Node3D).add_child(comb)
	var cm := CSGMesh3D.new()
	cm.mesh = mi.mesh
	cm.material = mi.material_override
	comb.add_child(cm)
	mi.visible = false
	p["node"] = comb
	comb.visible = not p["hidden"]
	return comb

func _aligned(parent: Node3D, scale_len: float) -> Transform3D:
	var local_pos: Vector3 = parent.to_local(hit_pos)
	var up: Vector3 = (parent.global_transform.basis.inverse() * hit_nrm).normalized()
	var ref := Vector3.RIGHT if absf(up.dot(Vector3.RIGHT)) < 0.9 else Vector3.FORWARD
	var x: Vector3 = ref.cross(up).normalized()
	var z: Vector3 = x.cross(up).normalized()
	return Transform3D(Basis(x, up, z), local_pos)

func add_peg() -> void:
	if sel == "" or not has_hit: return
	var holder: Node3D = parts[sel]["holder"]
	var ps := _part_size()
	var r: float = ps * peg_r_spin.value / 100.0
	var l: float = ps * peg_l_spin.value / 100.0
	var mi := MeshInstance3D.new()
	var cm := CylinderMesh.new()
	cm.top_radius = r * 0.85
	cm.bottom_radius = r
	cm.height = l
	cm.radial_segments = 24
	mi.mesh = cm
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color(0.85, 0.85, 0.9)
	mi.material_override = mat
	holder.add_child(mi)
	var t: Transform3D = _aligned(holder, l)
	t.origin += t.basis.y * (l * 0.5 - l * 0.15)   # a little buried in the surface
	mi.transform = t
	parts[sel]["ops"].append(mi)
	_log("add_peg", {"pos": [hit_pos.x, hit_pos.y, hit_pos.z], "normal": [hit_nrm.x, hit_nrm.y, hit_nrm.z], "radius": r, "length": l})
	_update_info()

func add_socket() -> void:
	if sel == "" or not has_hit: return
	if _boundary_edge_count(parts[sel]["mesh"]) > 0:
		info.text = "This part has holes. Press FILL HOLES first, then add the entry."
		return
	var comb := _ensure_csg(sel)
	var holder: Node3D = parts[sel]["holder"]
	var ps := _part_size()
	var r: float = ps * peg_r_spin.value / 100.0 * 1.08
	var l: float = ps * peg_l_spin.value / 100.0
	var c := CSGCylinder3D.new()
	c.operation = CSGShape3D.OPERATION_SUBTRACTION
	c.radius = r
	c.height = l * 2.0
	c.sides = 24
	comb.add_child(c)
	var t: Transform3D = _aligned(holder, l)
	c.transform = t
	parts[sel]["ops"].append(c)
	_log("add_socket", {"pos": [hit_pos.x, hit_pos.y, hit_pos.z], "normal": [hit_nrm.x, hit_nrm.y, hit_nrm.z], "radius": r, "depth": l})
	_update_info()

func add_cutter() -> void:
	if sel == "" or not has_hit: return
	if _boundary_edge_count(parts[sel]["mesh"]) > 0:
		info.text = "This part has holes. Press FILL HOLES first."
		return
	var comb := _ensure_csg(sel)
	var holder: Node3D = parts[sel]["holder"]
	var s: float = _part_size() * size_spin.value / 100.0
	var b := CSGBox3D.new()
	b.operation = CSGShape3D.OPERATION_SUBTRACTION
	b.size = Vector3(s, s, s)
	comb.add_child(b)
	b.transform = _aligned(holder, s)
	parts[sel]["ops"].append(b)
	_log("cut_box", {"pos": [hit_pos.x, hit_pos.y, hit_pos.z], "normal": [hit_nrm.x, hit_nrm.y, hit_nrm.z], "size": s})
	_update_info()

func undo_op() -> void:
	if sel == "": return
	var ops: Array = parts[sel]["ops"]
	if ops.is_empty(): return
	var o: Node = ops.pop_back()
	o.queue_free()
	_log("undo")
	_update_info()

# ---------------------------------------------------------------- misc edits
func toggle_hidden() -> void:
	if sel == "": return
	var p: Dictionary = parts[sel]
	p["hidden"] = not p["hidden"]
	(p["holder"] as Node3D).visible = not p["hidden"]
	_log("hide" if p["hidden"] else "show")
	_update_info()

func show_all() -> void:
	for n in parts:
		parts[n]["hidden"] = false
		(parts[n]["holder"] as Node3D).visible = true
	_log("show_all")
	_update_info()

func paint_part() -> void:
	if sel == "": return
	var mi: MeshInstance3D = parts[sel]["mesh"]
	var src: Material = mi.mesh.surface_get_material(0)
	var m: StandardMaterial3D = (src.duplicate() if src is StandardMaterial3D else StandardMaterial3D.new())
	m.albedo_color = color_btn.color
	if solid_check.button_pressed:
		m.albedo_texture = null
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

func move_part(dir: Vector3) -> void:
	if sel == "": return
	var h: Node3D = parts[sel]["holder"]
	h.global_position += dir * _part_size() * step_spin.value / 100.0
	_log("move", {"delta": [dir.x, dir.y, dir.z], "step_pct": step_spin.value})
	_update_box()

func turn_part(axis: Vector3) -> void:
	if sel == "": return
	var h: Node3D = parts[sel]["holder"]
	h.rotate(axis, deg_to_rad(5.0))
	_log("turn", {"axis": [axis.x, axis.y, axis.z], "deg": 5.0})
	_update_box()

func reset_part() -> void:
	if sel == "": return
	var p: Dictionary = parts[sel]
	for o in p["ops"]:
		o.queue_free()
	p["ops"] = []
	_log("reset_ops_only")
	_update_info()

# ---------------------------------------------------------------- save / export
func save_edits() -> void:
	var out := {"source": glb_path, "edits": edits, "painted": {}, "hidden": []}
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

func export_glb() -> void:
	var tmp := Node3D.new()
	add_child(tmp)
	var count := 0
	for n in parts:
		var p: Dictionary = parts[n]
		if p["hidden"]:
			continue
		var mi: MeshInstance3D = p["mesh"]
		var holder: Node3D = p["holder"]
		var m := MeshInstance3D.new()
		m.name = String(n)
		var mesh: Mesh = mi.mesh
		if p["node"] != p["mesh"] and p["node"].has_method("bake_static_mesh"):
			var baked: Mesh = (p["node"] as CSGShape3D).bake_static_mesh()
			if baked != null:
				mesh = baked
		m.mesh = mesh
		m.material_override = mi.material_override
		tmp.add_child(m)
		m.transform = root.global_transform.affine_inverse() * holder.global_transform
		for o in p["ops"]:
			if o is MeshInstance3D:
				var pm := MeshInstance3D.new()
				pm.name = String(n) + "_peg"
				pm.mesh = o.mesh
				pm.material_override = o.material_override
				tmp.add_child(pm)
				pm.transform = root.global_transform.affine_inverse() * (o as Node3D).global_transform
		count += 1
	var doc := GLTFDocument.new()
	var st := GLTFState.new()
	var err := doc.append_from_scene(tmp, st)
	var path := EXPORT_PATH
	if err == OK:
		err = doc.write_to_filesystem(st, ProjectSettings.globalize_path(path))
	tmp.queue_free()
	info.text = "Exported %d parts to %s (err %d)" % [count, ProjectSettings.globalize_path(path), err]
	print("BUILDER_EXPORTED ", err, " ", count)
