class_name StationComputer
extends Station
## The studio computer. HobbyOS lives in a SubViewport: its picture is mapped onto the curved monitor, and while the
## player sits at the computer the same picture is drawn pixel for pixel over the screen, with every input forwarded to it.

const REPEAT_FREE_KIT := 50            # a second box of the free starter kit
const FOV := 24.0                      # a long lens: the curved screen reads almost flat and text is not distorted
const FILL := 0.955                     # share of the window width the whole monitor takes

var os: HobbyOs
var screen: SubViewport
var is_open := false
var _mesh: MeshInstance3D
var _lit: StandardMaterial3D
var _dark: StandardMaterial3D
var _overlay: TextureRect
var _wait := -1.0
var _was_fov := 75.0
var _lo := Vector3(-336.4, 31.4, -175.2)        # screen bounds, room cm
var _hi := Vector3(-331.7, 63.2, -94.6)
var _monitor := AABB(Vector3(-374, 12, -178), Vector3(45, 53, 85))


## Make the screen once: the desktop appears on the monitor in the room.
func build_screen() -> void:
	_was_fov = hub.rig.camera.fov            # the room lens; read once, never in the middle of a move
	var monitor := hub.room.placed.get("monitor") as Node3D
	var src := monitor.find_child("ScreenSurface", true, false) as MeshInstance3D if monitor != null else null
	var k := Workbench.KIT_SCALE
	var mb := hub.bounds("monitor")
	if mb.size != Vector3.ZERO:
		_monitor = AABB(mb.position * k, mb.size * k)
	var arrays := []
	var pts := PackedVector3Array()
	if src != null:
		arrays = src.mesh.surface_get_arrays(0)
		for p in arrays[Mesh.ARRAY_VERTEX]:
			pts.append(hub.room.to_local(src.global_transform * (p as Vector3)))
	if not pts.is_empty():
		_lo = pts[0]
		_hi = pts[0]
		for p in pts:
			_lo = _lo.min(p)
			_hi = _hi.max(p)
	screen = SubViewport.new()
	screen.name = "ScreenViewport"
	screen.disable_3d = true
	screen.gui_embed_subwindows = true
	screen.size_2d_override_stretch = true
	screen.handle_input_locally = true
	_size_screen(1280.0)
	hub.add_child(screen)
	os = HobbyOs.new()
	screen.add_child(os)
	os.setup(self)
	screen.render_target_update_mode = SubViewport.UPDATE_ONCE
	if pts.is_empty():
		return
	# the same surface with flat coordinates, a hair in front of the glass
	var uvs := PackedVector2Array()
	var verts := PackedVector3Array()
	for p in pts:
		uvs.append(Vector2((_hi.z - p.z) / (_hi.z - _lo.z), (_hi.y - p.y) / (_hi.y - _lo.y)))
		verts.append(p + Vector3(0.12, 0, 0))
	var out := []
	out.resize(Mesh.ARRAY_MAX)
	out[Mesh.ARRAY_VERTEX] = verts
	out[Mesh.ARRAY_TEX_UV] = uvs
	out[Mesh.ARRAY_INDEX] = arrays[Mesh.ARRAY_INDEX]
	var am := ArrayMesh.new()
	am.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, out)
	_mesh = MeshInstance3D.new()
	_mesh.name = "HobbyScreen"
	_mesh.mesh = am
	_mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_lit = StandardMaterial3D.new()
	_lit.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_lit.cull_mode = BaseMaterial3D.CULL_DISABLED
	_lit.albedo_texture = screen.get_texture()
	_dark = StandardMaterial3D.new()
	_dark.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_dark.cull_mode = BaseMaterial3D.CULL_DISABLED
	_dark.albedo_color = Color("#05080d")
	_mesh.material_override = _lit
	hub.room.add_child(_mesh)


## `px` is how wide the screen is in window pixels; the desktop is laid out 760 - 1280 wide (narrower means bigger
## text: the player's "text size") and rendered at the real pixel size.
func _size_screen(px: float) -> void:
	var aspect := maxf((_hi.z - _lo.z) / maxf(_hi.y - _lo.y, 0.01), 1.0)
	var logical := clampf(px / text_scale(), 760.0, 1280.0)
	var real := clampf(px, 640.0, 2048.0)
	screen.size = Vector2i(roundi(real), roundi(real / aspect))
	screen.size_2d_override = Vector2i(roundi(logical), roundi(logical / aspect))


func text_scale() -> float:
	return float(hub.col.social.get("text", 1.15))


func set_text_scale(v: float) -> void:
	hub.col.social["text"] = v
	hub.col.save()
	if is_instance_valid(_overlay):
		_place(screen_rect())
	os.refresh.call_deferred()


func title() -> String:
	return ""


func view() -> Array:
	var vp := hub.get_viewport().get_visible_rect().size
	var aspect := vp.x / maxf(vp.y, 1.0)
	var half := tan(deg_to_rad(FOV) * 0.5)
	var dist := maxf(_monitor.size.z / 2.0 / (FILL * half * aspect), 20.0 / (FILL * half))
	return [Vector3(_hi.x, (_lo.y + _hi.y) / 2.0, (_lo.z + _hi.z) / 2.0), dist, PI / 2.0, 0.0, 20.0, 400.0]


func panel_width() -> float:
	return 0.0


