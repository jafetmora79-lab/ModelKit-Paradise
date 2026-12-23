class_name Kit
extends Node3D
## One buildable model kit, built the way real kits are: in sub-assemblies.
##
## A kit is two glTF files with identical part names:
##   * the ASSEMBLED model - every part's final (target) transform
##   * the FLAT parts sheet - every part's starting place on the tray
##
## Parts are grouped into MODULES (head, tail, pods, each leg, body - see module_name()).
## 1. Drag a part from the tray onto its module's build pad; it snaps into place.
## 2. When all parts of a module are in, the module becomes ONE unit you can carry.
## 3. Drag the unit onto the wolf's blueprint; it snaps into its final place.
## The body is the frame: it is built directly on the stage (no carrying step).

signal part_placed(part_name: String, placed_count: int, total: int)
signal module_completed(module_name: String)
signal module_attached(module_name: String, attached_count: int, module_total: int)
signal kit_completed

const SNAP_DISTANCE := 0.9       # world units: release this close to snap
const SNAP_SCREEN_PX := 70.0     # ...or this close on screen (depth is forgiven)...
const SNAP_FAR := 14.0           # ...as long as the real distance is under this
const SNAP_FAR_UNIT := 26.0      # carried modules sit on a pad far in front of the wolf, so forgive much more depth
## Build styles. tol: degrees of orientation error that still seats the piece. pull_px: screen radius where the magnet starts.
## rot_rate/pos_rate: how strongly the magnet turns/pulls the held piece. auto_seat: seats by itself once aligned.
## tumble: how far a finished sub-assembly is left turned on the bench (0 = never).
const PRESETS := {
	"casual": {"label": "Casual", "tol": 50.0, "pull_px": 320.0, "rot_rate": 9.0, "pos_rate": 7.0, "auto_seat": true, "tumble": 0.0},
	"hobbyist": {"label": "Hobbyist", "tol": 30.0, "pull_px": 200.0, "rot_rate": 4.0, "pos_rate": 3.0, "auto_seat": false, "tumble": 30.0},
	"expert": {"label": "Expert", "tol": 14.0, "pull_px": 90.0, "rot_rate": 0.8, "pos_rate": 0.0, "auto_seat": false, "tumble": 60.0},
}
const PRESET_ORDER := ["casual", "hobbyist", "expert"]
var preset := "hobbyist"
signal auto_seated(n: Node3D)
signal connected(kind: String, what: String)
const GHOST_DISTANCE := 2.5      # preview the target when this close
const MIN_PICK_SIZE := 0.25      # thin plates still get a grabbable box
const PAD_Z := -9.0              # build pads sit in a row in front of the stage
const PAD_GAP := 1.6
const PAD_ORDER := ["Head", "Tail", "Pod L", "Pod R", "Front Leg L", "Front Leg R", "Hind Leg L", "Hind Leg R"]

class Mod:
	var name := ""
	var part_names: Array[String] = []
	var placed_count := 0
	var in_place := false          # built straight on the stage, no carrying
	var center := Vector3.ZERO     # final centre of the whole module
	var size := Vector3.ZERO
	var pad_pos := Vector3.ZERO    # centre of its build pad
	var unit: Node3D = null        # exists once every part is in
	var attached := false
	var label: Label3D = null

	func complete() -> bool:
		return placed_count == part_names.size()

var parts: Dictionary = {}        # String -> MeshInstance3D
var targets: Dictionary = {}      # String -> Transform3D (FINAL pose, global)
var tray_xf: Dictionary = {}      # String -> Transform3D (start pose on the tray)
var placed: Dictionary = {}       # String -> bool
var mod_of: Dictionary = {}       # String -> Mod
var modules: Array[Mod] = []
var tray_bounds := AABB()
var pads_center := Vector3(4, 2, PAD_Z)
var pads_width := 30.0
var def: Dictionary = {}
var bounds := AABB(Vector3(-45, 0.0, -28), Vector3(110, 32, 45))   # carried things stay inside

var _reference: Node3D
var _ref_meshes: Dictionary = {}  # String -> MeshInstance3D (the blueprint copy of each part)
var _bp_mat: StandardMaterial3D
var _hi_mat: StandardMaterial3D
var _drag: Node3D
var _cam: Camera3D
var _grab_offset := Vector3.ZERO
var last_snap_fail := ""
## --- physical workflow (box, bags, runners on the mat, prepared-parts tray). Off = the classic flow.
var workflow := false
var physical := false                 # physical workbench: Workbench owns every object; nothing is step-locked
var work_spot := Vector3.ZERO         # workflow: where every module (the body too) is assembled, on the same mat as the prepared parts
var flat_layout := false
var runner_nodes: Dictionary = {}     # runner key -> Node3D (frame, gates, labels)
var runner_parts: Dictionary = {}     # runner key -> Array[String]
var runner_open: Dictionary = {}      # runner key -> bool (bag torn open, runner on the mat)
var prep_origin := Vector3(12, 0.25, -1)
var prep_slot: Dictionary = {}        # part -> slot index in the prepared-parts tray
var step_gate: Mod = null             # workflow: the module of the manual page the player is on
var prep_ahead := false               # experienced players may clip pieces of later steps
var hand_mode := true              # true: pick up, turn it in your hand, push it on. false: old drag-and-drop snap
var _hand_d := 20.0                # distance of the held piece from the camera (along the view axis)
var _hand_user_d := 20.0
var _present_tw: Tween
var _want := Vector3.ZERO           # where the hand wants the held piece (before the magnet)
var _hold_t := 0.0                 # seconds spent aligned and in place (casual auto-seat)
var _last_turn := -10.0            # time of the last manual rotation (magnet backs off while you turn)
var _sfx: Dictionary = {}
var _sfx_player: AudioStreamPlayer
var _quiet := false                # auto-build: do not tumble finished units
var _ghost_ok_mat: StandardMaterial3D
signal align_changed(deg: float, ready: bool)
var _ghost: MeshInstance3D
var _highlighted: Mod
var _tweens: Dictionary = {}
var cut: Dictionary = {}          # String -> bool (clipped off the sprue)
var _albedo_img: Image
var runner_color: Dictionary = {}  # runner key -> Color (moulded plastic colour)
var studio_painted := false        # Paint It Myself: every module was painted at the booth, parts show their original finish
var plastic_mode: bool:
	get:
		return workflow and flat_layout and not prepainted and not studio_painted   # unpainted parts show their runner's plastic colour until painted
var prepainted := false            # chosen before the box is opened: parts come moulded in their final colours
var _gates: Dictionary = {}       # String -> Array[MeshInstance3D]
var guided := true                # manual mode: only the current step's parts can be used
var _lock_mat: StandardMaterial3D
var _snip_player: AudioStreamPlayer
const STEP_ORDER := ["Body", "Head", "Front Leg L", "Front Leg R", "Hind Leg L", "Hind Leg R", "Tail", "Pod L", "Pod R"]
signal gate_clipped(key: String)
signal part_cut(part_name: String)
signal paint_changed()
var sticker_scene: PackedScene
var _time := 0.0
var _num_labels := {}             # part -> Label3D (sprue number, hidden once clipped)
var marker_data: Array = []       # [{a, b, p, r, d}] joints (Blender axes)
var _markers: Array = []          # [{a, b, na, nb}]
signal step_changed()      # String -> Tween (a part's snap animation)


func setup(assembled_scene: PackedScene, flat_scene: PackedScene, tray_anchor: Vector3) -> void:
	# 1. Reference assembly: final transforms, kept as a faint blueprint.
	var ref := assembled_scene.instantiate() as Node3D
	ref.name = "Reference"
	add_child(ref)
	for mi in _meshes(ref):
		targets[String(mi.name)] = mi.global_transform
		_ref_meshes[String(mi.name)] = mi
	_bp_mat = _unshaded(Color(0.45, 0.75, 1.0, 0.13))
	_bp_mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	_hi_mat = _unshaded(Color(0.2, 1.0, 1.0, 0.55))
	_hi_mat.no_depth_test = true
	_ghost_ok_mat = _unshaded(Color(0.3, 1.0, 0.4, 0.6))
	_ghost_ok_mat.no_depth_test = true
	for k in _ref_meshes:
		var rm := _ref_meshes[k] as MeshInstance3D
		rm.material_override = _bp_mat
		rm.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_reference = ref

	# 2. Tray: the flat sheet, lower-left corner at tray_anchor.
	var tray := flat_scene.instantiate() as Node3D
	tray.name = "TrayImport"
	add_child(tray)
	var flat := _meshes(tray)
	var tb := _combined_aabb(flat)
	flat_layout = def.has("layout")
	if not flat_layout:
		tray.position += tray_anchor - tb.position
		tray_bounds = AABB(tray_anchor, tb.size)

	# 3. Parts: reparent under the kit (keeping pose), add pick boxes.
	var absorbed := PartMerge.map_for(String(def.get("id", "")))      # tiny decorative parts live inside their neighbour
	var absorbed_mi := {}
	for mi in flat:
		if absorbed.has(String(mi.name)):
			absorbed_mi[String(mi.name)] = mi
	for mi in flat:
		var key := String(mi.name)
		if absorbed.has(key):
			continue
		if not targets.has(key):
			push_warning("Kit: part '%s' is on the tray but not in the assembly - skipped" % key)
			continue
		mi.reparent(self, true)
		if flat_layout:
			mi.global_transform = _flat_pose(mi, tray_anchor, def["layout"][key], def.get("orient", {}).get(key, Basis()), float(def.get("parting", {}).get(key, 0.75)))
		var kids := absorbed.keys().filter(func(c): return absorbed[c] == key and absorbed_mi.has(c) and targets.has(c))
		if not kids.is_empty():
			mi.mesh = _merged_mesh(mi.mesh, kids.map(func(c): return [(absorbed_mi[c] as MeshInstance3D).mesh, (targets[key] as Transform3D).affine_inverse() * (targets[c] as Transform3D)]))
		_apply_albedo(mi)
		parts[key] = mi
		placed[key] = false
		tray_xf[key] = mi.global_transform
		_add_pick_body(mi)
	for c in absorbed:
		targets.erase(c)
	tray.queue_free()
	if flat_layout:
		var bb := AABB()
		var first := true
		for k in parts:
			var b := (tray_xf[k] as Transform3D) * (parts[k] as MeshInstance3D).get_aabb()
			bb = b if first else bb.merge(b)
			first = false
		tray_bounds = bb

	_build_modules()
	await _build_sprue()
	_build_markers()
	_build_stickers()

	# 4. The ghost shows where a held part goes.
	_ghost = MeshInstance3D.new()
	_ghost.name = "Ghost"
	_ghost.material_override = _hi_mat
	_ghost.visible = false
	add_child(_ghost)


