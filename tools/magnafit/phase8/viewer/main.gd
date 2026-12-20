extends Node3D
# Isolated review build of the 10-piece Eclipse arm (Phase 8C). Not production, no gameplay code is reused or changed.
# Camera: orbit/zoom with the bench's limits (min distance 2.0 world units, arm scaled by the bench KIT_SCALE 2.25).
const KIT_SCALE := 2.25
const MIN_DIST := 2.0
const MAX_DIST := 30.0
const SNAP_DIST := 0.16
const SNAP_ANG := 28.0
const KIT_SCALE_NOTE := "bench KIT_SCALE"
var REQ := {}
var GROUP := {}
var ORDER := []

var cam: Camera3D
var yaw := 0.6
var pitch := 0.15
var dist := 6.2
var target := Vector3(0, 0.0, 0)
var arm_c := Vector3.ZERO
var pieces := {}          # name -> Node3D pivot
var home := {}            # name -> Transform3D (installed pose)
var installed := {}       # name -> bool
var ghost: Node3D
var picked: Node3D = null
var selected: Node3D = null
var grab_depth := 0.0
var grab_off := Vector3.ZERO
var rot_drag := false
var orig_node: Node3D
var label: Label
var status: Label
var isolate := false
var assembly_root: Node3D

func _ready() -> void:
	var env := Environment.new()
	env.background_mode = Environment.BG_COLOR; env.background_color = Color(0.74, 0.76, 0.80)
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR; env.ambient_light_color = Color(0.82, 0.84, 0.90); env.ambient_light_energy = 0.75
	var we := WorldEnvironment.new(); we.environment = env; add_child(we)
	var key := DirectionalLight3D.new(); key.rotation_degrees = Vector3(-45, -35, 0); key.light_energy = 1.15; add_child(key)
	var fill := DirectionalLight3D.new(); fill.rotation_degrees = Vector3(-20, 150, 0); fill.light_energy = 0.55; add_child(fill)
	cam = Camera3D.new(); cam.fov = 50.0; cam.near = 0.05; cam.far = 200.0; add_child(cam)
	assembly_root = Node3D.new(); assembly_root.scale = Vector3.ONE * KIT_SCALE; add_child(assembly_root)
	_load_info(); _load_pieces(); _load_original(); _build_ui()
	_scatter()
	_update_cam()
	var a := OS.get_cmdline_user_args()
	for i in a.size():
		if a[i] == "--assemble": _assemble()
		if a[i] == "--explode": _explode()
		if a[i] == "--orig": _toggle_orig()
		if a[i] == "--dist": dist = float(a[i + 1]); _update_cam()
		if a[i] == "--yaw": yaw = float(a[i + 1]); _update_cam()
		if a[i] == "--shot": shot_path = a[i + 1]
		if a[i] == "--selftest": _selftest()

func _find_meshes(n: Node, out: Array) -> void:
	if n is MeshInstance3D: out.append(n)
	for c in n.get_children(): _find_meshes(c, out)

func _load_info() -> void:
	var txt := FileAccess.get_file_as_string("res://pieces.json")
	var d: Dictionary = JSON.parse_string(txt)
	for k in d: REQ[k] = d[k]["req"]; GROUP[k] = d[k]["group"]
	var left := d.keys(); var guard := 0
	while left.size() > 0 and guard < 200:
		guard += 1
		for k in left.duplicate():
			var ok := true
			for r in REQ[k]:
				if not ORDER.has(r): ok = false
			if ok: ORDER.append(k); left.erase(k)

func _load_pieces() -> void:
	var ps: PackedScene = load("res://eclipse_body.glb")
	var root: Node3D = ps.instantiate(); add_child(root); var ms := []; _find_meshes(root, ms)
	for m: MeshInstance3D in ms:
		var key := String(m.name).replace("-", "_")
		if not REQ.has(key): continue
		var gt := m.global_transform; m.get_parent().remove_child(m)
		var bb := m.get_aabb(); var c := gt * (bb.position + bb.size * 0.5)
		var piv := Node3D.new(); piv.name = key; assembly_root.add_child(piv)
		piv.transform = Transform3D(Basis.IDENTITY, c)
		piv.add_child(m); m.transform = Transform3D(gt.basis, gt.origin - c)
		# collision for picking
		m.create_trimesh_collision()
		for ch in m.get_children():
			if ch is StaticBody3D: ch.set_meta("piece", key)
		pieces[key] = piv; home[key] = piv.transform; installed[key] = false
	root.queue_free()
	var lo := Vector3(1e9, 1e9, 1e9); var hi := -lo
	for k in home: lo = lo.min(home[k].origin); hi = hi.max(home[k].origin)
	arm_c = (lo + hi) * 0.5; target = arm_c * KIT_SCALE

func _load_original() -> void:
	var ps: PackedScene = load("res://orig_body.glb")
	orig_node = ps.instantiate(); assembly_root.add_child(orig_node)
	orig_node.position = Vector3(1.5, 0, 0); orig_node.visible = false