func enter(arg: Variant) -> void:
	is_open = true
	hub.rig.camera.create_tween().set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT).tween_property(hub.rig.camera, "fov", FOV, 0.6)
	var names := {"Kit store": "market", "Tools and paints": "supply", "Hobby feed": "live", "Collection": "collection"}
	if arg is String:
		os.current = String(names.get(arg, arg if HobbyOs.APPS.has(arg) else ""))
	screen.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	os.refresh()
	_wait = 0.65


func exit() -> void:
	is_open = false
	_wait = -1.0
	if is_instance_valid(_overlay):
		_overlay.queue_free()
	_overlay = null
	if _mesh != null:
		_mesh.material_override = _lit
	screen.render_target_update_mode = SubViewport.UPDATE_ONCE       # the desktop stays on the monitor, undrawn
	hub.rig.camera.create_tween().set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT).tween_property(hub.rig.camera, "fov", _was_fov, 0.5)


func leave() -> void:
	hub.leave_computer()


## Where the screen appears in the window.
func screen_rect() -> Rect2:
	var cam := hub.rig.camera
	var k := Workbench.KIT_SCALE
	var y := (_lo.y + _hi.y) / 2.0
	var z := (_lo.z + _hi.z) / 2.0
	var left := cam.unproject_position(Vector3(_hi.x, y, _hi.z) / k).x
	var right := cam.unproject_position(Vector3(_hi.x, y, _lo.z) / k).x
	var top := cam.unproject_position(Vector3(_lo.x, _hi.y, z) / k).y
	var bottom := cam.unproject_position(Vector3(_lo.x, _lo.y, z) / k).y
	return Rect2(left, top, right - left, bottom - top)


func process(dt: float) -> void:
	if _wait > 0.0:
		_wait -= dt
		if _wait <= 0.0:
			_arrive()
	elif is_instance_valid(_overlay):
		var r := screen_rect()
		if r.position.distance_to(_overlay.position) > 1.0 or r.size.distance_to(_overlay.size) > 1.0:
			_place(r)


func _arrive() -> void:
	_overlay = TextureRect.new()
	_overlay.name = "ScreenOverlay"
	_overlay.texture = screen.get_texture()
	_overlay.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_overlay.stretch_mode = TextureRect.STRETCH_SCALE
	_overlay.mouse_filter = Control.MOUSE_FILTER_IGNORE
	hub.ui_root().add_child(_overlay)
	_place(screen_rect())
	os.refresh()
	if _mesh != null:
		_mesh.material_override = _dark


func _place(r: Rect2) -> void:
	_overlay.position = r.position.round()
	_overlay.size = r.size.round()
	_size_screen(_overlay.size.x * hub.get_viewport().get_final_transform().get_scale().x)


## Every event while at the computer ends here: nothing reaches the room, the camera or the workbench.
func handle(event: InputEvent) -> void:
	if event is InputEventKey and event.keycode == KEY_ESCAPE:
		if event.pressed and not event.echo and not os.escape():
			leave()
		return
	if not is_instance_valid(_overlay):
		return
	var ev := event
	if event is InputEventMouse:
		var scale := Vector2(screen.size_2d_override) / _overlay.size
		ev = event.duplicate()
		ev.position = (event.position - _overlay.position) * scale
		ev.global_position = ev.position
		if event is InputEventMouseMotion:
			ev.relative = event.relative * scale
		elif event.pressed and not Rect2(Vector2.ZERO, Vector2(screen.size_2d_override)).has_point(ev.position):
			return                        # a click on the bezel or the room does nothing
	screen.push_input(ev, true)


# ------------------------------------------------------------------ the store's rules (also used by the shelves)

static func pieces(id: String) -> int:
	return 27 if id == "wolf" else (KitDefs.pipeline_data(id)["numbers"] as Dictionary).size()


static func level_of(id: String) -> int:
	var n := pieces(id)
	return 1 if n <= 32 else (2 if n <= 44 else 3)


static func price_of(id: String) -> int:
	var p: int = KitDefs.get_def(id)["price"]
	return p if p > 0 else REPEAT_FREE_KIT


## What the box costs this player now. Nobody gets stuck: with no sealed box of anything and too little money for another
## starter kit, the starter box is on the house.
static func price_now(id: String, eco: Economy, col: Collection) -> int:
	var price := price_of(id)
	if id == "wolf" and eco.money < price and col.stock.values().all(func(n): return int(n) <= 0):
		return 0
	return price


## "" on success. A first purchase follows the follower gate; further boxes only need the money.
func buy_kit(id: String) -> String:
	var def := KitDefs.get_def(id)
	var price := price_now(id, hub.eco, hub.col)
	if not hub.eco.has_kit(id):
		var why := hub.eco.buy_kit(id, int(def["price"]), int(def["need_followers"]))
		if why != "":
			return why
	else:
		if not hub.eco.afford(price):
			return "Needs $%d" % price
		hub.eco.spend(price)
		hub.eco.save()
	hub.col.add_box(id)
	hub.refresh_world()
	hub.main.call("express_receipt", id)
	return ""


## Fly to wherever a model is.
func locate(uid: String) -> void:
	var m := hub.col.model(uid)
	match String(m.get("loc", "")):
		"cabinet": hub.go("cabinet", String(m["slot"]))
		"photo": hub.go("photo")
		"paint": hub.go("paint")
		"bench": hub.to_bench()
		"storage": hub.go("cabinet", {"place": uid})