## The part's own surfaces plus the absorbed parts' surfaces moved into its local space: geometry, UVs, normals and
## materials are copied untouched, only positions/normals are re-expressed relative to the new owner.
static func _merged_mesh(base: Mesh, extra: Array) -> ArrayMesh:
	var am := ArrayMesh.new()
	var sources := [[base, Transform3D.IDENTITY]] + extra
	for src in sources:
		var m: Mesh = src[0]
		var xf: Transform3D = src[1]
		var nb := xf.basis.inverse().transposed()
		for s in m.get_surface_count():
			var arr := m.surface_get_arrays(s)
			if xf != Transform3D.IDENTITY:
				var v: PackedVector3Array = arr[Mesh.ARRAY_VERTEX]
				for i in v.size():
					v[i] = xf * v[i]
				arr[Mesh.ARRAY_VERTEX] = v
				if arr[Mesh.ARRAY_NORMAL] != null:
					var n: PackedVector3Array = arr[Mesh.ARRAY_NORMAL]
					for i in n.size():
						n[i] = (nb * n[i]).normalized()
					arr[Mesh.ARRAY_NORMAL] = n
				if arr[Mesh.ARRAY_TANGENT] != null:
					var tg: PackedFloat32Array = arr[Mesh.ARRAY_TANGENT]
					for i in range(0, tg.size(), 4):
						var tv := (xf.basis * Vector3(tg[i], tg[i + 1], tg[i + 2])).normalized()
						tg[i] = tv.x
						tg[i + 1] = tv.y
						tg[i + 2] = tv.z
					arr[Mesh.ARRAY_TANGENT] = tg
			am.add_surface_from_arrays(m.surface_get_primitive_type(s), arr)
			am.surface_set_material(am.get_surface_count() - 1, m.surface_get_material(s))
	return am


var _albedo_tex: Texture2D
var _albedo_mat: Material
const SOLID_INSIDE := []   # legacy kits (def["solid_inside"]) get plastic insides and flat caps (see solid_inside.gd); MagnaFit kits carry their own INT_ interior surfaces


## Kits made from a textured Meshy model: show the ORIGINAL texture (lossless import, mipmaps, anisotropic filtering).
func _apply_albedo(mi: MeshInstance3D) -> void:
	var path: String = def.get("albedo", "")
	if path == "":
		return
	if _albedo_tex == null:
		ModelView.KitPacks.need(path.get_base_dir().get_file())
		_albedo_tex = load(path)
		if bool(def.get("solid_inside", false)) or SOLID_INSIDE.has(String(def.get("id", ""))):
			_albedo_mat = SolidInside.make_material(_albedo_tex)
		else:
			var sm := StandardMaterial3D.new()
			sm.albedo_texture = _albedo_tex
			sm.roughness = 0.85
			sm.cull_mode = BaseMaterial3D.CULL_DISABLED   # safety net: a part can never look open/see-through
			sm.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
			_albedo_mat = sm
	if bool(def.get("solid_inside", false)) or SOLID_INSIDE.has(String(def.get("id", ""))):
		mi.mesh = SolidInside.cap_mesh(mi.mesh)
	for i in mi.mesh.get_surface_count():
		var sm := mi.mesh.surface_get_material(i)
		if sm != null and sm.resource_name.begins_with("INT_"):
			continue                       # MagnaFit interior surface: keeps its own dark moulded-plastic material
		mi.set_surface_override_material(i, _albedo_mat)


# ---------------------------------------------------------------- modules

static func module_name(n: String) -> String:
	var side := ""
	for t in n.split("_"):
		if t == "L" or t == "R":
			side = t
	if _has_prefix(n, ["Head", "Neck"]):
		return "Head"
	if n.begins_with("Pod_"):
		return "Pod " + side
	if n.begins_with("Tail"):
		return "Tail"
	if _has_prefix(n, ["Leg_Front", "Armor_Front", "Armor_Pauldron"]):
		return "Front Leg " + side
	if _has_prefix(n, ["Leg_Hind", "Armor_Hind", "Armor_Thigh"]):
		return "Hind Leg " + side
	return "Body"


func _module_of(k: String) -> String:
	return def["module_fn"].call(k) if def.has("module_fn") else module_name(k)


func paint_steps() -> Array:
	return def.get("paint_steps", PAINT_STEPS)


static func _has_prefix(n: String, prefixes: Array) -> bool:
	for p in prefixes:
		if n.begins_with(p):
			return true
	return false


func _build_modules() -> void:
	var by_name := {}
	for k in parts:
		var nm := _module_of(k)
		if not by_name.has(nm):
			var m := Mod.new()
			m.name = nm
			by_name[nm] = m
			modules.append(m)
		var mod := by_name[nm] as Mod
		mod.part_names.append(k)
		mod_of[k] = mod
	# final bounds of every module
	for m in modules:
		var box := AABB()
		var first := true
		for k in m.part_names:
			var b := (targets[k] as Transform3D) * (parts[k] as MeshInstance3D).get_aabb()
			box = b if first else box.merge(b)
			first = false
		m.center = box.get_center()
		m.size = box.size
		m.in_place = (m.name == "Body") and not workflow   # workflow: even the body is built on the work mat, then carried to the stand
		m.part_names.sort()
	# lay the carried modules out in a row of pads (screen-left is +X, so the row runs toward -X)
	var ordered: Array[Mod] = []
	for nm in def.get("pad_order", PAD_ORDER):
		if by_name.has(nm):
			ordered.append(by_name[nm])
	for m in modules:
		if not m.in_place and not ordered.has(m):
			ordered.append(m)
	var total_w := 0.0
	for m in ordered:
		total_w += maxf(m.size.x, 2.5) + PAD_GAP
	pads_width = total_w
	var cum := 0.0
	for m in ordered:
		var w := maxf(m.size.x, 2.5) + PAD_GAP
		m.pad_pos = Vector3(pads_center.x + total_w / 2.0 - (cum + w / 2.0), m.size.y / 2.0 + 0.25, PAD_Z)
		cum += w
		if workflow:
			m.pad_pos = Vector3(work_spot.x, m.size.y / 2.0 + 0.25, work_spot.z)
			continue   # physical workflow: no pads or floating labels, everything is built on the work mat
		var pad := MeshInstance3D.new()
		var pb := BoxMesh.new()
		pb.size = Vector3(w - 0.4, 0.12, maxf(m.size.z, 2.0) + 1.0)
		pad.mesh = pb
		var pm := StandardMaterial3D.new()
		pm.albedo_color = Color(0.15, 0.18, 0.22)
		pm.roughness = 0.6
		pad.material_override = pm
		pad.position = Vector3(m.pad_pos.x, 0.06, PAD_Z)
		pad.name = "Pad_" + m.name.replace(" ", "")
		add_child(pad)
		_make_label(m, Vector3(m.pad_pos.x, 0.9, PAD_Z - maxf(m.size.z, 2.0) / 2.0 - 1.6))
	for m in modules:
		if m.in_place:
			m.pad_pos = m.center
			if not workflow:
				_make_label(m, m.center + Vector3(0, m.size.y / 2.0 + 3.5, 0))
	for m in modules:
		_update_label(m)


func _make_label(m: Mod, pos: Vector3) -> void:
	var l := Label3D.new()
	l.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	l.no_depth_test = true
	l.pixel_size = 0.012
	l.font_size = 52
	l.outline_size = 12
	l.position = pos
	l.name = "Label_" + m.name.replace(" ", "")
	add_child(l)
	m.label = l


func _update_label(m: Mod) -> void:
	if m.label == null:
		return
	if m.attached:
		m.label.text = "%s\nDONE" % m.name
		m.label.modulate = Color(0.5, 1.0, 0.6)
	elif m.complete():
		m.label.text = "%s\nCARRY TO MODEL" % m.name
		m.label.modulate = Color(1.0, 0.85, 0.3)
	else:
		m.label.text = "%s\n%d / %d" % [m.name, m.placed_count, m.part_names.size()]
		m.label.modulate = Color(1, 1, 1)


## Where a part goes while its module is being built (the pad, or the stage for the body).
func piece_target(key: String) -> Transform3D:
	var t: Transform3D = targets[key]
	var m := mod_of[key] as Mod
	t.origin += m.pad_pos - m.center
	return t


# ---------------------------------------------------------------- queries

func total() -> int:
	return parts.size()


func placed_count() -> int:
	var n := 0
	for k in placed:
		if placed[k]:
			n += 1
	return n


func module_total() -> int:
	return modules.size()


func attached_count() -> int:
	var n := 0
	for m in modules:
		if m.attached:
			n += 1
	return n


func is_complete() -> bool:
	return module_total() > 0 and attached_count() == module_total()


func is_dragging() -> bool:
	return _drag != null


func dragged() -> Node3D:
	return _drag


func part_center(mi: MeshInstance3D) -> Vector3:
	return mi.global_transform * mi.get_aabb().get_center()


## Centre of whatever is being carried (a part, or a finished module unit).
func subject_center(n: Node3D) -> Vector3:
	return part_center(n as MeshInstance3D) if n is MeshInstance3D else n.global_position


## Where that thing wants to go.
func subject_target_center(n: Node3D) -> Vector3:
	if n is MeshInstance3D:
		var key := String(n.name)
		return piece_target(key) * (n as MeshInstance3D).get_aabb().get_center()
	return (_mod_of_unit(n)).center


func subject_distance(n: Node3D) -> float:
	return subject_center(n).distance_to(subject_target_center(n))


func target_center(part_name: String) -> Vector3:
	return piece_target(part_name) * (parts[part_name] as MeshInstance3D).get_aabb().get_center()


func part_distance(mi: MeshInstance3D) -> float:
	return subject_distance(mi)


## Distance of a part from its FINAL place in the finished model.
func final_distance(mi: MeshInstance3D) -> float:
	var key := String(mi.name)
	return part_center(mi).distance_to((targets[key] as Transform3D) * mi.get_aabb().get_center())


func describe_target(n: Node3D) -> String:
	if n is MeshInstance3D:
		var m := mod_of[String(n.name)] as Mod
		return "on the body (see the cyan ghost)" if m.in_place else "on the %s pad (cyan ghost)" % m.name
	return "onto the model - the %s part is highlighted on the blueprint" % _mod_of_unit(n).name


func module_name_of(n: Node3D) -> String:
	return mod_of[String(n.name)].name if n is MeshInstance3D else _mod_of_unit(n).name


# ---------------------------------------------------------------- picking / dragging

## The part or finished unit under the cursor (not yet placed / attached), or null.
func pick(cam: Camera3D, screen_pos: Vector2) -> Node3D:
	var from := cam.project_ray_origin(screen_pos)
	var to := from + cam.project_ray_normal(screen_pos) * 500.0
	var query := PhysicsRayQueryParameters3D.create(from, to)
	query.collision_mask = 1
	var hit := get_world_3d().direct_space_state.intersect_ray(query)
	if hit.is_empty():
		return null
	var n := (hit["collider"] as Node).get_parent() as Node3D
	if n == null:
		return null
	if n is MeshInstance3D:
		return null if placed.get(String(n.name), true) else n
	if n.has_meta("module"):
		return null if _mod_of_unit(n).attached else n
	return null