func _build_ui() -> void:
	var cl := CanvasLayer.new(); add_child(cl)
	var pn := PanelContainer.new(); pn.position = Vector2(8, 8); cl.add_child(pn)
	var vb := VBoxContainer.new(); pn.add_child(vb)
	label = Label.new(); label.text = "ECLIPSE FULL BODY REVIEW (isolated pilot)\nLeft-drag a piece: move it   Right-drag a piece: rotate it freely\nQ / E: roll selected   Wheel: zoom   Drag empty space: orbit   Middle-drag: pan\nDrop a piece near its ghost to snap. Build order: pelvis, abdomen, chest, head, then limbs (cores, joints, then armour)."
	vb.add_child(label)
	var hb := HBoxContainer.new(); vb.add_child(hb)
	for spec in [["Assemble all", "_assemble"], ["Explode", "_explode"], ["Disassemble", "_scatter"], ["Isolate selected (H)", "_toggle_isolate"], ["Compare original", "_toggle_orig"], ["Install next", "_install_next"], ["Frame body", "_frame"]]:
		var b := Button.new(); b.text = spec[0]; b.pressed.connect(Callable(self, spec[1])); b.focus_mode = Control.FOCUS_NONE; hb.add_child(b)
	status = Label.new(); status.position = Vector2(8, 700); cl.add_child(status)
	status.anchor_top = 1.0; status.anchor_bottom = 1.0; status.offset_top = -34; status.offset_left = 10

func _assemble() -> void:
	for k in pieces: pieces[k].transform = home[k]; installed[k] = true
	_refresh()

func _explode() -> void:
	_assemble()
	for k in ORDER:
		var o: Vector3 = home[k].origin - arm_c
		pieces[k].transform = Transform3D(home[k].basis, home[k].origin + Vector3(o.x * 0.9, o.y * 0.35, o.z * 0.9 + 0.1))
		installed[k] = false
	_refresh()

func _scatter() -> void:
	var cols := 10
	var gs := {}
	for k in ORDER: gs[GROUP[k]] = true
	var order2 := []
	for g in gs: for k in ORDER: if GROUP[k] == g: order2.append(k)
	for i in order2.size():
		var k: String = order2[i]; var col := i % cols; var row := i / cols
		pieces[k].transform = Transform3D(Basis.from_euler(Vector3(0.4 * i, 0.9 * i, 0.2 * i)), Vector3(arm_c.x + (col - 4.5) * 0.40, arm_c.y - 0.1 - row * 0.0, arm_c.z + 0.95 - row * 0.45))
		installed[k] = false
	_refresh()

func _install_next() -> void:
	for k in ORDER:
		if not installed[k] and _ready_to_install(k):
			pieces[k].transform = home[k]; installed[k] = true; break
	_refresh()

func _toggle_isolate() -> void: isolate = not isolate; _refresh()
func _toggle_orig() -> void: orig_node.visible = not orig_node.visible
func _frame() -> void: target = arm_c * KIT_SCALE; dist = 6.2; _update_cam()

func _ready_to_install(k: String) -> bool:
	for r in REQ[k]:
		if not installed[r]: return false
	return true

func _refresh() -> void:
	for k in pieces:
		pieces[k].visible = (not isolate) or selected == null or pieces[k] == selected
	var n := 0
	for k in installed: if installed[k]: n += 1
	var nxt := []
	for k in ORDER: if not installed[k] and _ready_to_install(k): nxt.append(k)
	status.text = "Installed %d / %d    Can install now: %s" % [n, ORDER.size(), ", ".join(nxt.slice(0, 6)) if nxt.size() > 0 else "none (complete)"]
	if selected: status.text += "    Selected: " + String(selected.name)

func _update_cam() -> void:
	dist = clampf(dist, MIN_DIST, MAX_DIST)
	var d := Vector3(cos(pitch) * sin(yaw), sin(pitch), cos(pitch) * cos(yaw))
	cam.global_position = target + d * dist; cam.look_at(target, Vector3.UP)

func _pick(pos: Vector2) -> Node3D:
	var from := cam.project_ray_origin(pos); var to := from + cam.project_ray_normal(pos) * 200.0
	var q := PhysicsRayQueryParameters3D.create(from, to)
	var r := get_world_3d().direct_space_state.intersect_ray(q)
	if r.is_empty(): return null
	var col: Object = r.collider
	if col.has_meta("piece"):
		var p: Node3D = pieces[col.get_meta("piece")]
		if p.visible: return p
	return null

