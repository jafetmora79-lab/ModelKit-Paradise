class_name StationHub
extends Node
## The hobby room as the game's hub: pick a piece of furniture, the camera flies there and its station opens.
## `current` is "" at the workbench (the ordinary building game), "room" for the overview, else a station id.

## station id -> [button text, room slots that can be clicked to go there]
const STATIONS := {
	"bench": ["Workbench", ["workbench_body"]],
	"computer": ["Computer", ["computer_desk", "monitor", "keyboard_mouse", "mouse", "pc_tower"]],
	"paint": ["Painting", ["paint_desk", "spray_booth", "paint_rack"]],
	"photo": ["Photography", ["photo_table", "light_tent", "softbox_light", "softbox_light_2", "tripod_camera"]],
	"cabinet": ["Display", ["display_cabinet"]],
	"shelves": ["Kit shelves", ["kit_shelf"]],
	"organizer": ["Tools", ["tool_organizer"]],
}

const NAV_ICON := {"bench": "tools", "computer": "market", "paint": "paint", "photo": "camera", "cabinet": "trophy", "shelves": "collection", "organizer": "wrench", "back": "home"}
const TILES := {"bench": "kitmarket", "computer": "home", "paint": "brush", "photo": "photo", "cabinet": "cabinet", "shelves": "collection", "organizer": "tools", "back": "home"}
const ICONS := {"bench": "bench", "computer": "monitor", "paint": "brush", "photo": "camera", "cabinet": "cabinet",
	"shelves": "shelves", "organizer": "tools"}

var main: Node3D
var rig: OrbitCamera
var room: HobbyRoom
var eco: Economy
var col: Collection
var wf: Workbench
var kit: Kit
var current := ""
var station: Station
var nippers_away := false
var message := ""

var _stations := {}
var _ui: CanvasLayer
var _root: Control
var _title: Label
var _bar: HBoxContainer
var _side: PanelContainer
var _box: VBoxContainer
var _msg: Label
var _fold: Button                  # hide / show the station panel
var _folded := false
var _tags := {}                  # station id -> floating label over its furniture
var _scroll: ScrollContainer
var _limits := [50.0, 600.0]
var _anchor := Vector3.ZERO         # the point a station looks at; panning cannot wander far from it
var _pan_range := 1e9
var _settle := 0.0
var _press := Vector2.INF
var _hidden: Array[Node3D] = []  # furniture moved out of the camera's way while at a station
var _away_parts := false
var back_to := "room"             # where leaving the computer returns to
var _bench_timer := 0.0


func setup(m: Node3D) -> void:
	main = m
	await FrameBudget.breathe()
	rig = main.rig
	await FrameBudget.breathe()
	rig.bench_window_limit = func() -> float:
		return (HobbyRoom.Z1 - 26.0) / Workbench.KIT_SCALE if current == "" else INF
	eco = main.economy
	await FrameBudget.breathe()
	col = main.col
	await FrameBudget.breathe()
	wf = main.wf
	await FrameBudget.breathe()
	kit = main.kit
	await FrameBudget.breathe()
	room = (main.bench_node as Workshop).room
	await FrameBudget.breathe()
	_stations = {"cabinet": StationCabinet.new(), "photo": StationPhoto.new(), "paint": StationPaint.new(),
		"computer": StationComputer.new(), "shelves": StationShelves.new(), "organizer": StationTools.new(), "play": StationPlay.new()}
	for id in _stations:
		(_stations[id] as Station).hub = self
	_build_ui()
	await FrameBudget.breathe()
	_stations["computer"].build_screen()
	await FrameBudget.breathe()
	await refresh_world()
	await FrameBudget.breathe()


# ------------------------------------------------------------------ moving about

## True while the pointer is over the station panel or the top bar (a click there is for the interface).
func over_panel(pos: Vector2) -> bool:
	var guides := main.get_node_or_null("Guides") as Guides
	if guides != null and guides.over_card(pos):
		return true
	if _ui == null or not _ui.visible:
		return false
	return (_side != null and _side.visible and _side.get_global_rect().has_point(pos)) or (_bar != null and _bar.visible and _bar.get_global_rect().has_point(pos))


func is_flying() -> bool:
	return _settle > 0.0


func away() -> bool:
	return current != ""


func _wrapping() -> bool:
	if wf == null or wf.unwrap == null or not wf.unwrap.busy():
		return false
	wf.say("Finish unwrapping the box first (or use Quick unwrap)")
	return true