## Picking a flat piece up off the tray: it comes up turned roughly the right way round (tilted by the build style).
func _present_in_hand(mi: MeshInstance3D) -> void:
	var key := String(mi.name)
	var tilt := float(PRESETS[preset]["tumble"])
	var rng := RandomNumberGenerator.new()
	rng.seed = hash(key)
	var ax := Vector3(rng.randf_range(-1, 1), rng.randf_range(-1, 1), rng.randf_range(-1, 1)).normalized()
	var want := (Basis(ax, deg_to_rad(tilt)) * target_basis(mi)).orthonormalized()
	var from := mi.global_transform.basis.orthonormalized().get_rotation_quaternion()
	var to := want.get_rotation_quaternion()
	var prev := [from]
	if _present_tw != null and _present_tw.is_valid():
		_present_tw.kill()
	var tw := create_tween()
	_present_tw = tw
	tw.tween_method(func(t: float):
		if not is_instance_valid(mi) or placed.get(key, false):
			return
		var q := from.slerp(to, t)
		var r := Basis(q) * Basis(prev[0] as Quaternion).inverse()
		prev[0] = q
		var c := subject_center(mi)
		var xf := mi.global_transform
		xf.basis = (r * xf.basis).orthonormalized()
		xf.origin = c + r * (xf.origin - c)
		mi.global_transform = xf, 0.0, 1.0, 0.3)


## Manufacturing V2 connector check (cheap maths, no mesh collision): a held piece whose joint has a real connector
## (marker "v2": dpeg / dual / tab / pin) must point its peg along the socket axis (tilt) and, for a keyed D peg, match the key
## roll. Dual pegs and tabs are rigid, so their shared insertion direction is the same tilt test. Returns {"ok", "msg", "tilt", "roll"}.
func connector_fit(n: Node3D) -> Dictionary:
	var res := {"ok": true, "msg": "", "tilt": 0.0, "roll": 0.0}
	if not (n is MeshInstance3D):
		return res
	for d in marker_data:
		if String(d["a"]) != String(n.name) or not d.has("v2"):
			continue
		var db: Array = d["d"]
		var ax := Vector3(db[0], db[2], -db[1]).normalized()
		var q := (n.global_transform.basis.orthonormalized() * target_basis(n).inverse()).get_rotation_quaternion()
		if q.w < 0.0:
			q = Quaternion(-q.x, -q.y, -q.z, -q.w)
		var tilt := rad_to_deg(ax.angle_to(Basis(q) * ax))
		var roll := rad_to_deg(2.0 * atan2(Vector3(q.x, q.y, q.z).dot(ax), q.w))
		res["tilt"] = tilt
		res["roll"] = roll
		var kind := String(d["v2"])
		if tilt > tol_deg() * 0.8:
			res["ok"] = false
			res["msg"] = "The %s has to point into the socket - turn the piece so the peg faces it (%d deg off)" % ["pegs" if kind == "dual" else "connector", int(tilt)]
		elif kind == "dpeg" and absf(roll) > tol_deg() * 0.6:
			res["ok"] = false
			res["msg"] = "The key flat does not match - roll the piece until the flat side lines up (%d deg off)" % int(absf(roll))
		elif kind == "dual" and absf(roll) > tol_deg() * 0.8:
			res["ok"] = false
			res["msg"] = "Both pegs must line up with their holes - roll the piece (%d deg off)" % int(absf(roll))
		break
	return res


func tol_deg() -> float:
	return float(PRESETS[preset]["tol"])


func set_preset(id: String) -> void:
	if PRESETS.has(id):
		preset = id


func begin_drag(n: Node3D, cam: Camera3D, screen_pos: Vector2) -> void:
	_hold_t = 0.0
	_drag = n
	_cam = cam
	hide_hint()
	_refresh_markers()
	var c := subject_center(n)
	var plane := Plane(-cam.global_transform.basis.z, c)
	var hit = plane.intersects_ray(cam.project_ray_origin(screen_pos), cam.project_ray_normal(screen_pos))
	_grab_offset = c - (hit if hit != null else c)
	_hand_d = (c - cam.global_position).dot(-cam.global_transform.basis.z)
	_hand_user_d = _hand_d
	if flat_layout and hand_mode and n is MeshInstance3D and cut.get(String(n.name), false):
		_present_in_hand(n as MeshInstance3D)


func update_drag(cam: Camera3D, screen_pos: Vector2) -> void:
	if _drag == null:
		return
	_cam = cam
	var c := subject_center(_drag)
	var fwd := -cam.global_transform.basis.z
	if hand_mode:
		# near the spot where it goes, the hand depth slides to the real depth so a piece can be pushed on in one view
		var tc := subject_target_center(_drag)
		var sd := _screen_distance(cam, c, tc)
		var td := (tc - cam.global_position).dot(fwd)
		_hand_d = lerpf(_hand_user_d, td, smoothstep(220.0, 60.0, sd)) if td > 0.5 else _hand_user_d
	else:
		_hand_d = (c - cam.global_position).dot(fwd)
	var plane := Plane(fwd, cam.global_position + fwd * _hand_d)
	var ro := cam.project_ray_origin(screen_pos)
	var hit = plane.intersects_ray(ro, cam.project_ray_normal(screen_pos))
	if hit == null:
		return
	var want: Vector3 = (hit as Vector3) + _grab_offset * (0.0 if hand_mode and _hand_d != _hand_user_d else 1.0)
	_want = want.clamp(bounds.position, bounds.end)   # never let a piece fly off into space
	_apply_hold(0.016)


## 0..1: how strongly the magnet grips the held piece (0 far away = completely free).
func _magnet(n: Node3D) -> float:
	if not hand_mode or _cam == null:
		return 0.0
	var tc := subject_target_center(n)
	var sd := _screen_distance(_cam, _want, tc)
	var px := float(PRESETS[preset]["pull_px"])
	if sd == INF or subject_target_center(n).distance_to(_want) > _far(n):
		return 0.0
	return smoothstep(px, px * 0.25, sd)


func _apply_hold(dt: float) -> void:
	if _drag == null:
		return
	var n := _drag
	var c := subject_center(n)
	var m := _magnet(n)
	var goal := _want
	if m > 0.0:
		var pr := float(PRESETS[preset]["pos_rate"])
		goal = _want.lerp(subject_target_center(n), clampf(m * pr / 8.0, 0.0, 0.9))
		# the magnet turns the piece only once you are near; it backs off while you are actively turning it
		var rr := float(PRESETS[preset]["rot_rate"]) * m * (0.25 if _time - _last_turn < 0.25 else 1.0)
		if rr > 0.0 and align_angle_deg(n) < 120.0:
			var q := n.global_transform.basis.orthonormalized().get_rotation_quaternion()
			var to := target_basis(n).get_rotation_quaternion()
			var q2 := q.slerp(to, 1.0 - exp(-rr * dt))
			var r := Basis(q2) * Basis(q).inverse()
			var xf := n.global_transform
			xf.basis = Basis(q2)
			xf.origin = c + r * (xf.origin - c)
			n.global_transform = xf
	var step := 1.0 if m <= 0.0 else 1.0 - exp(-22.0 * maxf(dt, 0.001))
	n.global_position += (goal - c) * step
	_after_move()
	if hand_mode and bool(PRESETS[preset]["auto_seat"]):
		if align_angle_deg(n) <= tol_deg() * 0.5 and subject_distance(n) <= SNAP_DISTANCE * 0.7 * Relaxed.snap_factor():
			_hold_t += dt
			if _hold_t > 0.35:
				_drag = null
				hide_hint()
				_refresh_markers()
				align_changed.emit(-1.0, false)
				_ghost.material_override = _hi_mat
				if try_snap(n, _cam):
					auto_seated.emit(n)
				else:
					_drag = n
		else:
			_hold_t = 0.0


func _after_move() -> void:
	if _drag == null:
		return
	if _is_close(_drag):
		_preview(_drag)
		if hand_mode:
			var a := align_angle_deg(_drag)
			var ok := a <= tol_deg() and bool(connector_fit(_drag)["ok"])
			if _ghost != null:
				_ghost.material_override = _ghost_ok_mat if ok else _hi_mat
			align_changed.emit(a, ok)
	else:
		hide_hint()
		align_changed.emit(-1.0, false)


## Turn the held piece in your hand (screen-space trackball) about its centre.
func rotate_held(cam: Camera3D, rel: Vector2) -> void:
	if _drag == null:
		return
	_last_turn = _time
	if _present_tw != null and _present_tw.is_valid():
		_present_tw.kill()
	var b := cam.global_transform.basis
	var r := Basis(b.y, rel.x * 0.012) * Basis(b.x, rel.y * 0.012)
	_rotate_about_center(r)


func roll_held(cam: Camera3D, angle: float) -> void:
	if _drag != null:
		_last_turn = _time
		_rotate_about_center(Basis(-cam.global_transform.basis.z, angle))


func _rotate_about_center(r: Basis) -> void:
	var c := subject_center(_drag)
	var xf := _drag.global_transform
	xf.basis = (r * xf.basis).orthonormalized()
	xf.origin = c + r * (xf.origin - c)
	_drag.global_transform = xf
	_after_move()


func adjust_depth(factor: float) -> void:
	_hand_user_d = clampf(_hand_user_d * factor, 3.0, 60.0)


func target_basis(n: Node3D) -> Basis:
	return piece_target(String(n.name)).basis.orthonormalized() if n is MeshInstance3D else Basis.IDENTITY


func align_angle_deg(n: Node3D) -> float:
	var q := (n.global_transform.basis.orthonormalized() * target_basis(n).inverse()).get_rotation_quaternion()
	return rad_to_deg(q.get_angle())


## Assist: swing the held piece into its correct orientation (also a handy "I give up" key).
func auto_align_held() -> void:
	if _drag == null:
		return
	if _present_tw != null and _present_tw.is_valid():
		_present_tw.kill()
	var n := _drag
	var c := subject_center(n)
	var from := n.global_transform.basis.orthonormalized().get_rotation_quaternion()
	var to := target_basis(n).get_rotation_quaternion()
	var tw := create_tween()
	tw.tween_method(func(t: float):
		if _drag != n:
			return
		var q := from.slerp(to, t)
		var xf := n.global_transform
		var old_b := xf.basis.orthonormalized()
		var r := Basis(q) * old_b.inverse()
		xf.basis = Basis(q)
		xf.origin = c + r * (xf.origin - c)
		n.global_transform = xf
		_after_move(), 0.0, 1.0, 0.25)


## Returns true if the dropped part/unit snapped into place.
func end_drag() -> bool:
	if _drag == null:
		return false
	var n := _drag
	_drag = null
	hide_hint()
	_refresh_markers()
	if _ghost != null:
		_ghost.material_override = _hi_mat
	align_changed.emit(-1.0, false)
	if hand_mode and _can_snap(n, _cam) and align_angle_deg(n) > tol_deg():
		last_snap_fail = "Close, but turn it to match the blueprint (%d deg off) - right-drag to rotate, Q/E to roll, R to assist" % int(align_angle_deg(n))
		return false
	if hand_mode and _can_snap(n, _cam):
		var cf := connector_fit(n)
		if not bool(cf["ok"]):
			last_snap_fail = String(cf["msg"])
			return false
	last_snap_fail = ""
	return try_snap(n, _cam)


func try_snap(n: Node3D, cam: Camera3D = null) -> bool:
	if not _can_snap(n, cam):
		return false
	if n is MeshInstance3D:
		_place(String(n.name), true)
	else:
		_attach_unit(_mod_of_unit(n), true)
	return true