func _input(e: InputEvent) -> void:
	if e is InputEventMouseButton:
		var mb := e as InputEventMouseButton
		if mb.button_index == MOUSE_BUTTON_WHEEL_UP and mb.pressed: dist *= 0.9; _update_cam()
		elif mb.button_index == MOUSE_BUTTON_WHEEL_DOWN and mb.pressed: dist *= 1.1; _update_cam()
		elif mb.button_index == MOUSE_BUTTON_LEFT or mb.button_index == MOUSE_BUTTON_RIGHT:
			if mb.pressed:
				if get_viewport().gui_get_hovered_control() != null: return
				picked = _pick(mb.position)
				rot_drag = mb.button_index == MOUSE_BUTTON_RIGHT
				if picked:
					selected = picked; installed[picked.name] = false
					grab_depth = cam.global_position.distance_to(picked.global_position)
					var ray := cam.project_ray_origin(mb.position) + cam.project_ray_normal(mb.position) * grab_depth
					grab_off = picked.global_position - ray
					_make_ghost(String(picked.name)); _refresh()
			else:
				if picked and not rot_drag: _try_snap(picked)
				elif picked and rot_drag: _try_snap(picked)
				picked = null; _clear_ghost()
	elif e is InputEventMouseMotion:
		var mm := e as InputEventMouseMotion
		if picked:
			if rot_drag:
				var ax := cam.global_transform.basis
				picked.global_transform.basis = (Basis(ax.y, mm.relative.x * 0.01) * Basis(ax.x, mm.relative.y * 0.01) * picked.global_transform.basis).orthonormalized()
			else:
				var ray := cam.project_ray_origin(mm.position) + cam.project_ray_normal(mm.position) * grab_depth
				picked.global_position = ray + grab_off
		elif mm.button_mask & MOUSE_BUTTON_MASK_LEFT:
			yaw -= mm.relative.x * 0.008; pitch = clampf(pitch + mm.relative.y * 0.008, -1.5, 1.5); _update_cam()
		elif mm.button_mask & MOUSE_BUTTON_MASK_MIDDLE:
			var b := cam.global_transform.basis
			target += (-b.x * mm.relative.x + b.y * mm.relative.y) * dist * 0.0016; _update_cam()
	elif e is InputEventKey and e.pressed:
		var kc := (e as InputEventKey).keycode
		if kc == KEY_H: _toggle_isolate()
		elif selected and (kc == KEY_Q or kc == KEY_E):
			var s := 1.0 if kc == KEY_Q else -1.0
			selected.global_transform.basis = (Basis(cam.global_transform.basis.z, s * 0.2) * selected.global_transform.basis).orthonormalized()

func _make_ghost(k: String) -> void:
	_clear_ghost()
	if not _ready_to_install(k): return
	ghost = Node3D.new(); assembly_root.add_child(ghost); ghost.transform = home[k]
	var src: Node3D = pieces[k]
	for c in src.get_children():
		if c is MeshInstance3D:
			var m := MeshInstance3D.new(); m.mesh = c.mesh; m.transform = c.transform; ghost.add_child(m)
			var gm := StandardMaterial3D.new(); gm.albedo_color = Color(0.2, 0.9, 0.5, 0.35); gm.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA; gm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
			m.material_override = gm

func _clear_ghost() -> void:
	if ghost: ghost.queue_free(); ghost = null

func _try_snap(p: Node3D) -> void:
	var k := String(p.name)
	if _ready_to_install(k):
		var want: Transform3D = assembly_root.global_transform * home[k]
		var dpos: float = (p.global_position - want.origin).length() / KIT_SCALE
		var ang: float = rad_to_deg((p.global_transform.basis.orthonormalized().inverse() * want.basis.orthonormalized()).get_rotation_quaternion().get_angle())
		if dpos <= SNAP_DIST and ang <= SNAP_ANG:
			p.transform = home[k]; installed[k] = true
	_refresh()

var shot_path := ""
var shot_frames := 0
func _process(_dt: float) -> void:
	if shot_path == "": return
	shot_frames += 1
	if shot_frames == 6:
		get_viewport().get_texture().get_image().save_png(shot_path)
		print("SHOT ", shot_path); get_tree().quit()

func _selftest() -> void:
	var late := "Arm_L_Hand" if pieces.has("Arm_L_Hand") else "Arm_L_Hand"
	var h: Node3D = pieces[late]; h.transform = Transform3D(home[late].basis, home[late].origin + Vector3(0.03, 0, 0)); _try_snap(h)
	print("SELFTEST hand before cuff snaps: ", installed[late], " (expect false)")
	var ok := true
	for k in ORDER:
		var p: Node3D = pieces[k]; p.transform = Transform3D(home[k].basis.rotated(Vector3.UP, 0.15), home[k].origin + Vector3(0.05, -0.02, 0.03)); _try_snap(p)
		if not installed[k]: ok = false; print("SELFTEST failed to install ", k)
	var far: Node3D = pieces["Head_Head_A"]; installed["Head_Head_A"] = false; far.transform = Transform3D(home["Head_Head_A"].basis, home["Head_Head_A"].origin + Vector3(0.9, 0, 0)); _try_snap(far)
	print("SELFTEST too far snaps: ", installed["Head_Head_A"], " (expect false)")
	print("SELFTEST sequence install ok: ", ok, " pieces ", ORDER.size())