func show_room() -> void:
	if _wrapping():
		return
	_leave_station()
	_leave_bench()
	current = "room"
	rig.room_scale = Workbench.KIT_SCALE
	# a doll's-house view: the ceiling and the near wall are lifted away so that every station can be seen and clicked
	_hide_shell(true)
	_fly([Vector3(0, -55, -135), 540.0, PI, 1.0, 250.0, 700.0])
	_ui.visible = true
	_refresh()


func go(id: String, arg: Variant = null) -> void:
	if id == "room":
		show_room()
		return
	if id == "bench":
		to_bench()
		return
	if not _stations.has(id) or _wrapping():
		return
	var from := current
	_leave_station()
	_leave_bench()
	_hide_shell(false)
	if id == "computer" and from != "computer":
		back_to = "bench" if from == "" else "room"
	if id == "play" and from != "play":
		(_stations[id] as StationPlay).from = from
	current = id
	rig.room_scale = 0.0
	station = _stations[id]
	message = ""
	_ui.visible = true
	station.enter(arg)
	_fly(station.view())
	_refresh()


func to_bench() -> void:
	_leave_station()
	_hide_shell(false)
	current = ""
	rig.room_scale = 0.0
	_ui.visible = false
	rig.camera.h_offset = 0.0
	(main.bench_node as Workshop).lamp_spot.shadow_enabled = true
	rig.enabled = false
	rig.min_distance = 2.0
	rig.max_distance = 90.0
	main._hud.visible = true           # _leave_station() above already refreshed the world
	var v := wf.home_view()
	rig.go(v[0], v[1], Workbench.HOME[1], Workbench.HOME[2])


func _leave_bench() -> void:
	if wf.mode != "bench":
		wf.leave_mode(false)
	wf._close_panel()
	wf.save()
	main._hud.visible = false
	rig.enabled = true


func _leave_station() -> void:
	rig.clear_lens()
	if station != null:
		station.exit()
		station = null
	for n in _hidden:
		if is_instance_valid(n):
			n.visible = true
	_hidden.clear()
	refresh_world()


## Temporarily take a piece of furniture out of the view (it stands between the camera and the work).
func hide_furniture(slot: String) -> void:
	if room.placed.has(slot) and (room.placed[slot] as Node3D).visible:
		(room.placed[slot] as Node3D).visible = false
		_hidden.append(room.placed[slot])
	var on_top := room.get_node_or_null("OwnedTools/CartTools") as Node3D
	if slot == "tool_cabinet" and on_top != null:       # what lies on it goes with it
		on_top.visible = false
		_hidden.append(on_top)


func _hide_shell(hide: bool) -> void:
	for n in ["Ceiling", "NearWall"]:
		var node := room.get_node_or_null(n) as Node3D
		if node != null:
			node.visible = not hide


func _fly(v: Array) -> void:
	_limits = [v[4], v[5]]
	_anchor = (v[0] as Vector3) / Workbench.KIT_SCALE
	_pan_range = float(v[5]) * 0.35 / Workbench.KIT_SCALE
	rig.min_distance = float(v[4]) / Workbench.KIT_SCALE
	rig.max_distance = float(v[5]) / Workbench.KIT_SCALE
	_settle = 0.7
	rig.enabled = true
	if v.size() > 6:                 # optional straight-on lens: [.., fov]; the shift clear of the side panel follows the panel's width
		rig.lens_fov = float(v[6])
	rig.go((v[0] as Vector3) / Workbench.KIT_SCALE, float(v[1]) / Workbench.KIT_SCALE, v[2], v[3])


## Open another kit on the workbench (or resume it). The scene is rebuilt around the new kit; nothing is lost.
func start_kit(id: String) -> String:
	wf.save()
	var why := col.can_start(id)
	if why != "":
		return why
	wf._loading = true                        # the outgoing bench must not write over what `start` sets up
	col.start(id)
	KitDefs.selected = id
	get_tree().root.set_meta("hub_open", "bench")
	get_tree().reload_current_scene.call_deferred()       # after the click that asked for it has finished travelling
	return ""


# ------------------------------------------------------------------ the world follows the collection