func _can_snap(n: Node3D, cam: Camera3D) -> bool:
	if n is MeshInstance3D and placed.get(String(n.name), true):
		return false
	var d := subject_distance(n)
	if d <= SNAP_DISTANCE * Relaxed.snap_factor():
		return true
	return cam != null and d <= _far(n) and _screen_distance(cam, subject_center(n), subject_target_center(n)) <= SNAP_SCREEN_PX * Relaxed.snap_factor() * (1.0 if n is MeshInstance3D else 1.6)


func _far(n: Node3D) -> float:
	return SNAP_FAR if n is MeshInstance3D else SNAP_FAR_UNIT


func _is_close(n: Node3D) -> bool:
	var d := subject_distance(n)
	if d <= GHOST_DISTANCE:
		return true
	return _cam != null and d <= _far(n) and _screen_distance(_cam, subject_center(n), subject_target_center(n)) <= SNAP_SCREEN_PX * 2.0


func _screen_distance(cam: Camera3D, a: Vector3, b: Vector3) -> float:
	if cam.is_position_behind(a) or cam.is_position_behind(b):
		return INF
	return cam.unproject_position(a).distance_to(cam.unproject_position(b))


## Debug / test helper: build everything instantly.
func auto_place_all() -> void:
	_quiet = true
	for m in modules:
		for k in m.part_names:
			if not placed[k]:
				_place(k, false)
		if m.unit != null and not m.attached:
			_attach_unit(m, false)
	_quiet = false


## Send every loose part back to its place on the tray. Returns how many moved.
func tidy() -> int:
	var n := 0
	for k in parts:
		if placed[k]:
			continue
		var mi := parts[k] as MeshInstance3D
		if workflow and not cut[k]:
			continue
		var dest: Transform3D = tray_xf[k]
		if workflow:
			prep_slot.erase(k)
			dest = prep_pose(k)
		if (mi.global_transform.origin - dest.origin).length() < 0.01:
			continue
		var tw := create_tween()
		tw.tween_property(mi, "global_transform", dest, 0.35).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
		n += 1
	return n


# ---------------------------------------------------------------- hints

## Show where this part/unit goes. Returns the world position of its target.
func hint_for(n: Node3D) -> Vector3:
	_preview(n)
	_hint_focus = n
	_refresh_markers()
	return subject_target_center(n)


func hide_hint() -> void:
	if _ghost:
		_ghost.visible = false
	_set_highlight(null)
	if _hint_focus != null:
		_hint_focus = null
		_refresh_markers()


func _preview(n: Node3D) -> void:
	if n is MeshInstance3D:
		var key := String(n.name)
		_ghost.mesh = (n as MeshInstance3D).mesh
		_ghost.global_transform = piece_target(key)
		_ghost.visible = true
		_set_highlight(null)
	else:
		_ghost.visible = false
		_set_highlight(_mod_of_unit(n))


func _set_highlight(m: Mod) -> void:
	if _highlighted != null:
		for k in _highlighted.part_names:
			(_ref_meshes[k] as MeshInstance3D).material_override = _bp_mat
	_highlighted = m
	if m != null:
		for k in m.part_names:
			(_ref_meshes[k] as MeshInstance3D).material_override = _hi_mat


# ---------------------------------------------------------------- internals

func _place(key: String, animate: bool) -> void:
	var mi := parts[key] as MeshInstance3D
	var m := mod_of[key] as Mod
	placed[key] = true
	prep_slot.erase(key)
	_free_gates(key)
	cut[key] = true
	if _num_labels.has(key):
		(_num_labels[key] as Label3D).visible = false   # also for parts placed by auto-build
	mi.material_overlay = null
	var body := mi.get_node_or_null("PickBody")
	if body:
		body.queue_free()
	var target := piece_target(key)
	if animate:
		var tw := create_tween()
		var out := _out_dir(target.origin, m.pad_pos)
		var pre := target
		pre.origin += out * 0.7
		tw.tween_property(mi, "global_transform", pre, 0.1).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
		tw.tween_property(mi, "global_transform", target, 0.13).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
		tw.tween_callback(_connect_feedback.bind(connector_kind(key, false), target.origin, key))
		_tweens[key] = tw
	else:
		mi.global_transform = target
	m.placed_count += 1
	if m.in_place:
		(_ref_meshes[key] as MeshInstance3D).visible = false   # blueprint fills in as you build
	_refresh_markers()
	part_placed.emit(key, placed_count(), total())
	if m.complete():
		_module_done(m)
	else:
		_update_label(m)


func _module_done(m: Mod) -> void:
	if m.in_place:
		_attach_done(m)
		return
	# turn the finished module into a single carryable unit sitting on its pad
	var unit := Node3D.new()
	unit.name = "Unit_" + m.name.replace(" ", "")
	unit.set_meta("module", m.name)
	add_child(unit)
	unit.global_position = m.pad_pos
	for k in m.part_names:
		var pmi := parts[k] as MeshInstance3D
		if _tweens.has(k) and (_tweens[k] as Tween).is_valid():
			(_tweens[k] as Tween).kill()          # finish pending snaps first so nothing animates inside the unit
			pmi.global_transform = piece_target(k)
		pmi.reparent(unit, true)
	var body := StaticBody3D.new()
	body.name = "UnitBody"
	var shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(maxf(m.size.x, MIN_PICK_SIZE), maxf(m.size.y, MIN_PICK_SIZE), maxf(m.size.z, MIN_PICK_SIZE))
	shape.shape = box
	body.add_child(shape)
	unit.add_child(body)
	m.unit = unit
	var tumble := float(PRESETS[preset]["tumble"])
	if hand_mode and not _quiet and tumble > 0.0:
		# a finished sub-assembly is left slightly turned on the bench (never upside down on the easier styles)
		var rng := RandomNumberGenerator.new()
		rng.seed = hash(m.name)
		var ax := Vector3(rng.randf_range(-1, 1), rng.randf_range(-1, 1), rng.randf_range(-1, 1)).normalized()
		unit.basis = Basis(ax, deg_to_rad(tumble * rng.randf_range(0.6, 1.0)))
	_update_label(m)
	module_completed.emit(m.name)


func _attach_unit(m: Mod, animate: bool) -> void:
	var unit := m.unit
	var body := unit.get_node_or_null("UnitBody")
	if body:
		body.queue_free()
	if animate:
		var out := _out_dir(m.center, _reference_center())
		var tw := create_tween()
		tw.tween_property(unit, "global_position", m.center + out * 1.2, 0.1).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
		tw.parallel().tween_property(unit, "quaternion", Quaternion.IDENTITY, 0.1)
		tw.tween_property(unit, "global_position", m.center, 0.13).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
		tw.tween_callback(_connect_feedback.bind(connector_kind(m.name, true), m.center, m.name))
	else:
		unit.global_position = m.center
		unit.basis = Basis.IDENTITY
	for k in m.part_names:
		(_ref_meshes[k] as MeshInstance3D).visible = false
	_attach_done(m)


## Physical workbench: stand the completed model at its original transforms (display, paint, photo).
func finish_assembly() -> void:
	for k in parts:
		var mi := parts[k] as MeshInstance3D
		cut[k] = true
		placed[k] = true
		if mi.get_parent() == null:
			add_child(mi)
		else:
			mi.reparent(self, false)
		mi.global_transform = targets[k]
		mi.visible = true
		if not mi.has_node("PickBody"):
			_add_pick_body(mi)
	for rn in runner_nodes:
		(runner_nodes[rn] as Node3D).visible = false
	for m in modules:
		m.placed_count = m.part_names.size()
		m.attached = true
	_paint_refresh()
	kit_completed.emit()


func _attach_done(m: Mod) -> void:
	m.attached = true
	_update_label(m)
	_refresh_locks()
	_refresh_markers()
	if m.in_place:
		module_completed.emit(m.name)
	module_attached.emit(m.name, attached_count(), module_total())
	if is_complete():
		if _reference:
			_reference.visible = false
		for mm in modules:
			if mm.label != null:
				mm.label.visible = false   # pad labels are no longer needed (and "Body DONE" floated over the finished model)
		_paint_refresh()
		kit_completed.emit()


func _mod_of_unit(unit: Node) -> Mod:
	var nm: String = unit.get_meta("module")
	for m in modules:
		if m.name == nm:
			return m
	return null


func _unshaded(c: Color) -> StandardMaterial3D:
	var mat := StandardMaterial3D.new()
	mat.albedo_color = c
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	return mat


func _add_pick_body(mi: MeshInstance3D) -> void:
	var aabb := mi.get_aabb()
	var body := StaticBody3D.new()
	body.name = "PickBody"
	var shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(maxf(aabb.size.x, MIN_PICK_SIZE), maxf(aabb.size.y, MIN_PICK_SIZE), maxf(aabb.size.z, MIN_PICK_SIZE))
	shape.shape = box
	shape.position = aabb.get_center()
	body.add_child(shape)
	mi.add_child(body)


var _studio_hidden: Array = []


## Photo studio: hide everything that is not the finished model (blueprint, pads, labels, markers...).
func set_studio(on: bool) -> void:
	if on:
		_studio_hidden.clear()
		for c in get_children():
			var n := String(c.name)
			if c is Node3D and (n == "Reference" or n == "Ghost" or n == "Sprue" or n == "TrayImport" or n.begins_with("Pad_") or n.begins_with("Label_")) and c.visible:
				_studio_hidden.append(c)
		for mi in _meshes(self):
			var n := String(mi.name)
			if (n.begins_with("Peg") or n.begins_with("Hole")) and mi.visible:
				_studio_hidden.append(mi)
		for c in _studio_hidden:
			c.visible = false
	else:
		for c in _studio_hidden:
			if is_instance_valid(c):
				c.visible = true
		_studio_hidden.clear()
	for k in parts:
		_set_pick_enabled(parts[k], not on)


func _set_pick_enabled(mi: Node, on: bool) -> void:
	for b in mi.get_children():
		if b is StaticBody3D or b is Area3D:
			for s in b.get_children():
				if s is CollisionShape3D:
					s.disabled = not on


## Screen-space bounding rectangle of the built model (for photo composition).
func screen_rect(cam: Camera3D) -> Rect2:
	var r := Rect2()
	var first := true
	for k in parts:
		var mi := parts[k] as MeshInstance3D
		if mi == null or not mi.visible:
			continue
		var bb := mi.get_aabb()
		for i in 8:
			var p := mi.global_transform * bb.get_endpoint(i)
			if cam.is_position_behind(p):
				continue
			var sp := cam.unproject_position(p)
			if first:
				r = Rect2(sp, Vector2.ZERO)
				first = false
			else:
				r = r.expand(sp)
	return r


func _meshes(root: Node) -> Array[MeshInstance3D]:
	var out: Array[MeshInstance3D] = []
	for n in root.find_children("*", "MeshInstance3D", true, false):
		out.append(n as MeshInstance3D)
	return out


func _combined_aabb(list: Array[MeshInstance3D]) -> AABB:
	var box := AABB()
	var first := true
	for mi in list:
		var b := mi.global_transform * mi.get_aabb()
		box = b if first else box.merge(b)
		first = false
	return box


# ---------------------------------------------------------------- manual steps

func steps() -> Array[Mod]:
	var out: Array[Mod] = []
	for nm in def.get("step_order", STEP_ORDER):
		for m in modules:
			if m.name == nm:
				out.append(m)
	for m in modules:
		if not out.has(m):
			out.append(m)
	return out


func current_module() -> Mod:
	for m in steps():
		if not m.attached:
			return m
	return null


func step_number() -> int:
	var i := 0
	for m in steps():
		i += 1
		if not m.attached:
			return i
	return i


func gate_module() -> Mod:
	return step_gate if workflow else current_module()


func is_unlocked(n: Node3D) -> bool:
	if workflow:
		return step_gate != null and module_name_of(n) == step_gate.name
	if not guided:
		return true
	var cm := current_module()
	return cm == null or module_name_of(n) == cm.name


func is_cut(n: Node3D) -> bool:
	return n is MeshInstance3D and cut.get(String(n.name), false)


func set_guided(on: bool) -> void:
	guided = on
	_refresh_locks()


func _refresh_locks() -> void:
	if physical:
		for k in parts:
			(parts[k] as MeshInstance3D).material_overlay = null
		step_changed.emit()
		return
	var cm := gate_module()
	for k in parts:
		var mi := parts[k] as MeshInstance3D
		var locked: bool = (guided or workflow) and (cm == null or (mod_of[k] as Mod) != cm) and not placed[k]
		if workflow and prep_ahead and not cut[k]:
			locked = false
		mi.material_overlay = _lock_mat if locked else null
	step_changed.emit()


# ---------------------------------------------------------------- sprue + nippers

## A part lies flat on the cutting mat: its sheet plane becomes the table plane, front face up.
static func _flat_pose(mi: MeshInstance3D, anchor: Vector3, uv: Vector2, turn := Basis(), plane := 0.75) -> Transform3D:
	# anchor = the mat corner with the largest x and z; runners fill toward -x (screen right) and -z (screen down) so the
	# first runner sits top-left in the overhead view and the letters read left to right.
	var r := Basis(Vector3.RIGHT, PI / 2.0) * turn
	var bb := Transform3D(r, Vector3.ZERO) * mi.get_aabb()
	# every part is centred on the runner's parting plane
	var o := Vector3(anchor.x - uv.x - bb.end.x, anchor.y + plane - bb.get_center().y, anchor.z - uv.y - bb.end.z)
	return Transform3D(r, o)


func _build_sprue() -> void:
	_lock_mat = StandardMaterial3D.new()
	_lock_mat.albedo_color = Color(0.08, 0.09, 0.12, 0.5)
	_lock_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	var plastic := StandardMaterial3D.new()
	plastic.albedo_color = Color(0.62, 0.64, 0.68)
	plastic.roughness = 0.5
	var sprue := Node3D.new()
	sprue.name = "Sprue"
	add_child(sprue)
	var runner_of := {}
	for rn in def.get("runners", {}):
		for k in def["runners"][rn]["parts"]:
			runner_of[k] = rn
	var rbox := {}
	for k in parts:
		var bb := (tray_xf[k] as Transform3D) * (parts[k] as MeshInstance3D).get_aabb()
		var rn: String = runner_of.get(k, k)
		rbox[rn] = bb if not rbox.has(rn) else (rbox[rn] as AABB).merge(bb)
		if not runner_parts.has(rn):
			runner_parts[rn] = []
		(runner_parts[rn] as Array).append(k)
	if flat_layout:
		await _build_moulded_runners(sprue, runner_of)
	else:
		_build_wire_runners(sprue, plastic, runner_of, rbox)
	_snip_player = AudioStreamPlayer.new()
	_snip_player.stream = AudioManager.sample("snip")
	if _snip_player.stream == null:
		_snip_player.stream = _make_snip_sound()
	_snip_player.volume_db = -4.0
	add_child(_snip_player)
	if workflow:
		for rn in runner_nodes:
			set_runner_visible(rn, false)
	_refresh_locks()


## Injection-moulded runners (flat layout on the cutting mat): see RunnerBuilder.
func _build_moulded_runners(sprue: Node3D, runner_of: Dictionary) -> void:
	var by_runner := {}
	for k in parts:
		var rn: String = runner_of.get(k, k)
		if not by_runner.has(rn):
			by_runner[rn] = []
		(by_runner[rn] as Array).append(k)
	var marks := {}
	for d in marker_data:
		var pb: Array = d["p"]
		var world := Vector3(pb[0], pb[2], -pb[1])
		for side in ["a", "b"]:
			var k := String(d[side])
			if parts.has(k) and targets.has(k):
				var local: Vector3 = (targets[k] as Transform3D).affine_inverse() * world
				if not marks.has(k):
					marks[k] = []
				(marks[k] as Array).append((tray_xf[k] as Transform3D) * local)
	var bbs := {}
	for k in parts:
		bbs[k] = (tray_xf[k] as Transform3D) * (parts[k] as MeshInstance3D).get_aabb()
	var idx := 0
	for rn in by_runner:
		var letter: String = String(def.get("runners", {}).get(rn, {}).get("letter", rn))
		var pc: Dictionary = def.get("plastic", {})
		var color: Color = pc[rn] if pc.has(rn) else await _texture_color(by_runner[rn], RunnerBuilder.plastic_color(def, String(rn), idx))
		await FrameBudget.breathe()            # sampling and moulding are each tens of milliseconds
		idx += 1
		var res := RunnerBuilder.build(sprue, String(rn), letter, by_runner[rn], bbs, parts, tray_xf, marks, def.get("numbers", {}), color)
		runner_nodes[rn] = res["group"]
		runner_color[rn] = color
		for k in by_runner[rn]:
			_gates[k] = res["gates"][k]
			cut[k] = false
			if plastic_mode:
				(parts[k] as MeshInstance3D).material_override = RunnerBuilder.plastic_material(color, 0.025)
		await FrameBudget.breathe()


## The moulding colour of one runner, taken from the kit's own texture: the dominant colour of the surfaces of its
## parts (area weighted), leaning toward saturated armour colours over the dark frame grey.
func _texture_color(keys: Array, fallback: Color) -> Color:
	if _albedo_tex == null:
		return fallback
	if _albedo_img == null:
		_albedo_img = _albedo_tex.get_image()
		if _albedo_img.is_compressed():
			_albedo_img.decompress()
	var surfaces := []                        # read on the main thread; the pixel sampling then runs on a worker
	for k in keys:
		await FrameBudget.breathe()
		var mesh := (parts[k] as MeshInstance3D).mesh
		for s in mesh.get_surface_count():
			surfaces.append(mesh.surface_get_arrays(s))
	var sampled: Array = await FrameBudget.offload(_sample_colours.bind(_albedo_img, surfaces))
	var weight: Dictionary = sampled[0]
	var sum: Dictionary = sampled[1]
	var best := -1
	var best_score := 0.0
	for key in weight:
		var avg := (sum[key] as Vector3) / float(weight[key])
		var hi := maxf(avg.x, maxf(avg.y, avg.z))
		var chroma := hi - minf(avg.x, minf(avg.y, avg.z))
		var score := float(weight[key]) * (0.3 + 1.7 * chroma) * (0.12 if hi < 0.3 else 1.0)   # near-black frame only wins if there is nothing else
		if score > best_score:
			best_score = score
			best = key
	if best < 0:
		return fallback
	var rgb := (sum[best] as Vector3) / float(weight[best])
	var out := Color(rgb.x, rgb.y, rgb.z)
	if out.v < 0.3:
		out.s *= 0.4                          # very dark: keep it a neutral grey rather than an inflated tint
	out.v = clampf(out.v, 0.3, 0.86)       # keep shape readable: no crushed black or burnt-out white
	return out


## Area-weighted colour buckets of the textured triangles: pure number crunching, safe on a worker thread.
static func _sample_colours(img: Image, surfaces: Array) -> Array:
	var w := img.get_width()
	var h := img.get_height()
	var weight := {}
	var sum := {}
	for arr in surfaces:
		var v: PackedVector3Array = arr[Mesh.ARRAY_VERTEX]
		var uv: PackedVector2Array = arr[Mesh.ARRAY_TEX_UV]
		var idx: PackedInt32Array = arr[Mesh.ARRAY_INDEX] if arr[Mesh.ARRAY_INDEX] != null else PackedInt32Array()
		var n := idx.size() if idx.size() > 0 else v.size()
		for t in range(0, n - 2, 6):          # every second triangle is plenty
			var a := idx[t] if idx.size() > 0 else t
			var b := idx[t + 1] if idx.size() > 0 else t + 1
			var c := idx[t + 2] if idx.size() > 0 else t + 2
			var m := (uv[a] + uv[b] + uv[c]) / 3.0
			var col := img.get_pixel(clampi(int(fposmod(m.x, 1.0) * w), 0, w - 1), clampi(int(fposmod(m.y, 1.0) * h), 0, h - 1))
			var area := (v[b] - v[a]).cross(v[c] - v[a]).length()
			var key := int(col.r * 5.99) * 36 + int(col.g * 5.99) * 6 + int(col.b * 5.99)
			weight[key] = float(weight.get(key, 0.0)) + area
			sum[key] = (sum.get(key, Vector3.ZERO) as Vector3) + Vector3(col.r, col.g, col.b) * area
	return [weight, sum]


## The finish chosen for this kit, before the box is opened.
func set_finish(pre: bool) -> void:
	prepainted = pre
	set_paint_enabled(not pre)


## The finished model's own paint (part -> material), as the cabinet shows it. {} = the kit's normal look.
var worn := {}


func wear(look: Dictionary) -> void:
	worn = look
	_paint_refresh()


## What a part should be wearing now. null = its original textured surface material.
func _part_material(k: String) -> Material:
	if worn.has(k):
		return worn[k]
	if prepainted or studio_painted:
		return null
	if paint_enabled:
		if float(_paint_prog.get(k, 0.0)) >= 1.0:
			return null                       # fully sprayed: exactly the original
		if is_complete() or not plastic_mode:
			return _paint_mats[k]
	return _plastic_override(k)


func _build_wire_runners(sprue: Node3D, plastic: Material, runner_of: Dictionary, rbox: Dictionary) -> void:
	var t := 0.07
	var pad := 0.25
	for rn in rbox:
		var rb := (rbox[rn] as AABB).grow(pad)
		var c := rb.get_center()
		var group := Node3D.new()
		group.name = "Runner_" + String(rn).replace(" ", "_")
		sprue.add_child(group)
		runner_nodes[rn] = group
		_bar(group, plastic, Vector3(c.x, rb.end.y, c.z), Vector3(rb.size.x + t, t, t))
		_bar(group, plastic, Vector3(c.x, rb.position.y, c.z), Vector3(rb.size.x + t, t, t))
		_bar(group, plastic, Vector3(rb.end.x, c.y, c.z), Vector3(t, rb.size.y, t))
		_bar(group, plastic, Vector3(rb.position.x, c.y, c.z), Vector3(t, rb.size.y, t))
	for k in parts:
		var mi := parts[k] as MeshInstance3D
		var bb := (tray_xf[k] as Transform3D) * mi.get_aabb()
		var c := bb.get_center()
		var rkey: String = runner_of.get(k, k)
		var rb := (rbox[rkey] as AABB).grow(pad)
		var group := runner_nodes[rkey] as Node3D
		var gl: Array = []
		var up2 := rb.end.y - bb.end.y
		var dn2 := bb.position.y - rb.position.y
		for pair in [[bb.end.y + up2 / 2.0, up2], [bb.position.y - dn2 / 2.0, dn2]]:
			var g := _bar(group, plastic, Vector3(c.x, pair[0], c.z), Vector3(t * 1.3, maxf(pair[1], 0.05), t * 1.3))
			gl.append({"rail": g, "part": null, "cut": false})
		_gates[k] = gl
		cut[k] = false
		if def.get("numbers", {}).has(k):
			var lb := Label3D.new()
			lb.text = String(def["numbers"][k])
			lb.pixel_size = 0.012
			lb.font_size = 48
			lb.modulate = Color(1, 1, 1)
			lb.outline_size = 10
			lb.no_depth_test = true
			lb.billboard = BaseMaterial3D.BILLBOARD_ENABLED
			lb.position = Vector3(c.x, bb.position.y, c.z + 0.3)
			group.add_child(lb)
			_num_labels[k] = lb