## Put every model where the collection says it is.
func refresh_world() -> void:
	await room.populate(eco.owned, eco.posts, col)
	await FrameBudget.breathe()
	_stations["photo"].stage()
	await FrameBudget.breathe()
	_stations["paint"].stage()
	await FrameBudget.breathe()
	await _stations["shelves"].stock_shelves()
	await FrameBudget.breathe()
	_stations["organizer"].lay_out_tools()
	await FrameBudget.breathe()
	_apply_bench()
	await FrameBudget.breathe()


## Web: the browser builds a graphics program for every kind of surface the first time the studio lamps shine on it, about 150 ms
## each and all in one frame: a 5 s freeze on the first visit to the photo booth. So it is done here, behind the loading screen:
## the booth is set up as in a visit and the room is drawn under its lamps, a few objects per frame.
static var warm := OS.has_feature("web")              # still to be done


func warm_up_booth() -> void:
	if not warm:
		return
	warm = false                                          # once: the programs stay when another kit is started
	var booth: StationPhoto = _stations["photo"]
	var seen := []                                        # [object, its layers]
	for n in get_tree().root.find_children("*", "GeometryInstance3D", true, false):
		if (n as GeometryInstance3D).is_visible_in_tree():
			seen.append([n, (n as GeometryInstance3D).layers])
			(n as GeometryInstance3D).layers = 0
	booth.warming = true
	booth.enter(null)
	booth.warming = false
	var cam := Camera3D.new()                              # sees the whole room at once
	room.add_child(cam)
	cam.far = 2000.0
	cam.fov = 60.0
	cam.global_position = room.to_global(Vector3.ZERO) + Vector3(0, 55, -75)
	cam.look_at(room.to_global(Vector3.ZERO), Vector3.FORWARD)
	cam.make_current()
	await FrameBudget.wait_frame()
	var t := Time.get_ticks_msec()
	await FrameBudget.wait_frame()
	var frames := clampi(1000 / maxi(Time.get_ticks_msec() - t, 1), 4, 24)       # a slow computer gets fewer, bigger steps
	var step := maxi(ceili(float(seen.size()) / frames), 1)
	for i in range(0, seen.size(), step):
		for e in seen.slice(i, i + step):
			if is_instance_valid(e[0]):
				(e[0] as GeometryInstance3D).layers = e[1]
		FrameBudget.progress(lerpf(0.9, 0.99, float(i) / seen.size()))
		await FrameBudget.wait_frame()
	await FrameBudget.wait_frame()
	rig.camera.make_current()
	cam.queue_free()
	booth.exit()
	for n in _hidden:
		if is_instance_valid(n):
			n.visible = true
	_hidden.clear()


## Send a model back to its compartment if it has one and it is free, else to storage.
func send_home(uid: String) -> void:
	var m := col.model(uid)
	if m.is_empty():
		return
	if String(m["slot"]) != "":
		var probe := ModelView.build(m)                     # a pose can make the model too wide for its compartment
		var fits := StationCabinet.fits(ModelView.cabinet_size(probe, float(m.get("yaw", 0.0))))
		probe.free()
		if fits and col.move(uid, "cabinet"):
			return
		if not fits:
			say("This pose is too big for its compartment: the model went to storage. Reset the pose to display it again")
	col.move(uid, "storage")


## Only one model fits in the tent or the booth: whatever was there goes home.
func claim(uid: String, loc: String) -> void:
	for m in col.models:
		if m["loc"] == loc and m["uid"] != uid:
			send_home(m["uid"])
	col.move(uid, loc)
	refresh_world()


## The model the bench build produced, registering it the first time the build is complete.
func bench_model() -> Dictionary:
	var id := String(kit.def["id"])
	if (wf.done or wf._celebrated) and not kit.finish_pending():
		var stickers := kit.stickers_enabled and kit.sticker_done > 0
		var known := col.model(String(col.builds.get(id, "")))
		if known.is_empty() or bool(known.get("stickers", false)) != stickers:
			var made := col.register_build(id, wf.finish, stickers)
			if wf.studio != null and wf.studio.own_way and not made.has("art"):
				made["art"] = {"rev": 0, "base": "primer"}
				col.save()
	wf.sync_quality()
	var m := col.model(String(col.builds.get(id, "")))
	_wear(m)
	return m


var _worn_sig := 0