## Show or hide a whole runner (frame, gates, labels and its still-attached parts).
func set_runner_visible(rn: String, on: bool) -> void:
	if runner_nodes.has(rn):
		(runner_nodes[rn] as Node3D).visible = on
	for k in runner_parts.get(rn, []):
		var mi := parts[k] as MeshInstance3D
		if placed.get(k, false) or cut.get(k, false):
			continue
		mi.visible = on
		_set_pick_enabled(mi, on)


## Bag torn open: the runner drops onto the cutting mat.
func open_runner(rn: String, animate := true) -> void:
	if runner_open.get(rn, false):
		return
	runner_open[rn] = true
	set_runner_visible(rn, true)
	if animate:
		var i := 0
		var grp := runner_nodes[rn] as Node3D
		grp.position.y = 5.0
		create_tween().tween_property(grp, "position:y", 0.0, 0.45).set_trans(Tween.TRANS_BOUNCE).set_ease(Tween.EASE_OUT)
		for k in runner_parts.get(rn, []):
			var mi := parts[k] as MeshInstance3D
			var final: Transform3D = tray_xf[k]
			var from := final
			from.origin.y += 5.0
			mi.global_transform = from
			var tw := create_tween()
			tw.tween_interval(0.02 * i)
			tw.tween_property(mi, "global_transform", final, 0.45).set_trans(Tween.TRANS_BOUNCE).set_ease(Tween.EASE_OUT)
			i += 1


func runner_of_part(k: String) -> String:
	for rn in runner_parts:
		if (runner_parts[rn] as Array).has(k):
			return rn
	return ""


## Can this piece still be clipped off its runner right now (workflow rules)?
func can_clip(n: Node3D) -> bool:
	if not (n is MeshInstance3D) or cut.get(String(n.name), true):
		return false
	if not workflow:
		return is_unlocked(n)
	if not runner_open.get(runner_of_part(String(n.name)), false):
		return false
	if prep_ahead:
		return true
	return step_gate != null and (mod_of[String(n.name)] as Mod) == step_gate


func why_not_clip(n: Node3D) -> String:
	var k := String(n.name)
	var id: String = def.get("numbers", {}).get(k, k)
	if not runner_open.get(runner_of_part(k), false):
		return "Runner not out of its bag yet"
	return "%s is not needed on this page (press P-ahead in the tools to prepare extra pieces)" % id


func _bar(parent: Node, mat: Material, pos: Vector3, size: Vector3) -> MeshInstance3D:
	var m := MeshInstance3D.new()
	var b := BoxMesh.new()
	b.size = size
	m.mesh = b
	m.material_override = mat
	m.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	parent.add_child(m)
	m.global_position = pos
	return m


func _out_dir(p: Vector3, from: Vector3) -> Vector3:
	var d := p - from
	return d.normalized() if d.length() > 0.05 else Vector3.UP


func _reference_center() -> Vector3:
	var b := AABB()
	var first := true
	for k in targets:
		var t: Transform3D = targets[k]
		if first:
			b = AABB(t.origin, Vector3.ZERO)
			first = false
		else:
			b = b.expand(t.origin)
	return b.get_center()


## What kind of connection is this? structural peg (solid), mechanical axle (articulated limb, head, tail) or armor tab (plates, pods).
## Name based so it works for every kit the pipeline makes.
static func connector_kind(name: String, is_module: bool) -> String:
	var n := name.to_lower()
	if is_module:
		for w in ["pod", "armor", "armour", "shield", "wing"]:
			if n.contains(w):
				return "tab"
		for w in ["leg", "pincer", "tail", "head", "arm", "claw", "neck", "hand"]:
			if n.contains(w):
				return "axle"
		return "peg"
	for w in ["plate", "armor", "armour", "panel", "shield", "fin"]:
		if n.contains(w):
			return "tab"
	return "peg"


func _connect_feedback(kind: String, pos: Vector3, what: String) -> void:
	_play_sfx(kind)
	var col := {"peg": Color(1.0, 0.85, 0.2), "axle": Color(0.3, 0.9, 1.0), "tab": Color(1.0, 0.55, 0.2)}[kind] as Color
	var ring := MeshInstance3D.new()
	var tm := TorusMesh.new()
	tm.inner_radius = 0.9
	tm.outer_radius = 1.0
	ring.mesh = tm
	var mat := _unshaded(col)
	ring.material_override = mat
	add_child(ring)
	ring.global_position = pos
	if _cam != null:
		var cb := _cam.global_transform.basis
		ring.global_transform.basis = Basis(cb.x, cb.z, -cb.y)
	ring.scale = Vector3.ONE * 0.6
	var tw := create_tween().set_parallel(true)
	tw.tween_property(ring, "scale", Vector3.ONE * 2.6, 0.35).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	tw.tween_property(mat, "albedo_color:a", 0.0, 0.35)
	tw.chain().tween_callback(ring.queue_free)
	connected.emit(kind, what)


func _play_sfx(kind: String) -> void:
	if _sfx.is_empty():
		_sfx = {"peg": _make_connect_sound("peg"), "axle": _make_connect_sound("axle"), "tab": _make_connect_sound("tab")}
		_sfx_player = AudioStreamPlayer.new()
		_sfx_player.volume_db = -2.0
		_sfx_player.bus = "SFX"
		add_child(_sfx_player)
	var rec := AudioManager.sample("connect")
	_sfx_player.stream = rec if rec != null else _sfx[kind]
	AudioManager.play(_sfx_player)


## Procedural plastic sounds. peg: deep solid "thock"; axle: two-stage ratchet click that slides; tab: light high "tick".
func _make_connect_sound(kind: String) -> AudioStreamWAV:
	var rate := 22050
	var dur := {"peg": 0.16, "axle": 0.22, "tab": 0.07}[kind] as float
	var n := int(rate * dur)
	var data := PackedByteArray()
	data.resize(n * 2)
	var rng := RandomNumberGenerator.new()
	rng.seed = 11
	for i in n:
		var t := float(i) / rate
		var v := 0.0
		match kind:
			"peg":
				v = sin(TAU * 170.0 * t) * exp(-t / 0.035) * 0.8 + sin(TAU * 420.0 * t) * exp(-t / 0.02) * 0.3 + rng.randf_range(-1, 1) * exp(-t / 0.004) * 0.5
			"axle":
				var f := 520.0 + 700.0 * minf(t / 0.06, 1.0)
				v = sin(TAU * f * t) * exp(-t / 0.03) * 0.4 + rng.randf_range(-1, 1) * exp(-t / 0.003) * 0.4
				if t > 0.09:
					v += (sin(TAU * 900.0 * (t - 0.09)) * 0.5 + rng.randf_range(-1, 1) * 0.3) * exp(-(t - 0.09) / 0.015)
			"tab":
				v = sin(TAU * 1900.0 * t) * exp(-t / 0.012) * 0.6 + rng.randf_range(-1, 1) * exp(-t / 0.002) * 0.4
		data.encode_s16(i * 2, int(clampf(v, -1.0, 1.0) * 30000.0))
	var w := AudioStreamWAV.new()
	w.format = AudioStreamWAV.FORMAT_16_BITS
	w.mix_rate = rate
	w.data = data
	return w


func _make_snip_sound() -> AudioStreamWAV:
	var rate := 22050
	var n := int(rate * 0.09)
	var data := PackedByteArray()
	data.resize(n * 2)
	var rng := RandomNumberGenerator.new()
	rng.seed = 7
	for i in n:
		var env := exp(-float(i) / (rate * 0.012))
		var v := rng.randf_range(-1.0, 1.0) * env * 0.6 + sin(i * 0.35) * env * 0.3
		data.encode_s16(i * 2, int(clampf(v, -1.0, 1.0) * 32000.0))
	var w := AudioStreamWAV.new()
	w.format = AudioStreamWAV.FORMAT_16_BITS
	w.mix_rate = rate
	w.data = data
	return w


## Nippers: clip a part off the sprue. Returns true if it was newly clipped.
func snip(n: Node3D) -> bool:
	if not (n is MeshInstance3D):
		return false
	var key := String(n.name)
	if cut.get(key, true):
		return false
	cut[key] = true
	if _num_labels.has(key):
		(_num_labels[key] as Label3D).visible = false
	_free_gates(key, true)
	_refresh_markers()
	if physical:
		part_cut.emit(key)          # the workbench drops it from where it is
		return true
	if _snip_player:
		AudioManager.play(_snip_player)
	# little pop so the clip feels physical
	var mi := n as MeshInstance3D
	var tw := create_tween()
	if workflow:
		# the clipped piece goes straight onto the small prepared-parts tray
		tw.tween_property(mi, "global_position", mi.global_position + Vector3(0, 1.2, 0), 0.08)
		var xf := prep_pose(key)
		tw.tween_property(mi, "global_transform", xf, 0.3).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_IN_OUT)
	else:
		tw.tween_property(mi, "global_position", mi.global_position + Vector3(0, 0, -0.5), 0.08)
		tw.tween_property(mi, "global_position", mi.global_position + Vector3(0, 0, -0.2), 0.1)
	part_cut.emit(key)
	return true


## Next free slot of the prepared-parts tray; the part keeps its flat orientation.
func prep_pose(key: String) -> Transform3D:
	var used := prep_slot.values()
	var i := 0
	while used.has(i):
		i += 1
	prep_slot[key] = i
	var cols := 4
	var xf: Transform3D = tray_xf[key]
	var bb := (parts[key] as MeshInstance3D).get_aabb()
	var c := (xf * bb).get_center()
	var slot := prep_origin + Vector3(-(i % cols) * 3.2, 0.0, (i / cols) * 2.8)
	xf.origin += slot - Vector3(c.x, 0.0, c.z) + Vector3(0, 0.15, 0)
	return xf


func _plastic_override(k: String) -> Material:
	if not plastic_mode:
		return null
	var rn := runner_of_part(k)
	return RunnerBuilder.plastic_material(runner_color.get(rn, Color(0.7, 0.72, 0.75)), 0.025)


## Gate pick: a ray against the gate stalks (physics layer 5) that is not blocked by a part in front of them.
func pick_gate(cam: Camera3D, screen_pos: Vector2) -> Dictionary:
	var from := cam.project_ray_origin(screen_pos)
	var to := from + cam.project_ray_normal(screen_pos) * 500.0
	var query := PhysicsRayQueryParameters3D.create(from, to)
	query.collision_mask = 16
	var hit := get_world_3d().direct_space_state.intersect_ray(query)
	if hit.is_empty() or not (hit["collider"] as Node).has_meta("gate_part"):
		return {}
	var body := hit["collider"] as Node
	return {"part": String(body.get_meta("gate_part")), "idx": int(body.get_meta("gate_idx"))}


var _hov_gate: Dictionary = {}
var _hov_mat: StandardMaterial3D


## Highlights the gate under the mouse (orange glow); pass {} to clear.
func hover_gate(g: Dictionary) -> void:
	if g == _hov_gate:
		return
	for old in _hov_prev:
		if is_instance_valid(old):
			(old as MeshInstance3D).material_override = _hov_back.get(old, null)
	_hov_prev.clear()
	_hov_gate = g
	if g.is_empty() or not _gates.has(g["part"]):
		return
	if _hov_mat == null:
		_hov_mat = StandardMaterial3D.new()
		_hov_mat.albedo_color = Color(1.0, 0.6, 0.15)
		_hov_mat.emission_enabled = true
		_hov_mat.emission = Color(1.0, 0.45, 0.05)
		_hov_mat.emission_energy_multiplier = 1.2
	var rec: Dictionary = (_gates[g["part"]] as Array)[g["idx"]]
	for n in [rec.get("rail"), rec.get("part")]:
		if n != null and is_instance_valid(n):
			for c in n.get_children():
				if c is MeshInstance3D:
					_hov_back[c] = c.material_override
					c.material_override = _hov_mat
					_hov_prev.append(c)


var _hov_prev: Array = []
var _hov_back: Dictionary = {}


## Number of gates still joining a part to its runner.
func gates_left(key: String) -> int:
	var n := 0
	for g in _gates.get(key, []):
		if not g["cut"]:
			n += 1
	return n


## Nippers on one gate. The part is only free once every gate is cut. Returns true if a gate was cut.
func clip_gate(key: String, idx: int) -> bool:
	if cut.get(key, true) or not _gates.has(key):
		return false
	var gl: Array = _gates[key]
	if idx < 0 or idx >= gl.size() or gl[idx]["cut"]:
		return false
	_cut_gate_visual(gl[idx])
	if _snip_player and not physical:
		AudioManager.play(_snip_player)
	if gates_left(key) == 0:
		snip(parts[key] as Node3D)
	else:
		gate_clipped.emit(key)
	return true


func _cut_gate_visual(g: Dictionary) -> void:
	g["cut"] = true
	var rail = g.get("rail")
	var ph = g.get("part")
	for n in [rail, ph]:
		if n != null and is_instance_valid(n):
			for c in n.get_children():
				if c is StaticBody3D:
					c.queue_free()
	if rail != null and is_instance_valid(rail):
		if ph == null:                 # old wire runners: the whole bar disappears
			var tw := create_tween()
			tw.tween_property(rail, "scale", Vector3(0.01, 0.01, 0.01), 0.12)
			tw.tween_callback(rail.queue_free)
		else:
			create_tween().tween_property(rail, "scale:y", 0.4, 0.1)
	if ph != null and is_instance_valid(ph):
		var tp := create_tween()                                  # the part comes away clean: no stub left behind
		tp.tween_property(ph, "scale", Vector3(0.01, 0.01, 0.01), 0.1)
		tp.tween_callback(ph.queue_free)


func _free_gates(key: String, animate := false) -> void:
	if not _gates.has(key):
		return
	for g in _gates[key]:
		if not g["cut"]:
			_cut_gate_visual(g)
	_gates.erase(key)


# ---------------------------------------------------------------- peg / hole markers

func _build_markers() -> void:
	var peg_mat := _marker_mat(Color(1.0, 0.85, 0.1, 0.95))
	var hole_mat := _marker_mat(Color(0.2, 0.9, 1.0, 0.95))
	for d in marker_data:
		var a := String(d["a"])
		var b := String(d["b"])
		if not (parts.has(a) and parts.has(b)):
			continue
		if d.has("geometry") and not bool(d["geometry"]):
			continue                    # no physical connector on this joint: nothing to point at
		var pb: Array = d["p"]
		var db: Array = d["d"]
		var world := Vector3(pb[0], pb[2], -pb[1])          # Blender Z-up -> Godot Y-up
		var dir := Vector3(db[0], db[2], -db[1]).normalized()
		var r := float(d["r"])
		var peg_world := world + dir * 0.35
		if d.has("tip"):
			# real connector (kit pipeline V3): the guide sits exactly on the pin tip and the hole opening, at the real size
			var tp: Array = d["tip"]
			peg_world = Vector3(tp[0], tp[2], -tp[1])
			r = maxf(r, 0.03)
		else:
			r = maxf(r, 0.1)
		var na := _marker_node(a, peg_world, dir, r, true, peg_mat)
		var nb := _marker_node(b, world, dir, r, false, hole_mat)
		_markers.append({"a": a, "b": b, "na": na, "nb": nb})
	_refresh_markers()


func _marker_mat(c: Color) -> StandardMaterial3D:
	var m := _unshaded(c)
	m.no_depth_test = true
	m.render_priority = 10
	m.cull_mode = BaseMaterial3D.CULL_DISABLED
	return m


func _marker_node(part: String, world: Vector3, dir: Vector3, r: float, is_peg: bool, mat: Material) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.name = "Peg" if is_peg else "Hole"
	if is_peg:
		var c := CylinderMesh.new()
		c.top_radius = r * 0.9
		c.bottom_radius = r * 0.9
		c.height = 0.03
		mi.mesh = c
	else:
		var t := TorusMesh.new()
		t.inner_radius = r * 0.85
		t.outer_radius = r * 1.35
		mi.mesh = t
	mi.material_override = mat
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var xf := targets[part] as Transform3D
	mi.position = xf.affine_inverse() * world
	var ldir := (xf.basis.inverse() * dir).normalized()
	mi.basis = Basis(Quaternion(Vector3.UP, ldir))
	(parts[part] as MeshInstance3D).add_child(mi)
	return mi


## Guide markers are NOT part of the model: they are drawn only in debug mode (M key) or temporarily, for the part/module you are holding
## or asking a hint about (and only while that joint still needs plugging together).
var debug_markers := false
var _hint_focus: Node3D = null


func set_debug_markers(on: bool) -> void:
	debug_markers = on
	_refresh_markers()


func _focus_matches(n: Node3D, a: String, b: String) -> bool:
	if n == null or not is_instance_valid(n):
		return false
	if n is MeshInstance3D:
		return String(n.name) == a or String(n.name) == b
	var m := _mod_of_unit(n)
	return m != null and (mod_of[a] == m or mod_of[b] == m)


func _refresh_markers() -> void:
	for mk in _markers:
		var a := String(mk["a"])
		var b := String(mk["b"])
		var ma := mod_of[a] as Mod
		var mb := mod_of[b] as Mod
		var show_a := false
		var show_b := false
		if ma == mb:
			var open: bool = not (placed[a] and placed[b])
			show_a = open and (cut[a] or debug_markers)
			show_b = open and (cut[b] or debug_markers)
		else:
			var open: bool = ma.complete() and mb.complete() and not (ma.attached and mb.attached)
			show_a = open
			show_b = open
		if not debug_markers:
			var focus := _focus_matches(_drag, a, b) or _focus_matches(_hint_focus, a, b)
			show_a = show_a and focus
			show_b = show_b and focus
		(mk["na"] as Node3D).visible = show_a
		(mk["nb"] as Node3D).visible = show_b


# ---------------------------------------------------------------- optional paint
# The kit's real colours come from the Meshy texture (baked into vertex colours). Painting does not invent colours:
# it brings each part from raw grey plastic to its designed colours as the player sweeps the mouse over it.

const PAINT_STEPS := [
	{"name": "Body & tail", "prefix": ["Body", "Tail"]},
	{"name": "Legs & paws", "prefix": ["Leg_"]},
	{"name": "Head & ears", "prefix": ["Head"]},
	{"name": "Shoulder pods", "prefix": ["Pod"]},
]
const PAINT_SHADER := """
shader_type spatial;
uniform vec3 raw_col : source_color = vec3(0.66, 0.67, 0.69);
uniform float prog = 0.0;
uniform float hl = 0.0;
uniform bool use_tex = false;
uniform sampler2D albedo_tex : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
void fragment() {
	vec3 orig = use_tex ? texture(albedo_tex, UV).rgb : COLOR.rgb;
	vec3 col = mix(raw_col, orig, prog);
	float pulse = 0.5 + 0.5 * sin(TIME * 5.0);
	float glow = hl * (1.0 - prog);
	col = mix(col, vec3(0.2, 0.9, 1.0), glow * (0.22 + 0.3 * pulse));
	ALBEDO = col;
	ROUGHNESS = mix(0.9, 0.5, prog);
	EMISSION = vec3(0.1, 0.7, 0.9) * glow * pulse * 0.2;
}
"""

var paint_enabled := false
var paint_step := 0
var _paint_shader: Shader
var _paint_mats: Dictionary = {}   # part -> ShaderMaterial
var _paint_prog: Dictionary = {}   # part -> float 0..1


func paint_group(k: String) -> int:
	for i in paint_steps().size():
		for p in paint_steps()[i]["prefix"]:
			if k.begins_with(p):
				return i
	return paint_steps().size() - 1


func _ensure_paint() -> void:
	if _paint_shader != null:
		return
	_paint_shader = Shader.new()
	_paint_shader.code = PAINT_SHADER
	for k in parts:
		var m := ShaderMaterial.new()
		m.shader = _paint_shader
		if _albedo_tex != null:
			m.set_shader_parameter("use_tex", true)
			m.set_shader_parameter("albedo_tex", _albedo_tex)
		if plastic_mode:
			m.set_shader_parameter("raw_col", runner_color.get(runner_of_part(k), Color(0.66, 0.67, 0.69)))
		_paint_mats[k] = m
		_paint_prog[k] = 0.0


func set_paint_enabled(on: bool) -> void:
	paint_enabled = on
	paint_step = 0
	if on:
		_ensure_paint()
		for k in parts:
			_paint_prog[k] = 0.0
			(_paint_mats[k] as ShaderMaterial).set_shader_parameter("prog", 0.0)
	_paint_refresh()


func paint_pending() -> bool:
	return paint_enabled and paint_step < paint_steps().size()


func finish_pending() -> bool:
	return paint_pending() or sticker_pending()


## Parts of the current paint step.
func paint_required() -> Array:
	var out: Array = []
	if not paint_pending():
		return out
	for k in parts:
		if paint_group(k) == paint_step:
			out.append(k)
	return out


## [done, total] parts of the current step.
func paint_progress() -> Vector2i:
	var req := paint_required()
	var done := 0
	for k in req:
		if (_paint_prog[k] as float) >= 1.0:
			done += 1
	return Vector2i(done, req.size())