## The finished model on the bench wears the paint the player gave it at the booth.
func _wear(m: Dictionary) -> void:
	var painted: bool = not m.is_empty() and m["loc"] == "bench" and (wf.done or wf._celebrated) \
		and (ModelView.PaintArt.is_custom(m) or m.has("art") or not (m.get("colors", {}) as Dictionary).is_empty())
	var sig := [kit.get_instance_id(), m["uid"], m.get("colors", {}), m.get("art", {}), m.get("topcoat", "")].hash() if painted else 0
	if sig == _worn_sig:
		return
	_worn_sig = sig
	var look := {}
	if painted:
		var probe := ModelView.build(m)
		for mi in ModelView.parts(probe):
			look[String((mi as Node).name)] = (mi as MeshInstance3D).material_override
		probe.free()
	if painted or not kit.worn.is_empty():
		kit.wear(look)


## What stands on the workbench: hide the finished model while it is elsewhere, and the box once it went back to the shelf.
func _apply_bench() -> void:
	if wf == null or kit == null:
		return
	var m := col.model(String(col.builds.get(String(kit.def["id"]), "")))
	var model_gone: bool = not m.is_empty() and m["loc"] != "bench"
	if model_gone or _away_parts:
		for k in kit.parts:
			(kit.parts[k] as Node3D).visible = not model_gone
		_away_parts = model_gone
	for uid in wf._objs:
		var o := wf._objs[uid] as PhysObj
		var gone: bool = (col.bench_empty and uid != "nippers" and uid != "tray") \
			or (model_gone and o.has_meta("members") and (o.get_meta("members") as Dictionary).size() == kit.parts.size()) \
			or (uid == "nippers" and nippers_away)
		if gone and not o.has_meta("away"):
			o.set_meta("away", [o.collision_layer, o.freeze])
			o.visible = false
			o.collision_layer = 0
			o.freeze = true
		elif not gone and o.has_meta("away"):
			var was: Array = o.get_meta("away")
			o.remove_meta("away")
			o.visible = true
			o.collision_layer = was[0]
			o.freeze = was[1]


# ------------------------------------------------------------------ per frame and input

func _process(dt: float) -> void:
	if FrameBudget.loading:          # the node is in the tree while its set-up is still being spread over frames
		return
	if wf == null:
		return
	col.clock += dt
	_bench_timer -= dt
	if _bench_timer <= 0.0:
		_bench_timer = 0.4
		var id := String(kit.def["id"])
		if not wf.lid_on and not col.bench_empty:
			col.mark_opened(id)
		if current != "photo":                        # nothing of the workbench is simulated while photographing
			bench_model()
		if int(col.clock) % 30 == 0:
			col.save()
		var pc := _stations["computer"] as StationComputer
		for note in SafeSave.notes:
			pc.os.notify(note)
			say(note)
		SafeSave.notes.clear()
		var news: Array = Commissions.tick(col, eco) + Progress.tick(col, eco) + Achievements.tick(col, eco) + Sponsors.tick(col, eco)
		if not news.is_empty() and not Relaxed.quiet():
			AudioManager.get_or_create(get_tree()).cue("achievement", -10.0, "UI")
		for text in news:
			pc.os.notify(text)
			if not Relaxed.quiet():          # relaxed: the computer keeps the news for later
				say(text)
			if current == "computer":
				pc.os.refresh_for_news()
		if nippers_away and wf.mode == "cut":
			nippers_away = false
		if current != "photo":
			_apply_bench()
	if not away():
		# at the bench the view stays over the desk: no panning off into the room, no zooming out past the desk
		if _settle == 0.0 and wf.mode != "":
			rig.target = Vector3(clampf(rig.target.x, -Workbench.HALF_X, Workbench.HALF_X), clampf(rig.target.y, -4.0, 16.0), clampf(rig.target.z, -Workbench.HALF_Z - 8.0, Workbench.HALF_Z))
			rig.distance = clampf(rig.distance, 1.5, Workbench.ZOOM_MAX)
			rig.pitch = clampf(rig.pitch, 0.05, 1.5)
		return
	_settle = maxf(_settle - dt, 0.0)
	if _settle == 0.0:
		rig.distance = clampf(rig.distance, _limits[0] / Workbench.KIT_SCALE, _limits[1] / Workbench.KIT_SCALE)
		rig.pitch = clampf(rig.pitch, -0.05, 1.35)
		rig.target = rig.target.clamp(Vector3(-340, -76, -330) / Workbench.KIT_SCALE, Vector3(340, 120, 95) / Workbench.KIT_SCALE)
		rig.target = _anchor + (rig.target - _anchor).limit_length(_pan_range)
	var vp := get_viewport().get_visible_rect().size
	var free := station.panel_width() if station != null else 0.0
	var wpp := 2.0 * rig.distance * tan(deg_to_rad(rig.camera.fov) * 0.5) / maxf(vp.y, 1.0)
	if rig.lens_fov > 0.0:
		rig.camera.h_offset = 0.0                         # straight-on lens: the picture is shifted off-axis, the camera never moves sideways
		rig.lens_shift_px = lerpf(rig.lens_shift_px, free * 0.5, minf(dt * 6.0, 1.0))
	else:
		rig.camera.h_offset = lerpf(rig.camera.h_offset, free * 0.5 * wpp, minf(dt * 6.0, 1.0))
	if station != null:
		station.process(dt)
	_place_tags()