func _paint_refresh() -> void:
	var on := paint_pending()
	for k in parts:
		(parts[k] as MeshInstance3D).material_override = _part_material(k)
	for k in _paint_mats:
		var glow := on and paint_group(k) == paint_step and (_paint_prog[k] as float) < 1.0
		(_paint_mats[k] as ShaderMaterial).set_shader_parameter("hl", 1.0 if glow else 0.0)
	# spray targets only exist while painting (so they never block picking up pieces)
	var want := on and is_complete()
	for k in parts:
		var mi := parts[k] as MeshInstance3D
		var b := mi.get_node_or_null("PaintBody")
		if want and b == null:
			var body := StaticBody3D.new()
			body.name = "PaintBody"
			var shape := CollisionShape3D.new()
			shape.shape = mi.mesh.create_trimesh_shape()     # the real surface, so a sweep only hits what is actually visible (AABB boxes made inner/small parts unreachable)
			body.add_child(shape)
			mi.add_child(body)
		elif not want and b != null:
			b.queue_free()
	paint_changed.emit()


## The part under the mouse (only while the kit is being painted), or "".
func part_at(cam: Camera3D, screen_pos: Vector2) -> String:
	var from := cam.project_ray_origin(screen_pos)
	var hit := get_world_3d().direct_space_state.intersect_ray(PhysicsRayQueryParameters3D.create(from, from + cam.project_ray_normal(screen_pos) * 500.0))
	if hit.is_empty():
		return ""
	var n := (hit["collider"] as Node).get_parent()
	return String(n.name) if n is MeshInstance3D and parts.has(String(n.name)) else ""


## Airbrush: call every frame the mouse is held over a part.
func spray(key: String, dt: float) -> void:
	if not (is_complete() and paint_pending()) or key == "" or paint_group(key) != paint_step:
		return
	var pr := _paint_prog[key] as float
	if pr >= 1.0:
		return
	pr = minf(1.0, pr + dt * 0.9)
	_paint_prog[key] = pr
	(_paint_mats[key] as ShaderMaterial).set_shader_parameter("prog", pr)
	if pr >= 1.0:
		(_paint_mats[key] as ShaderMaterial).set_shader_parameter("hl", 0.0)
		(parts[key] as MeshInstance3D).material_override = null      # sprayed: swap back to the original surface
		if _snip_player:
			AudioManager.play(_snip_player)
		var pg := paint_progress()
		if pg.x >= pg.y:
			paint_step += 1
			_paint_refresh()
		else:
			paint_changed.emit()


# ---------------------------------------------------------------- optional stickers (fixed placement, one at a time)

const STICKER_NAMES := {"num": "Number 03", "wolf": "Wolf emblem", "warn": "Warning triangle", "stripes": "Orange slashes", "dstripes": "Dark slashes"}
var stickers_enabled := false
var sticker_done := 0
var _stk: Array = []   # [{tex, side, part, node, normal}]


func _build_stickers() -> void:
	if sticker_scene == null:
		return
	var root := sticker_scene.instantiate() as Node3D
	add_child(root)
	var found: Array = []
	for mi in _meshes(root):
		var bits := String(mi.name).split("__")
		if bits.size() < 2 or not parts.has(bits[1]):
			continue
		var head := bits[0].split("_")     # Stk, NN, tex, side
		var mat := StandardMaterial3D.new()
		mat.albedo_texture = load("res://assets/kits/wolf/stickers/%s.png" % head[2])
		mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		mat.cull_mode = BaseMaterial3D.CULL_DISABLED
		mat.roughness = 0.4
		mat.depth_draw_mode = BaseMaterial3D.DEPTH_DRAW_ALWAYS
		var g := mi.global_transform
		var arrays := mi.mesh.surface_get_arrays(0)
		var nsum := Vector3.ZERO
		for nv in arrays[Mesh.ARRAY_NORMAL]:
			nsum += nv
		var normal := (g.basis * nsum).normalized()
		mi.get_parent().remove_child(mi)
		var part := parts[bits[1]] as MeshInstance3D
		part.add_child(mi)
		mi.transform = (targets[bits[1]] as Transform3D).affine_inverse() * g
		mi.material_override = mat
		mi.visible = false
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		found.append({"idx": int(head[1]), "tex": head[2], "side": head[3], "part": bits[1], "node": mi, "normal": normal})
	found.sort_custom(func(a, b): return a["idx"] < b["idx"])
	_stk = found
	root.queue_free()


func set_stickers_enabled(on: bool) -> void:
	stickers_enabled = on
	sticker_done = 0
	for e in _stk:
		(e["node"] as GeometryInstance3D).visible = false
		(e["node"] as GeometryInstance3D).transparency = 0.0
	paint_changed.emit()


func sticker_pending() -> bool:
	return stickers_enabled and sticker_done < _stk.size()


func sticker_total() -> int:
	return _stk.size()


func sticker_entry(i: int) -> Dictionary:
	return _stk[i] if i >= 0 and i < _stk.size() else {}


func sticker_label(i: int) -> String:
	var e := sticker_entry(i)
	if e.is_empty():
		return ""
	var side := "left" if e["side"] == "L" else "right"
	var part := String(e["part"]).replace("_", " ").replace(" L ", " ").replace(" R ", " ")
	return "%s - %s side, %s" % [STICKER_NAMES.get(e["tex"], e["tex"]), side, part]


func sticker_texture(i: int) -> Texture2D:
	var e := sticker_entry(i)
	return load("res://assets/kits/wolf/stickers/%s.png" % e["tex"]) if not e.is_empty() else null


func sticker_target(i: int) -> Vector3:
	var n := sticker_entry(i)["node"] as MeshInstance3D
	return n.global_transform * n.get_aabb().get_center()


func sticker_normal(i: int) -> Vector3:
	return (sticker_entry(i)["normal"] as Vector3)


## Click on the blinking spot to stick the current sticker.
func try_place_sticker(cam: Camera3D, screen_pos: Vector2) -> bool:
	if not (is_complete() and not paint_pending() and sticker_pending()):
		return false
	var c := sticker_target(sticker_done)
	if cam.is_position_behind(c) or cam.unproject_position(c).distance_to(screen_pos) > 80.0:
		return false
	var n := sticker_entry(sticker_done)["node"] as GeometryInstance3D
	n.transparency = 0.6
	create_tween().tween_property(n, "transparency", 0.0, 0.25)
	sticker_done += 1
	if _snip_player:
		AudioManager.play(_snip_player)
	paint_changed.emit()
	return true


func _process(dt: float) -> void:
	_time += dt
	if _drag != null and hand_mode:
		_apply_hold(dt)
	if is_complete() and not paint_pending() and sticker_pending():
		var n := sticker_entry(sticker_done)["node"] as GeometryInstance3D
		n.visible = true
		n.transparency = 0.5 + 0.4 * sin(_time * 7.0)


## Debug / test helper: finish the current paint step instantly.
func debug_finish_coat() -> void:
	if not paint_pending():
		return
	for key in paint_required():
		_paint_prog[key] = 1.0
		(_paint_mats[key] as ShaderMaterial).set_shader_parameter("prog", 1.0)
	paint_step += 1
	_paint_refresh()


## Debug / test helper: stick the next sticker.
func debug_place_sticker() -> void:
	if sticker_pending() and not paint_pending():
		(sticker_entry(sticker_done)["node"] as GeometryInstance3D).transparency = 0.0
		sticker_done += 1
		paint_changed.emit()


# ---------------------------------------------------------------- save / resume the whole build

static func _xf_to(x: Transform3D) -> Array:
	var q := x.basis.orthonormalized().get_rotation_quaternion()
	return [x.origin.x, x.origin.y, x.origin.z, q.x, q.y, q.z, q.w]


static func _xf_from(a: Array) -> Transform3D:
	return Transform3D(Basis(Quaternion(a[3], a[4], a[5], a[6])), Vector3(a[0], a[1], a[2]))


func export_state() -> Dictionary:
	var d := {"runner_open": runner_open.duplicate(), "prep_ahead": prep_ahead, "parts": {}, "units": {}, "attached": [],
		"paint": {"enabled": paint_enabled, "step": paint_step, "prog": _paint_prog.duplicate()},
		"stickers": {"enabled": stickers_enabled, "done": sticker_done}}
	for k in parts:
		var mi := parts[k] as MeshInstance3D
		var gc: Array = []
		for g in _gates.get(k, []):
			gc.append(bool(g["cut"]))
		d["parts"][k] = {"gates": gc, "cut": cut[k], "placed": placed[k], "xf": _xf_to(mi.global_transform) if (cut[k] and not placed[k]) else [], "slot": prep_slot.get(k, -1)}
	for m in modules:
		if m.attached:
			d["attached"].append(m.name)
		elif m.unit != null:
			d["units"][m.name] = _xf_to(m.unit.global_transform)
	return d


func import_state(d: Dictionary) -> void:
	_quiet = true
	prep_ahead = bool(d.get("prep_ahead", false))
	for rn in d.get("runner_open", {}):
		if d["runner_open"][rn] and runner_nodes.has(rn):
			runner_open[rn] = true
			set_runner_visible(rn, true)
	var loose: Array = []
	for k in d.get("parts", {}):
		if not parts.has(k):
			continue
		var e: Dictionary = d["parts"][k]
		if not e.get("cut", false) and _gates.has(k):
			var gi := 0
			for gcut in e.get("gates", []):
				if gcut and gi < (_gates[k] as Array).size() and not _gates[k][gi]["cut"]:
					_cut_gate_visual(_gates[k][gi])
				gi += 1
		if e.get("cut", false):
			cut[k] = true
			_free_gates(k)
			if _num_labels.has(k):
				(_num_labels[k] as Label3D).visible = false
		if e.get("placed", false):
			var mi := parts[k] as MeshInstance3D
			mi.visible = true
			_place(k, false)
		elif e.get("cut", false) and (e.get("xf", []) as Array).size() == 7:
			loose.append(k)
			var mi2 := parts[k] as MeshInstance3D
			mi2.visible = true
			_set_pick_enabled(mi2, true)
			mi2.global_transform = _xf_from(e["xf"])
			var sl := int(e.get("slot", -1))
			if sl >= 0:
				prep_slot[k] = sl
	for mn in d.get("units", {}):
		for m in modules:
			if m.name == mn and m.unit != null:
				m.unit.global_transform = _xf_from(d["units"][mn])
	for mn in d.get("attached", []):
		for m in modules:
			if m.name == mn and not m.attached and m.unit != null:
				_attach_unit(m, false)
	var pd: Dictionary = d.get("paint", {})
	if pd.get("enabled", false):
		set_paint_enabled(true)
		for k in pd.get("prog", {}):
			if _paint_mats.has(k):
				_paint_prog[k] = float(pd["prog"][k])
				(_paint_mats[k] as ShaderMaterial).set_shader_parameter("prog", float(pd["prog"][k]))
		paint_step = int(pd.get("step", 0))
		# (_paint_refresh below puts the original material back on finished parts)
		_paint_refresh()
	var sd: Dictionary = d.get("stickers", {})
	if sd.get("enabled", false):
		set_stickers_enabled(true)
		sticker_done = int(sd.get("done", 0))
		for i in mini(sticker_done, _stk.size()):
			(_stk[i]["node"] as GeometryInstance3D).visible = true
		paint_changed.emit()
	_quiet = false
	_refresh_locks()
	_refresh_markers()