## The computer takes every key and mouse event before anything else can see it.
func _input(event: InputEvent) -> void:
	if FrameBudget.loading:
		return
	var guides := main.get_node_or_null("Guides") as Guides
	if guides != null:
		if event is InputEventMouse and guides.over_card(event.position):
			return                                        # the tutorial card's own buttons (the computer would swallow the click)
		if guides.blocks(event):
			get_viewport().set_input_as_handled()
			return
	if current == "paint" and station is StationPaint and (station as StationPaint).handle(event):
		get_viewport().set_input_as_handled()
		return
	if station is StationPlay and (station as StationPlay).busy() and (event is InputEventMouseMotion or event is InputEventMouseButton):
		if (station as StationPlay).handle(event):        # a piece in the hand follows the pointer over the panel too
			get_viewport().set_input_as_handled()
		return
	if station is StationPhoto and (station as StationPhoto).dragging() and (event is InputEventMouseMotion or event is InputEventMouseButton):
		if (station as StationPhoto).handle(event):
			get_viewport().set_input_as_handled()
		return
	if current != "computer" or station == null:
		return
	if is_instance_valid(main.receipt_layer) and event is InputEventMouse:   # a click closes the receipt, never the shop under it
		if event is InputEventMouseButton and event.pressed:
			main.receipt_layer.queue_free()
		get_viewport().set_input_as_handled()
		return
	if event is InputEventMouse or event is InputEventKey:
		get_viewport().set_input_as_handled()             # first: a button may change kits, which takes this node out of the tree
		(station as StationComputer).handle(event)


func leave_computer() -> void:
	if back_to == "bench":
		to_bench()
	else:
		show_room()


func _unhandled_input(event: InputEvent) -> void:
	if FrameBudget.loading:
		return
	if not away():
		return
	if event is InputEventKey and event.pressed and not event.echo and event.keycode == KEY_ESCAPE:
		back()
		get_viewport().set_input_as_handled()
		return
	if station is StationPlay and (station as StationPlay).handle(event):
		get_viewport().set_input_as_handled()
		return
	if station is StationPhoto:
		(station as StationPhoto).handle(event)           # a press on a piece starts a drag; without movement it stays a click
	if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT:
		if event.pressed:
			_press = event.position
		elif _press.distance_to(event.position) < 8.0:
			var cat := RoomCat.get_in(main)
			if current == "room" and cat != null and cat.click(event.position):
				pass                        # a stroke, not a trip to the furniture behind
			elif current == "room":
				var id := station_at(event.position)
				if id != "":
					go(id)
			elif station != null:
				station.click(event.position)
		get_viewport().set_input_as_handled()


func back() -> void:
	if current == "room":
		to_bench()
	elif current == "play" and (station as StationPlay).from in ["", "cabinet", "computer"]:       # back to where the model was taken from
		go("bench" if (station as StationPlay).from == "" else (station as StationPlay).from)
	else:
		show_room()


## Which station's furniture is under the pointer in the overview.
func station_at(pos: Vector2) -> String:
	var cam := rig.camera
	var from := cam.project_ray_origin(pos)
	var dir := cam.project_ray_normal(pos)
	var best := ""
	var near := 1e18
	for id in STATIONS:
		for slot in STATIONS[id][1]:
			var bb := bounds(slot)
			if bb.size == Vector3.ZERO:
				continue
			var hit = bb.intersects_ray(from, dir)
			if hit != null:
				var d := from.distance_to(hit) - (1000.0 if id == "organizer" else 0.0)      # it stands on the bench: it wins
				if d < near:
					near = d
					best = id
	return best


## World bounds (units) of a piece of furniture.
func bounds(slot: String) -> AABB:
	var out := AABB()
	if not room.placed.has(slot):
		return out
	var first := true
	for n in (room.placed[slot] as Node3D).find_children("*", "MeshInstance3D", true, false):
		var mi := n as MeshInstance3D
		var a: AABB = mi.global_transform * mi.get_aabb()
		out = a if first else out.merge(a)
		first = false
	return out


# ------------------------------------------------------------------ the panel

func _build_ui() -> void:
	_ui = CanvasLayer.new()
	_ui.layer = 12
	_ui.visible = false
	add_child(_ui)
	_root = Control.new()
	_root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_root.theme = OsUi.theme()
	rig.ui_blocks = func(pos: Vector2) -> bool:
		if wf != null and is_instance_valid(wf._panel) and wf._panel is CompleteScreen and (wf._panel as CompleteScreen).blocks(pos):
			return true
		for c in [_side, _fold, _bar.get_parent()]:
			if c is Control and (c as Control).is_visible_in_tree() and (c as Control).get_global_rect().has_point(pos):
				return true
		return false
	get_viewport().size_changed.connect(func(): _refresh())
	_ui.add_child(_root)
	for id in STATIONS:
		var tag := Label.new()
		tag.text = STATIONS[id][0]
		tag.mouse_filter = Control.MOUSE_FILTER_STOP      # the name is a target too (the organizer itself is tiny)
		tag.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
		tag.name = "Tag_" + id
		tag.gui_input.connect(func(e: InputEvent):
			if e is InputEventMouseButton and e.button_index == MOUSE_BUTTON_LEFT and not e.pressed:
				go.call_deferred(id))
		var sb := StyleBoxFlat.new()
		sb.bg_color = Color(0.05, 0.07, 0.09, 0.85)
		sb.set_content_margin_all(5)
		sb.set_corner_radius_all(5)
		tag.add_theme_stylebox_override("normal", sb)
		_root.add_child(tag)
		_tags[id] = tag
	_title = Label.new()
	_title.theme_type_variation = "Heading"
	_title.position = Vector2(16, 10)
	_root.add_child(_title)
	_msg = Label.new()
	_msg.position = Vector2(16, 48)
	_msg.add_theme_color_override("font_color", Color(1.0, 0.85, 0.45))
	_root.add_child(_msg)
	_side = PanelContainer.new()
	_side.anchor_left = 1.0
	_side.anchor_right = 1.0
	_side.anchor_bottom = 1.0
	_side.offset_left = -290
	_side.offset_right = -10
	_side.grow_horizontal = Control.GROW_DIRECTION_BEGIN      # content wider than the panel pushes it into the room, never off the screen
	_side.offset_top = 46
	_side.offset_bottom = -58
	_side.mouse_force_pass_scroll_events = false      # scrolling a panel must not zoom the room
	_root.add_child(_side)
	_fold = button(_root, "Hide panel", func():
		_folded = not _folded
		refresh_panel())
	_fold.anchor_left = 1.0
	_fold.anchor_right = 1.0
	_fold.offset_left = -112
	_fold.offset_right = -10
	_fold.offset_top = 8
	_fold.offset_bottom = 38
	var scroll := ScrollContainer.new()
	_scroll = scroll
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.mouse_force_pass_scroll_events = false
	_side.add_child(scroll)
	_box = VBoxContainer.new()
	_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_box.add_theme_constant_override("separation", 6)
	scroll.add_child(_box)
	var low := PanelContainer.new()
	low.mouse_force_pass_scroll_events = false
	low.anchor_top = 1.0
	low.anchor_bottom = 1.0
	low.anchor_right = 1.0
	low.offset_top = -46
	low.add_theme_stylebox_override("panel", UiStyle.flat_panel(Color(0.05, 0.07, 0.11, 0.92), Color(1, 1, 1, 0.08), [10, 5], 0))
	_root.add_child(low)
	_bar = HBoxContainer.new()
	_bar.alignment = BoxContainer.ALIGNMENT_CENTER
	_bar.add_theme_constant_override("separation", 6)
	low.add_child(_bar)


func ui_root() -> Control:
	return _root


func set_chrome(on: bool) -> void:            # off while a photograph is taken
	var guides := main.get_node_or_null("Guides") as Guides
	if guides != null:
		guides.hold(not on)                          # the tutorial card is never part of a photograph
	_ui.visible = on


func say(text: String) -> void:
	message = text
	_msg.text = text


func _refresh() -> void:
	refresh_panel()
	var spot = (main.bench_node as Workshop).lamp_spot       # its shadow only shows on the desk: draw it only at the bench
	if spot != null:
		spot.shadow_enabled = current == ""
	var on_pc := current == "computer"            # the computer has its own way out
	(_bar.get_parent() as Control).visible = not on_pc
	_title.visible = not on_pc
	_msg.visible = not on_pc
	for c in _bar.get_children():
		c.queue_free()
	# narrow windows: text only and smaller, or the last buttons fall off the edge
	var narrow := _root.get_viewport_rect().size.x < 1260.0
	var items := [] if current == "room" else [["Room (Esc)", "back", show_room]]
	for id in STATIONS:
		items.append([STATIONS[id][0], id, go.bind(id) if id != current else Callable()])
	_bar.add_theme_constant_override("separation", 3 if narrow else 6)
	for it in items:
		var active: bool = it[1] == current
		var btn := button(_bar, it[0], it[2] if not active else func(): pass)
		btn.custom_minimum_size = Vector2(0, 32)
		btn.add_theme_font_size_override("font_size", 14)
		if active:
			btn.theme_type_variation = "Primary"          # the station you are at
		if narrow:
			btn.add_theme_font_size_override("font_size", 12)
		elif NAV_ICON.has(it[1]):
			btn.icon = UiStyle.glyph(NAV_ICON[it[1]])
			btn.add_theme_constant_override("icon_max_width", 18)
			btn.add_theme_color_override("icon_normal_color", Color(0.85, 0.9, 0.96))


func refresh_panel() -> void:
	var keep := _scroll.scroll_vertical if _scroll != null else 0
	_refresh_panel_now()
	if _scroll != null and keep > 0:
		await get_tree().process_frame        # the new content has its size next frame; the panel stays where the player was
		if is_instance_valid(_scroll):
			_scroll.scroll_vertical = keep


func _refresh_panel_now() -> void:
	_msg.text = message
	_title.text = "Hobby room - click a station" if current == "room" else (station.title() if station != null else "")
	for c in _box.get_children():
		_box.remove_child(c)
		c.queue_free()
	var has_panel := station != null and station.panel_width() > 0.0
	_side.visible = has_panel and not _folded
	_fold.visible = has_panel
	_fold.text = "Show panel" if _folded else "Hide panel"
	if station != null:
		station.panel(_box)


func _place_tags() -> void:
	for id in _tags:
		var tag := _tags[id] as Label
		tag.visible = current == "room"
		if tag.visible:
			var bb := bounds(STATIONS[id][1][0])
			var at := bb.get_center() + Vector3(0, bb.size.y * 0.5, 0)
			tag.visible = not rig.camera.is_position_behind(at)
			tag.position = rig.camera.unproject_position(at) - tag.size / 2.0


# ------------------------------------------------------------------ small widgets the stations share

static func label(parent: Control, text: String, muted := false) -> Label:
	var l := Label.new()
	l.text = text
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	l.custom_minimum_size = Vector2(40, 0)
	if muted:
		l.theme_type_variation = "Muted"
	parent.add_child(l)
	return l


static func button(parent: Control, text: String, cb: Callable, enabled := true) -> Button:
	var b := Button.new()
	b.text = text
	b.focus_mode = Control.FOCUS_NONE
	b.disabled = not enabled
	b.pressed.connect(cb)
	parent.add_child(b)
	return b


static func row(parent: Control) -> HFlowContainer:
	var r := HFlowContainer.new()
	r.add_theme_constant_override("h_separation", 5)
	r.add_theme_constant_override("v_separation", 5)
	parent.add_child(r)
	return r


static func slider(parent: Control, text: String, value: float, lo: float, hi: float, cb: Callable) -> HSlider:
	label(parent, text, true)
	var s := HSlider.new()
	s.min_value = lo
	s.max_value = hi
	s.step = (hi - lo) / 100.0
	s.value = value
	s.focus_mode = Control.FOCUS_NONE
	s.custom_minimum_size = Vector2(200, 20)
	s.value_changed.connect(cb)
	parent.add_child(s)
	return s
