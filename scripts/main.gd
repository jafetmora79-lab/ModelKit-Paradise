extends Node3D
## Builds the workshop, loads the wolf kit and wires up the HUD.
##
## Controls: left-drag a part to move it, right-drag orbit, middle-drag / Shift+right-drag pan, wheel zoom.
## 1 stage, 2 tray, 3 both, 4 build pads. H = where does the piece I'm holding (or hovering) go. T = tidy the tray.

const TRAY_ANCHOR := Vector3(9.0, 0.2, 4.0)   # lower-left corner of the parts tray (screen-left is +X)

var kit: Kit
var def: Dictionary = {}
var _menu: CanvasLayer
var _menu_grid: GridContainer
var _menu_box: VBoxContainer
var _menu_stats: Label
var rig: OrbitCamera
var economy := Economy.new()
var stream := StreamManager.new()        # HobbyLive; the active session is saved inside the workbench save
var _stream_hud: StreamHud
var _live_btn: Button

var _hud: CanvasLayer
var _progress_label: Label
var _progress_bar: ProgressBar
var _status_label: Label
var _stats_label: Label
var _photo_button: Button
var _env: Environment
var _sun: DirectionalLight3D
var _floor_mat: StandardMaterial3D
var _floor_mesh: MeshInstance3D
var studio: Studio
var feed: FeedUI
var _tray_board: MeshInstance3D
var _hover: Node3D
var _manual_label: RichTextLabel
var _probe := false          # ?probe=1: publish a small state snapshot to window.kbs for the browser playtest bot
var _probe_t := 0.0
var wf: Workbench
var col: Collection
var hub: StationHub          # the hobby room's stations (only with the room)
var _hud_root: Control
var _hud_margin: Control
var _hud_manual_panel: Control
var _hud_help_bar: Control
var _mat_rect := Rect2()
var _status_timer: Timer
var bench_node: Node3D
var _align_label: Label
var _hand_button: Button
var _style_button: Button
var _guided_button: Button
var _paint_button: Button
var _card: PanelContainer
var _card_tex: TextureRect
var _last_sticker := -1
var _sticker_button: Button
var _sheet: TextureRect
var _hint_token := 0
var _stats_timer := 0.0


func _ready() -> void:
	# the project name stays "Kit Builder" because the save folder is named after it; the window shows the game's name
	get_window().title = "ModelKit Paradise"
	Graphics.load_settings()
	Graphics.apply(get_viewport())
	var overlay := PerfOverlay.new()
	overlay.name = "PerfOverlay"
	add_child(overlay)
	economy.load_save()
	stream.eco = economy
	economy.before_flush = _flush_build
	stream.name = "StreamManager"
	add_child(stream)
	if OS.has_feature("web"):
		# dev/test hook: index.html?unlock=all grants every kit, index.html?kit=lion starts straight in a kit
		var q = JavaScriptBridge.eval("location.search")
		if q is String:
			if "unlock=all" in q:
				for id in KitDefs.IDS:
					if not economy.owned.has(id):
						economy.owned.append(id)
			_probe = "probe=1" in q
			if "boost=1" in q:
				economy.followers = maxi(economy.followers, 50)
				economy.money = maxi(economy.money, 500)
			for id in KitDefs.IDS:
				if ("kit=" + id) in q:
					KitDefs.selected = id
	_build_world()
	add_child(Guides.make(self))
	if KitDefs.selected == "":
		if get_tree().root.has_meta("title_seen"):
			_show_menu()
		else:
			_show_title()
	else:
		_start(KitDefs.selected)


func _show_title() -> void:
	var t := TitleScreen.make(economy)
	add_child(t)
	t.start_game.connect(func():
		get_tree().root.set_meta("title_seen", true)
		get_tree().root.set_meta("guides", true)
		var new_game := t._fresh or not Profile.has_save(Profile.mode)     # the introduction belongs to a new game only
		t.queue_free()
		if new_game:
			Guides.begin_new_game()
		# the chosen game's money, kits and progress (the object loaded before the choice may be the other game's)
		economy = Economy.new()
		economy.load_save()
		if not Profile.has_save(Profile.mode):
			economy.save()
		stream.eco = economy
		economy.before_flush = _flush_build
		stream.reset_session()
		await _start(Collection.open(economy).active_kit)    # the room only exists once the kit has loaded
		if hub != null:
			if new_game:
				play_intro()
				var walk := get_node_or_null("CinematicIntro") as CinematicIntro
				if walk != null and not PetData.load_pet()["decided"]:
					walk.finished.connect(func(): AdoptCat.offer(self), CONNECT_DEFERRED)
			else:
				hub.show_room())        # the room is the game's front door


## The walk into the workshop. It ends at the workbench; on a skip too.
func play_intro() -> void:
	if wf == null or hub == null or get_node_or_null("CinematicIntro") != null:
		return
	if hub.current != "":
		hub.to_bench()
	CinematicIntro.play(self)



func _show_menu() -> void:
	_menu = CanvasLayer.new()
	add_child(_menu)
	var ui := Control.new()
	ui.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	ui.theme = UiStyle.make_theme()
	_menu.add_child(ui)
	var bg := ColorRect.new()
	bg.color = Color(0.07, 0.10, 0.09, 0.95)
	bg.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	ui.add_child(bg)
	var box := VBoxContainer.new()
	box.set_anchors_and_offsets_preset(Control.PRESET_CENTER)
	box.grow_horizontal = Control.GROW_DIRECTION_BOTH
	box.grow_vertical = Control.GROW_DIRECTION_BOTH
	box.custom_minimum_size = Vector2(880, 0)
	box.add_theme_constant_override("separation", 10)
	ui.add_child(box)
	var head := HBoxContainer.new()
	head.add_theme_constant_override("separation", 8)
	box.add_child(head)
	var t := Label.new()
	t.text = "Kit shop"
	t.theme_type_variation = "Heading"
	t.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	head.add_child(t)
	head.add_child(UiStyle.icon_rect("coin"))
	_menu_stats = Label.new()
	_menu_stats.theme_type_variation = "Money"
	head.add_child(_menu_stats)
	var back := Button.new()
	back.text = "Title screen"
	back.focus_mode = Control.FOCUS_NONE
	back.pressed.connect(func():
		get_tree().root.remove_meta("title_seen")
		_menu.queue_free()
		_show_title())
	head.add_child(back)
	_menu_grid = GridContainer.new()      # the kit cards, three columns so fifteen kits fit a 720p window
	_menu_grid.columns = 3
	_menu_grid.add_theme_constant_override("h_separation", 12)
	_menu_grid.add_theme_constant_override("v_separation", 8)
	box.add_child(_menu_grid)
	_menu_box = box
	_fill_shop()


func _fill_shop() -> void:
	for c in _menu_box.get_children():
		if c is Button:
			c.queue_free()
	for c in _menu_grid.get_children():
		c.queue_free()
	_menu_stats.text = "$%d      Followers: %d      %s" % [economy.money, economy.followers, economy.rank_name()]
	for id in KitDefs.IDS:
		var d := KitDefs.get_def(id)
		var b := Button.new()
		var price: int = d["price"]
		var need: int = d["need_followers"]
		var owned := economy.has_kit(id)
		var can := economy.followers >= need and economy.money >= price
		if owned:
			var resume := "   [resume build]" if d.get("workflow", false) and Workbench.save_exists(id) else ""
			b.text = "%s%s\n%s" % [d["title"], resume, d["blurb"]]
		else:
			b.text = "%s   -   BUY $%d%s\n%s" % [d["title"], price, ("  (needs %d followers)" % need) if economy.followers < need else "", d["blurb"]]
			b.theme_type_variation = "KitCard" if can else "KitCardLocked"
		if owned:
			b.theme_type_variation = "KitCardOwned"
		b.alignment = HORIZONTAL_ALIGNMENT_LEFT
		b.custom_minimum_size = Vector2(392, 64)
		b.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		b.focus_mode = Control.FOCUS_NONE
		b.pressed.connect(func():
			if not economy.has_kit(id):
				var err := economy.buy_kit(id, price, need)
				if err != "":
					_menu_stats.text = err
					return
				express_receipt(id)
				_fill_shop()
				_menu_stats.text = "Bought %s! Click it to build." % d["title"]
				return
			KitDefs.selected = id
			_menu.queue_free()
			_start(id))
		_menu_grid.add_child(b)
	# testing shortcut while the kits are being tuned
	var tb := Button.new()
	tb.text = "TEST: +50 followers, +$500"
	tb.focus_mode = Control.FOCUS_NONE
	tb.visible = OS.is_debug_build()          # never in the published game
	tb.pressed.connect(func():
		economy.followers += 50
		economy.money += 500
		_fill_shop())
	_menu_box.add_child(tb)


## Start a kit behind a loading screen: the build is cut into stages, one per frame, so the bar is real progress and the window
## never looks frozen (the build itself is the cost: about 7 s of mesh and room set-up, measured).
var receipt_layer: CanvasLayer         # the purchase receipt, while it is up


# Purchases already arrived in inventory. Show a dismissible receipt without delaying the transaction.
func express_receipt(id: String) -> void:
	KitPacks.ahead([id, KitPacks.booklet(id)])          # on the web: here by the time the player opens the box
	var receipt := _loading_screen(id, KitDefs.get_def(id), true)
	var layer := receipt["layer"] as CanvasLayer
	receipt_layer = layer
	var screen := receipt["screen"] as Control
	screen.call("update_progress", 1.0)
	screen.gui_input.connect(func(e: InputEvent):
		if e is InputEventMouseButton and e.pressed:
			screen.accept_event()
			layer.queue_free())
	layer.create_tween().tween_callback(layer.queue_free).set_delay(1.8)


func _loading_screen(id: String, d: Dictionary, receipt := false) -> Dictionary:
	var layer := CanvasLayer.new()
	layer.layer = 90
	add_child(layer)
	var screen: Control = preload("res://delivery/delivery.gd").new() if receipt else preload("res://delivery/bench.gd").new()
	layer.add_child(screen)
	screen.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	# the sealed retail box (transparent thumbnail made offline by tools/box_thumbs), else the old cover picture
	var base := id.trim_suffix("_legacy")
	var cover := "res://assets/ui/box_thumbs/%s.webp" % base
	if not ResourceLoader.exists(cover):
		cover = "res://assets/kits/%s/%s_cover.jpg" % [id, id]
	var art: Texture2D = load(cover) if ResourceLoader.exists(cover) else null
	var n: int = d["numbers"].size() if d.has("numbers") else int(str(d.get("blurb", "0")).split(" ")[0])
	var level := str(d.get("difficulty", "LEVEL 1 - BEGINNER" if n < 40 else "LEVEL 2 - INTERMEDIATE"))
	screen.call("setup", id, str(d.get("title", id)), n, level, art, not receipt and bool(col.opened.get(id, false)))
	return {"layer": layer, "screen": screen}


func _load_step(ls: Dictionary, v: float, _what: String) -> void:
	ls["screen"].update_progress(v)


const KitPacks := preload("res://scripts/kit_packs.gd")


## On the web the kits are files of their own: get this one, its booklet and every kit the player's finished models are made from.
func _get_kits(id: String, ls: Dictionary) -> void:
	var want := [id, KitDefs.effective_id(id), KitPacks.booklet(id)]
	for m in col.models:
		want.append(String(m["kit"]))
	if want.all(KitPacks.has):
		return
	var screen: Control = ls["screen"]
	await KitPacks.fetch(want, func(got: int, total: int, trouble: bool):
		screen.set("note", "Trying again, or reload the page" if trouble else "Downloading  %d of %d MB" % [got / 1000000, ceili(total / 1000000.0)])
		screen.call("update_progress", float(got) / total))
	screen.set("note", "")
	screen.call("update_progress", 0.0)


func _start(id: String) -> void:
	col = Collection.open(economy)
	if col.active_kit != id:
		col.active_kit = id
		col.bench_empty = false
		col.save()
	KitDefs.selected = id
	def = KitDefs.get_def(id)
	var ls := _loading_screen(id, def)
	FrameBudget.begin(get_tree(), func(v: float): _load_step(ls, v, ""))
	await _get_kits(id, ls)
	var ahead: Array = [def.get("assembled", ""), def.get("flat", ""), "res://assets/kits/%s/%s_albedo.png" % [id, id]] + HobbyRoom.asset_paths()
	for m in col.models:                       # the finished models standing in the display cabinet
		if String(m["loc"]) == "cabinet":
			var k := String(m["kit"])
			ahead.append("res://assets/kits/%s/%s_blockout.glb" % [k, k])
			ahead.append("res://assets/kits/%s/%s_%s.png" % [k, k, "display" if Graphics.s.get("small_display", false) else "albedo"])
	FrameBudget.prefetch(ahead)
	_load_step(ls, 0.05, "Opening the box")
	await FrameBudget.wait_frame()
	await FrameBudget.wait_frame()
	if def.get("workflow", false):
		await FrameBudget.load_async(def["flat"])          # read on a worker thread; KitPlan's own load() then finds it ready
		# planning the runners touches no node of the running game, and nothing else reads `def` until it is done
		await FrameBudget.offload(func(): KitPlan.make(def); return true)
	_load_step(ls, 0.15, "Building the workshop and the kit")
	await FrameBudget.wait_frame()
	await _build_kit()
	_load_step(ls, 0.7, "Setting up the interface")
	await FrameBudget.wait_frame()
	_build_hud()
	studio = Studio.new()
	add_child(studio)
	studio.bench = bench_node
	studio.floor_tex = _floor_mat.albedo_texture
	studio.setup(_env, _sun, _floor_mat, rig, kit, economy, def["stage_center"], def["finish_dist"], _hud, _tray_board, def["title"])
	studio._ui.theme = UiStyle.make_theme()
	studio.closed.connect(_on_studio_closed)
	studio.posted.connect(_on_posted)
	feed = FeedUI.new()
	add_child(feed)
	feed.setup(economy)
	for c in feed.get_children():
		if c is Control:
			(c as Control).theme = UiStyle.make_theme()
	feed.closed.connect(func(): _hud.visible = true)
	_load_step(ls, 0.85, "Laying out the bench")
	FrameBudget.span_from = 0.85
	FrameBudget.span_to = 0.97 if not StationHub.warm else 0.9
	await FrameBudget.wait_frame()
	if def.get("workflow", false):
		await _setup_workflow()
	_refresh_hud()
	if wf != null and (bench_node as Workshop).room != null:
		hub = StationHub.new()
		add_child(hub)
		await hub.setup(self)
		RoomCat.setup(self)
		wf.add_tool_button("Room", hub.show_room)
		await hub.warm_up_booth()
	_load_step(ls, 1.0, "Ready")
	await get_tree().process_frame
	FrameBudget.finish()
	(ls["layer"] as CanvasLayer).queue_free()
	KitPacks.ahead(["photo"])                    # web: the photo station's scenery, in the background


var _sound_panel: AudioPanel
var _player_hud: PlayerHud
var _pause: PauseMenu


func _toggle_sound() -> void:
	if _sound_panel == null:
		_sound_panel = AudioPanel.make(AudioManager.get_or_create(get_tree()))
		_sound_panel.set_anchors_and_offsets_preset(Control.PRESET_CENTER_RIGHT, Control.PRESET_MODE_MINSIZE, 16)
		_hud_root.add_child(_sound_panel)
	_sound_panel.toggle()


func _change_kit() -> void:
	if hub != null:
		hub.go("computer", "market")
		return
	if wf != null:
		wf.save()
	KitDefs.selected = ""
	get_tree().reload_current_scene()


# ---------------------------------------------------------------- world

var _tip: Label


func _show_tip(text: String, at: Vector2) -> void:
	if _tip == null:
		_tip = Label.new()
		_tip.mouse_filter = Control.MOUSE_FILTER_IGNORE
		_tip.add_theme_font_size_override("font_size", 15)
		_tip.add_theme_color_override("font_color", Color(1, 0.95, 0.8))
		var sb := StyleBoxFlat.new()
		sb.bg_color = Color(0.05, 0.06, 0.09, 0.9)
		sb.set_content_margin_all(6)
		sb.set_corner_radius_all(5)
		_tip.add_theme_stylebox_override("normal", sb)
		_hud.add_child(_tip)
	_tip.visible = text != ""
	_tip.text = text
	_tip.position = at + Vector2(16, 18)


func _on_graphics() -> void:
	Graphics.apply_env(_env)


func _build_world() -> void:
	var env := Environment.new()
	_env = env
	env.background_mode = Environment.BG_COLOR
	env.background_color = Color(0.10, 0.09, 0.09)
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color(0.55, 0.58, 0.65)
	env.ambient_light_energy = 0.5
	env.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	var we := WorldEnvironment.new()
	we.environment = env
	add_child(we)
	Graphics.apply_env(env)                                  # AO and sky reflections where the renderer and the preset allow them
	Graphics.listen(_on_graphics)

	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-50, 150, 0)
	sun.light_energy = 0.6
	sun.shadow_enabled = false
	_sun = sun
	add_child(sun)

	var floor_mesh := MeshInstance3D.new()
	_floor_mesh = floor_mesh
	var plane := PlaneMesh.new()
	plane.size = Vector2(120, 120)
	floor_mesh.mesh = plane
	var fmat := StandardMaterial3D.new()
	fmat.albedo_texture = Workshop.laminate_texture()
	fmat.uv1_scale = Vector3(5, 5, 1)
	fmat.roughness = 0.65
	_floor_mat = fmat
	floor_mesh.material_override = fmat
	floor_mesh.position.y = -0.02
	add_child(floor_mesh)

	rig = OrbitCamera.new()
	rig.name = "CameraRig"
	add_child(rig)


func _build_kit() -> void:
	kit = Kit.new()
	await FrameBudget.breathe()
	kit.name = "Kit"
	await FrameBudget.breathe()
	add_child(kit)
	await FrameBudget.breathe()
	kit.def = def
	await FrameBudget.breathe()
	if def["stickers"] != "":
		kit.sticker_scene = load(def["stickers"])
	kit.marker_data = JSON.parse_string(def["markers"])
	await FrameBudget.breathe()
	var anchor := TRAY_ANCHOR
	await FrameBudget.breathe()
	if def.get("workflow", false):
		kit.workflow = true
		var ms: Vector2 = def["mat_size"]
		var x0 := 14.0
		var z0 := 1.0
		anchor = Vector3(x0 + ms.x, 0.2, z0 + ms.y)
		_mat_rect = Rect2(x0 - 1.0, z0 - 1.0, ms.x + 2.0, ms.y + 2.0)
		kit.prep_origin = Vector3(_mat_rect.get_center().x + 4.8, 0.25, -7.5)
		kit.work_spot = Vector3(_mat_rect.get_center().x, 0.25, -11.0)
	await kit.setup(await FrameBudget.load_async(def["assembled"]), await FrameBudget.load_async(def["flat"]), anchor)
	await FrameBudget.breathe()
	kit.part_placed.connect(_on_part_placed)
	await FrameBudget.breathe()
	kit.module_completed.connect(_on_module_completed)
	await FrameBudget.breathe()
	kit.module_attached.connect(_on_module_attached)
	await FrameBudget.breathe()
	kit.kit_completed.connect(_on_kit_completed)
	await FrameBudget.breathe()
	kit.auto_seated.connect(_on_auto_seated)
	await FrameBudget.breathe()
	kit.connected.connect(_on_connected)
	await FrameBudget.breathe()
	kit.set_preset(_load_pref())
	await FrameBudget.breathe()

	# Backing board behind the tray so the parts read clearly.
	var b := kit.tray_bounds
	await FrameBudget.breathe()
	_tray_board = MeshInstance3D.new()
	await FrameBudget.breathe()
	if kit.flat_layout:
		_tray_board.mesh = BoxMesh.new()
		_tray_board.visible = false
		var holder := Node3D.new()           # in the tree so it is freed with the scene; the holder keeps it out of sight
		holder.visible = false
		add_child(holder)
		holder.add_child(_tray_board)
		await _build_bench(b)
		return
	var box := BoxMesh.new()
	await FrameBudget.breathe()
	box.size = Vector3(b.size.x + 1.5, b.size.y + 1.5, 0.1)
	await FrameBudget.breathe()
	_tray_board.mesh = box
	await FrameBudget.breathe()
	var m := StandardMaterial3D.new()
	await FrameBudget.breathe()
	m.albedo_color = Color(0.2, 0.22, 0.26)
	await FrameBudget.breathe()
	m.roughness = 0.8
	await FrameBudget.breathe()
	_tray_board.material_override = m
	await FrameBudget.breathe()
	_tray_board.position = b.get_center() + Vector3(0, 0, 1.2)
	await FrameBudget.breathe()
	add_child(_tray_board)
	await FrameBudget.breathe()

	# the bench: cutting mat under the stage, pads and tray
	var bench := Workshop.new()
	await FrameBudget.breathe()
	add_child(bench)
	await FrameBudget.breathe()
	bench_node = bench
	await FrameBudget.breathe()
	var xmin := minf(-kit.pads_width / 2.0 + kit.pads_center.x, -14.0) - 4.0
	await FrameBudget.breathe()
	var xmax := maxf(b.end.x, kit.pads_center.x + kit.pads_width / 2.0) + 4.0
	await FrameBudget.breathe()
	await bench.build(Rect2(xmin, -16.0, xmax - xmin, 22.0 + 2.0))
	await FrameBudget.breathe()

	# start zoomed out so both the stage (wolf blueprint) and the parts tray are in view
	var ov := _overview()
	await FrameBudget.breathe()
	rig.target = ov[0]
	await FrameBudget.breathe()
	rig.distance = ov[1]
	await FrameBudget.breathe()


func _build_bench(_b: AABB) -> void:
	var bench := Workshop.new()
	await FrameBudget.breathe()
	add_child(bench)
	await FrameBudget.breathe()
	bench_node = bench
	await FrameBudget.breathe()
	await bench.build(Workbench.MAT, false, Rect2(-Workbench.HALF_X, -Workbench.HALF_Z, Workbench.HALF_X * 2.0, Workbench.HALF_Z * 2.0))
	await FrameBudget.breathe()
	await _fit_desk_to_room(bench)
	await FrameBudget.breathe()
	rig.target = Vector3(0, 0, 0)
	await FrameBudget.breathe()
	rig.distance = 30.0
	await FrameBudget.breathe()


## The wood plane is the desktop: with the hobby room it shrinks to the desk's size (the studio hides the room and wants the big plane back).
func _fit_desk_to_room(bench: Workshop) -> void:
	if bench.room == null:
		return
	var pm := _floor_mesh.mesh as PlaneMesh
	await FrameBudget.breathe()
	var desk := Vector2(HobbyRoom.DESK_HX * 2.0, HobbyRoom.DESK_HZ * 2.0)
	await FrameBudget.breathe()
	pm.size = desk
	await FrameBudget.breathe()
	_floor_mat.uv1_scale = Vector3(desk.x / 24.0, desk.y / 24.0, 1) * Vector3(Workbench.KIT_SCALE, Workbench.KIT_SCALE, 1)
	await FrameBudget.breathe()
	_floor_mat.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
	await FrameBudget.breathe()
	var satin := Workshop.satin_texture()
	await FrameBudget.breathe()
	var dress := func() -> void:
		_floor_mat.albedo_texture = satin
		_floor_mat.roughness = 0.42
		_floor_mat.metallic = 0.0
	dress.call()
	await FrameBudget.breathe()
	bench.visibility_changed.connect(func(): if bench.visible: dress.call())
	await FrameBudget.breathe()
	bench.visibility_changed.connect(func(): pm.size = desk if bench.visible else Vector2(120, 120))
	await FrameBudget.breathe()
	await bench.room.populate(economy.owned, economy.posts, col)
	await FrameBudget.breathe()
	bench.visibility_changed.connect(func(): if bench.visible: bench.room.populate(economy.owned, economy.posts, col))
	await FrameBudget.breathe()
	bench.room.apply_preset(bench.room.preset, _env, bench.fill_light, bench.lamp_spot)
	await FrameBudget.breathe()


func _setup_workflow() -> void:
	wf = Workbench.new()
	await FrameBudget.breathe()
	wf.name = "Workbench"
	await FrameBudget.breathe()
	add_child(wf)
	await FrameBudget.breathe()
	wf.stream = stream
	await FrameBudget.breathe()
	await wf.setup(self, kit, rig, def, _hud_root)
	await FrameBudget.breathe()
	_hud_margin.visible = false
	await FrameBudget.breathe()
	_hud_manual_panel.visible = false
	await FrameBudget.breathe()
	_hud_help_bar.visible = false
	await FrameBudget.breathe()
	# money / followers / rank and the model's progress live in two slim pills along the top edge (PlayerHud)
	_player_hud = PlayerHud.make(def["title"])
	await FrameBudget.breathe()
	_hud_root.add_child(_player_hud)
	await FrameBudget.breathe()
	_pause = PauseMenu.make()
	await FrameBudget.breathe()
	add_child(_pause)
	await FrameBudget.breathe()
	var ws := bench_node as Workshop
	await FrameBudget.breathe()
	if ws != null and ws.room != null:
		_pause.attach_room(ws.room, _env, ws.fill_light, ws.lamp_spot)
	_pause.kit_shop.connect(_change_kit)
	_pause.replay_intro.connect(play_intro)
	_pause.replay_guides.connect(func():
		get_tree().root.set_meta("guides", true)
		(get_node("Guides") as Guides).replay())
	await FrameBudget.breathe()
	_pause.start_over.connect(func():
		if col.builds.has(def["id"]):
			wf.say("This model is finished and in your collection. Buy another box to build a second one.")
			return
		wf.clear_save()
		KitDefs.selected = def["id"]
		get_tree().reload_current_scene())
	_pause.title.connect(func():
		if wf != null:
			wf.save()
		economy.save()
		KitDefs.selected = ""
		get_tree().root.remove_meta("title_seen")
		get_tree().reload_current_scene())
	wf.pause_requested.connect(_pause.open_menu)
	await FrameBudget.breathe()
	_live_btn = wf.add_tool_button("Go Live", _on_live_button)
	await FrameBudget.breathe()
	_stream_hud = StreamHud.make(stream, func(amount: float): wf.sounds.play_synth("cash", -11.0, 1.0 + minf(amount, 8.0) * 0.02))
	await FrameBudget.breathe()
	_hud_root.add_child(_stream_hud)
	await FrameBudget.breathe()
	stream.state_changed.connect(_refresh_live_button)
	await FrameBudget.breathe()
	wf.add_tool_button("Photo", func(): if kit.is_complete() and not kit.finish_pending(): _on_photo() else: _set_status("Finish the build and the paint first"))
	await FrameBudget.breathe()
	wf.add_tool_button("Style (C)", _on_style_cycle)
	await FrameBudget.breathe()
	wf.add_tool_button("Sound", _toggle_sound)
	await FrameBudget.breathe()
	wf.add_tool_button("Pause (Esc)", _pause.open_menu)
	await FrameBudget.breathe()
	_status_timer = Timer.new()
	await FrameBudget.breathe()
	_status_timer.one_shot = true
	await FrameBudget.breathe()
	_status_timer.wait_time = 5.0
	await FrameBudget.breathe()
	_status_timer.timeout.connect(func(): wf.refresh_coach())
	await FrameBudget.breathe()
	add_child(_status_timer)
	await FrameBudget.breathe()
	var had_save := Workbench.save_exists(def["id"])
	if not wf.load_save():
		wf.refresh_coach()
	wf.wrap_new_box(had_save, bool(col.opened.get(KitDefs.selected, false)))
	_refresh_live_button()
	await FrameBudget.breathe()
	_stream_hud._refresh()
	await FrameBudget.breathe()
	if wf.finish == "":
		wf.ask_finish(_hud_root)


func _on_live_button() -> void:
	if stream.is_active():
		stream.pause()
	elif stream.is_paused():
		stream.resume()
	else:
		wf.stream_start()
		wf.say("You are live. Cuts, connections and finished sections earn money and followers")


func _refresh_live_button() -> void:
	var ws := bench_node as Workshop
	if ws != null:
		ws.set_streaming(stream.is_active())
	if _live_btn != null:
		_live_btn.text = "Pause stream" if stream.is_active() else ("Resume stream" if stream.is_paused() else "Go Live")


func _rig_on() -> void:
	rig.enabled = wf == null


func _focus_stage() -> void:
	rig.focus(def["stage_center"], def["stage_dist"])


func _focus_finish() -> void:
	rig.focus(def["stage_center"] + Vector3(0.3, -0.1, 0), def["finish_dist"])


func _overview() -> Array:
	var tc := kit.tray_bounds.get_center()
	var c: Vector3 = (tc + def["stage_center"]) * 0.5
	return [c, maxf(24.0, kit.tray_bounds.size.y * 1.35 + 8.0)]


func _focus_overview() -> void:
	var ov := _overview()
	rig.focus(ov[0], ov[1])


func _focus_pads() -> void:
	rig.focus(kit.pads_center, clampf(kit.pads_width * 0.6, 20.0, 46.0))


func _focus_tray() -> void:
	var c := kit.tray_bounds.get_center()
	rig.focus(c, maxf(kit.tray_bounds.size.x, kit.tray_bounds.size.y) * 1.25)


# ---------------------------------------------------------------- input

func _flush_build() -> void:
	if wf != null and stream.is_live():
		wf.save()


## Closing the window: everything in progress goes to disk first.
func _notification(what: int) -> void:
	if what == NOTIFICATION_WM_CLOSE_REQUEST:
		save_all()


func save_all() -> void:
	if wf != null:
		wf.save()
	if hub != null and hub.col != null:
		hub.col.save()
	if wf != null or hub != null:
		economy.save()


func _process(delta: float) -> void:
	economy.tick(delta)
	_stats_timer += delta
	if _stats_timer > 0.5 and _stats_label != null:
		_stats_timer = 0.0
		_stats_label.text = _stats_text()
		if _player_hud != null and kit != null:
			_player_hud.update(economy, kit.placed_count(), kit.total())
	if _probe and kit != null:
		_probe_t += delta
		if _probe_t > 0.25:
			_probe_t = 0.0
			_publish_probe()
	if kit != null and kit.is_dragging() and kit.hand_mode:
		var roll := float(Input.is_key_pressed(KEY_E)) - float(Input.is_key_pressed(KEY_Q))
		if roll != 0.0:
			kit.roll_held(rig.camera, roll * 2.2 * delta)
	# airbrush: holding the left button over a glowing part sprays it
	if (hub == null or not hub.away()) and kit != null and kit.is_complete() and kit.paint_pending() and Input.is_mouse_button_pressed(MOUSE_BUTTON_LEFT):
		kit.spray(kit.part_at(rig.camera, get_viewport().get_mouse_position()), delta)



## While a kit loads nothing may be clicked, dragged or typed into the half-built game.
func _input(_event: InputEvent) -> void:
	if FrameBudget.loading:
		get_viewport().set_input_as_handled()


func _unhandled_input(event: InputEvent) -> void:
	if FrameBudget.loading:
		return
	if hub != null and hub.away():
		return
	if kit == null or (studio != null and studio.active) or (feed != null and feed.visible):
		return
	if wf != null and wf.input(event):
		get_viewport().set_input_as_handled()
		return
	if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT:
		if event.pressed and kit.is_complete() and kit.sticker_pending() and not kit.paint_pending():
			if kit.try_place_sticker(rig.camera, event.position):
				_set_status("Stuck on!")
			else:
				_set_status("Click the blinking sticker spot on the model")
			return
		if event.pressed:
			if wf != null and kit.flat_layout and not (wf.manual.visible and not wf.manual.docked):
				var gh := kit.pick_gate(rig.camera, event.position)
				if not gh.is_empty():
					var gp: Node3D = kit.parts[gh["part"]]
					if kit.can_clip(gp):
						kit.clip_gate(gh["part"], gh["idx"])
						var left: int = kit.gates_left(gh["part"]) if not kit.cut[gh["part"]] else 0
						var nid: String = def["numbers"].get(gh["part"], "")
						_set_status(("SNIP! Clipped %s - it goes to the prepared-parts tray" % nid) if left == 0 else ("Clipped one gate of %s - %d more to go" % [nid, left]))
					else:
						_set_status(kit.why_not_clip(gp))
					return
			var n := kit.pick(rig.camera, event.position)
			if wf != null:
				if wf.manual.visible and not wf.manual.docked:
					return
				if n == null:
					if wf.click_world(rig.camera, event.position) or wf.click_booklet_on_table(rig.camera, event.position):
						return
				elif n is MeshInstance3D and not kit.cut[String(n.name)]:
					if kit.can_clip(n) and kit.flat_layout:
						_set_status("Clip the gates (the thin plastic stalks) with the nippers: %d left on this piece" % kit.gates_left(String(n.name)))
					elif kit.can_clip(n):
						kit.snip(n)
						_hover = n
						_set_status("SNIP! Clipped %s - it goes to the prepared-parts tray" % def["numbers"].get(String(n.name), ""))
					else:
						_set_status(kit.why_not_clip(n))
					return
			if n != null and not kit.is_unlocked(n):
				_hover = n
				_set_status("Not in this step - follow the manual" if wf != null else "Not in this step - follow the manual (or switch Guided off with G)")
			elif n != null and n is MeshInstance3D and not kit.is_cut(n):
				kit.snip(n)
				_hover = n
				_set_status("SNIP! Clipped off the sprue - now drag it to the build area")
			elif n != null:
				_hint_token += 1
				kit.begin_drag(n, rig.camera, event.position)
				rig.enabled = false      # right-drag turns the piece, wheel moves it nearer/further while it is in your hand
				_hover = n
				_set_status(("Holding the %s piece: right-drag turns it, wheel moves it nearer, H shows where it goes" % kit.module_name_of(n)) if n is MeshInstance3D \
					else ("Carrying the %s: turn it the right way round (right-drag, Q/E, R assists) and push it onto the model" % kit.module_name_of(n)))
		elif kit.is_dragging():
			var held := kit.dragged()
			_rig_on()
			if kit.end_drag():
				_set_status("Snapped!")
			elif kit.last_snap_fail != "":
				_set_status(kit.last_snap_fail)
			else:
				_set_status("Not quite - press H while holding a piece to see where it goes")
			_hover = held
	elif event is InputEventMouseButton and kit.is_dragging() and kit.hand_mode and event.pressed \
			and (event.button_index == MOUSE_BUTTON_WHEEL_UP or event.button_index == MOUSE_BUTTON_WHEEL_DOWN):
		kit.adjust_depth(0.9 if event.button_index == MOUSE_BUTTON_WHEEL_UP else 1.1)
	elif event is InputEventMouseMotion:
		if kit.is_dragging():
			if kit.hand_mode and Input.is_mouse_button_pressed(MOUSE_BUTTON_RIGHT):
				kit.rotate_held(rig.camera, event.relative)
			else:
				kit.update_drag(rig.camera, event.position)
		else:
			var h := kit.pick(rig.camera, event.position)
			if h != null:
				_hover = h
			if wf != null:
				var gh := kit.pick_gate(rig.camera, event.position) if kit.flat_layout else {}
				kit.hover_gate(gh)
				var tip := ""
				if not gh.is_empty():
					tip = "Click to clip this gate (%d left on %s)" % [kit.gates_left(gh["part"]), def["numbers"].get(gh["part"], "")] if kit.can_clip(kit.parts[gh["part"]]) else kit.why_not_clip(kit.parts[gh["part"]])
				elif h == null:
					tip = wf.hover_text(rig.camera, event.position)
				_show_tip(tip, event.position)
	elif event is InputEventKey and event.pressed and not event.echo:
		match event.keycode:
			KEY_1: _focus_stage()
			KEY_2: _focus_tray()
			KEY_3: _focus_overview()
			KEY_4: _focus_pads()
			KEY_H: _on_hint()
			KEY_R: kit.auto_align_held()
			KEY_B: _on_hand_toggle()
			KEY_C: _on_style_cycle()
			KEY_F9:
				if _probe:
					kit.auto_place_all()
			KEY_T: _on_tidy()
			KEY_M: kit.set_debug_markers(not kit.debug_markers)
			KEY_G: _on_guided()
			KEY_P: _on_paint_toggle()
			KEY_K: kit.debug_finish_coat()
			KEY_L: kit.debug_place_sticker()
			KEY_S: _on_sticker_toggle()


# ---------------------------------------------------------------- HUD

func _build_hud() -> void:
	var canvas := CanvasLayer.new()
	add_child(canvas)
	_hud = canvas
	var root_ui := Control.new()
	root_ui.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	root_ui.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root_ui.theme = _make_theme()
	canvas.add_child(root_ui)
	var hud_parent: Control = root_ui
	_hud_root = root_ui

	var margin := MarginContainer.new()
	margin.add_theme_constant_override("margin_left", 12)
	margin.add_theme_constant_override("margin_top", 12)
	margin.mouse_filter = Control.MOUSE_FILTER_IGNORE
	hud_parent.add_child(margin)
	_hud_margin = margin
	var top_panel := PanelContainer.new()
	top_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	top_panel.add_theme_stylebox_override("panel", _panel_style(Color(0.08, 0.09, 0.11, 0.82), 10, 12))
	margin.add_child(top_panel)

	var box := VBoxContainer.new()
	box.custom_minimum_size = Vector2(420, 0)
	box.add_theme_constant_override("separation", 6)
	box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	top_panel.add_child(box)

	_stats_label = _label(box)
	_stats_label.add_theme_font_size_override("font_size", 16)
	_stats_label.add_theme_color_override("font_color", Color(1.0, 0.82, 0.35))
	_progress_label = _label(box)
	_progress_label.add_theme_font_size_override("font_size", 13)
	_progress_bar = ProgressBar.new()
	_progress_bar.show_percentage = false
	_progress_bar.custom_minimum_size = Vector2(300, 14)
	_progress_bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	box.add_child(_progress_bar)
	_status_label = _label(box)
	_status_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_status_label.custom_minimum_size = Vector2(400, 40)
	_status_label.add_theme_color_override("font_color", Color(0.75, 0.95, 1.0))
	box.add_child(HSeparator.new())
	_section(box, "VIEW")
	var row := HFlowContainer.new()
	box.add_child(row)
	_button(row, "Hint (H)", _on_hint)
	_button(row, "Stage (1)", _focus_stage)
	_button(row, "Tray (2)", _focus_tray)
	_button(row, "Both (3)", _focus_overview)
	_button(row, "Pads (4)", _focus_pads)
	_section(box, "BENCH")
	var row2 := HFlowContainer.new()
	box.add_child(row2)
	_button(row2, "Tidy tray (T)", _on_tidy)
	_photo_button = _button(row2, "Photo studio", _on_photo)
	_button(row2, "Feed", _on_feed)
	_button(row2, "Shop / change kit", _change_kit)
	_photo_button.disabled = true

	_section(box, "BUILD STYLE")
	var row3 := HFlowContainer.new()
	box.add_child(row3)
	_guided_button = _button(row3, "Guided: ON (G)", _on_guided)
	_paint_button = _button(row3, "Paint this kit: NO (P)", _on_paint_toggle)
	_sticker_button = _button(row3, "Stickers: NO (S)", _on_sticker_toggle)
	_sticker_button.visible = def["stickers"] != ""
	_hand_button = _button(row3, "Hand assembly: ON (B)", _on_hand_toggle)
	_style_button = _button(row3, "Build style", _on_style_cycle)
	_refresh_style_button()
	_button(row3, "Auto-build (debug)", func(): kit.auto_place_all())
	_card = PanelContainer.new()
	_card.anchor_top = 1.0
	_card.anchor_bottom = 1.0
	_card.offset_left = 16
	_card.offset_top = -170
	_card.offset_bottom = -16
	_card.offset_right = 240
	_card.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var csb := StyleBoxFlat.new()
	csb.bg_color = Color(0.97, 0.97, 0.97, 0.95)
	csb.set_content_margin_all(8)
	csb.set_corner_radius_all(6)
	_card.add_theme_stylebox_override("panel", csb)
	_card_tex = TextureRect.new()
	_card_tex.custom_minimum_size = Vector2(200, 130)
	_card_tex.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_card_tex.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	_card_tex.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_card.add_child(_card_tex)
	_card.visible = false
	hud_parent.add_child(_card)
	kit.paint_changed.connect(_refresh_manual)
	kit.paint_changed.connect(_refresh_hud)

	# the manual, pinned to the right
	var panel := PanelContainer.new()
	panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	panel.anchor_left = 1.0
	panel.anchor_right = 1.0
	panel.offset_left = -330
	panel.offset_right = -12
	panel.offset_top = 12
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.96, 0.94, 0.88, 0.94)
	sb.set_content_margin_all(14)
	sb.set_corner_radius_all(10)
	sb.border_color = Color(0.55, 0.38, 0.2)
	sb.border_width_top = 5
	panel.add_theme_stylebox_override("panel", sb)
	_manual_label = RichTextLabel.new()
	_manual_label.bbcode_enabled = true
	_manual_label.fit_content = true
	_manual_label.scroll_active = false
	_manual_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_manual_label.add_theme_color_override("default_color", Color(0.1, 0.1, 0.12))
	panel.add_child(_manual_label)
	hud_parent.add_child(panel)
	_hud_manual_panel = panel
	kit.step_changed.connect(_refresh_manual)
	kit.part_cut.connect(func(_k): _refresh_manual())
	kit.part_placed.connect(func(_k, _a, _b): _refresh_manual())
	_refresh_manual()

	# bottom bar: controls cheat-sheet + live alignment read-out while a piece is in your hand
	var bar := PanelContainer.new()
	bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	bar.anchor_top = 1.0
	bar.anchor_bottom = 1.0
	bar.anchor_left = 0.0
	bar.anchor_right = 1.0
	bar.offset_top = -34
	bar.add_theme_stylebox_override("panel", _panel_style(Color(0.06, 0.07, 0.09, 0.85), 0, 8))
	hud_parent.add_child(bar)
	_hud_help_bar = bar
	var bh := HBoxContainer.new()
	bh.mouse_filter = Control.MOUSE_FILTER_IGNORE
	bar.add_child(bh)
	var help := _label(bh)
	help.text = "Click: clip a part   Hold + move: pick it up   Right-drag (holding): turn it   Wheel (holding): nearer/further   Q/E: roll   R: auto-turn   C: build style   H: where does it go   Right-drag (empty): orbit   Wheel: zoom"
	help.add_theme_font_size_override("font_size", 12)
	help.modulate = Color(1, 1, 1, 0.75)
	help.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_align_label = _label(bh)
	_align_label.add_theme_font_size_override("font_size", 14)
	kit.align_changed.connect(_on_align_changed)


func _on_align_changed(deg: float, ready: bool) -> void:
	if deg < 0.0:
		_align_label.text = ""
	elif ready:
		_align_label.text = "ALIGNED - release to seat it"
		_align_label.add_theme_color_override("font_color", Color(0.4, 1.0, 0.5))
	else:
		_align_label.text = "Turn it: %d deg off" % int(deg)
		_align_label.add_theme_color_override("font_color", Color(1.0, 0.7, 0.3))


func _section(parent: Control, text: String) -> void:
	var l := _label(parent)
	l.text = text
	l.add_theme_font_size_override("font_size", 11)
	l.add_theme_color_override("font_color", Color(0.55, 0.6, 0.68))


func _panel_style(c: Color, radius: int, margin: int) -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.bg_color = c
	sb.set_corner_radius_all(radius)
	sb.set_content_margin_all(margin)
	return sb


func _btn_style(c: Color, border := Color(0, 0, 0, 0)) -> StyleBoxFlat:
	var sb := _panel_style(c, 6, 6)
	sb.content_margin_left = 10
	sb.content_margin_right = 10
	sb.border_color = border
	sb.set_border_width_all(1)
	return sb


func _make_theme() -> Theme:
	return UiStyle.make_theme()


func _scr(p: Vector3) -> Array:
	var c := rig.camera
	if c.is_position_behind(p):
		return [-1, -1]
	var v := c.unproject_position(p)
	return [int(v.x), int(v.y)]


## Test hook only (?probe=1): what a player can see, so a bot can drive the real mouse and keyboard.
func _publish_probe() -> void:
	var d := {"w": get_viewport().get_visible_rect().size.x, "h": get_viewport().get_visible_rect().size.y,
		"placed": kit.placed_count(), "total": kit.total(), "attached": kit.attached_count(), "mods": kit.module_total(),
		"complete": kit.is_complete(), "held": kit.is_dragging(), "status": _status_label.text if _status_label else "",
		"align": _align_label.text if _align_label else "", "preset": kit.preset, "hand": kit.hand_mode,
		"paint_pending": kit.paint_pending(), "finish_pending": kit.finish_pending(), "money": economy.money, "followers": economy.followers, "posts": economy.posts.size()}
	if kit.is_dragging():
		var h := kit.dragged()
		d["held_angle"] = kit.align_angle_deg(h)
		d["held_at"] = _scr(kit.subject_center(h))
	if wf != null:
		var bx := wf.box
		d["wf"] = {"lid": wf.lid_on, "manual_out": wf.manual_out, "bags": bx.bag_state, "out": bx.bag_out, "done": wf.done, "coach": wf.coach.text}
	var m: Kit.Mod = null if wf != null else kit.current_module()
	if m != null:
		d["module"] = m.name
		d["unit"] = {}
		var items: Array = []
		for k in m.part_names:
			if kit.placed[k]:
				continue
			var mi := kit.parts[k] as MeshInstance3D
			var gl: Array = []
			if not kit.cut[k]:
				var gi := 0
				for g in kit._gates.get(k, []):
					if not g["cut"] and g.has("pos"):
						gl.append({"idx": gi, "at": _scr(g["pos"])})
					gi += 1
			items.append({"k": k, "cut": kit.cut[k], "at": _scr(kit.part_center(mi)), "to": _scr(kit.subject_target_center(mi)), "gates": gl})
		d["items"] = items
		if m.unit != null and not m.attached:
			d["unit"] = {"at": _scr(kit.subject_center(m.unit)), "to": _scr(kit.subject_target_center(m.unit)), "angle": kit.align_angle_deg(m.unit)}
	if kit.paint_pending():
		var pl: Array = []
		for k in kit.paint_required():
			pl.append({"k": k, "at": _scr(kit.part_center(kit.parts[k] as MeshInstance3D)), "p": kit._paint_prog.get(k, 0.0)})
		d["paint"] = pl
	JavaScriptBridge.eval("window.kbs=" + JSON.stringify(d))


func _on_auto_seated(n: Node3D) -> void:
	_rig_on()
	_hover = n


func _on_connected(kind: String, what: String) -> void:
	var t := {"peg": "Peg seated - solid click", "axle": "Axle joint seated - smooth click", "tab": "Armor tab clicked in"}[kind] as String
	_set_status("%s: %s" % [what.replace("_", " "), t])


func _load_pref() -> String:
	var cf := ConfigFile.new()
	if cf.load("user://prefs.cfg") == OK:
		return String(cf.get_value("build", "style", "hobbyist"))
	return "hobbyist"


func _on_style_cycle() -> void:
	var i := (Kit.PRESET_ORDER.find(kit.preset) + 1) % Kit.PRESET_ORDER.size()
	kit.set_preset(Kit.PRESET_ORDER[i])
	var cf := ConfigFile.new()
	cf.set_value("build", "style", kit.preset)
	cf.save("user://prefs.cfg")
	_refresh_style_button()
	_set_status("Build style: %s" % _style_help())


func _style_help() -> String:
	match kit.preset:
		"casual": return "Casual - strong magnet, pieces seat by themselves when lined up"
		"hobbyist": return "Hobbyist - gentle magnet, you press the piece in by letting go"
		_: return "Expert - tight fit, almost no help (R still turns it for you)"


func _refresh_style_button() -> void:
	if _style_button:
		_style_button.text = "Build style: %s (C)" % String(Kit.PRESETS[kit.preset]["label"])


func _on_hand_toggle() -> void:
	kit.hand_mode = not kit.hand_mode
	if _hand_button:
		_hand_button.text = "Hand assembly: %s (B)" % ("ON" if kit.hand_mode else "OFF")
	_set_status("Hand assembly ON: hold a piece, right-drag to turn it, line it up and release" if kit.hand_mode else "Hand assembly OFF: quick drag-and-snap")


func _on_guided() -> void:
	kit.set_guided(not kit.guided)
	_guided_button.text = "Guided: %s (G)" % ("ON" if kit.guided else "OFF")
	_set_status("Guided mode %s" % ("on: follow the manual" if kit.guided else "off: build in any order"))


func _on_paint_toggle() -> void:
	if wf != null:
		_set_status("The finish is chosen before the box is opened (Start over to change it)")
		return
	kit.set_paint_enabled(not kit.paint_enabled)
	_paint_button.text = "Paint this kit: %s (P)" % ("YES" if kit.paint_enabled else "NO")
	_set_status("Paint ON: parts come as raw grey plastic. When the kit is built you sweep the mouse over the glowing parts to spray the preset colours" if kit.paint_enabled else "Paint OFF: the kit keeps its moulded colours")
	if kit.paint_enabled and kit.is_complete():
		_focus_finish()


func _on_sticker_toggle() -> void:
	if def["stickers"] == "":
		return
	kit.set_stickers_enabled(not kit.stickers_enabled)
	_sticker_button.text = "Stickers: %s (S)" % ("YES" if kit.stickers_enabled else "NO")
	_set_status("Stickers ON: after building (and painting) you place each sticker where it blinks" if kit.stickers_enabled else "Stickers OFF")
	if kit.stickers_enabled and kit.is_complete():
		_focus_stage()


func _mark(i: int, done: int, cur := -2) -> String:
	if i < done:
		return "[color=#2a8a3a]OK[/color]"
	if i == done and cur != -1:
		return "[color=#c7791a]next[/color]"
	return "[color=#777]--[/color]"


func _pretty(n: String) -> String:
	return n.replace("_", " ")


func _refresh_manual() -> void:
	if _manual_label == null:
		return
	var m := kit.current_module()
	var t := "[b]ASSEMBLY MANUAL[/b]\n"
	if m == null and (kit.paint_enabled or kit.stickers_enabled):
		t = "[b]FINISHING GUIDE[/b]  %s design\n" % def["design"]
		if kit.paint_enabled:
			t += "\n[b]PAINT[/b]\n"
			for i in kit.paint_steps().size():
				var st: Dictionary = kit.paint_steps()[i]
				t += "%s  %d. %s\n" % [_mark(i, kit.paint_step), i + 1, st["name"]]
			if kit.paint_pending():
				var pg := kit.paint_progress()
				t += "\n[b]How:[/b] hold the LEFT mouse button and sweep over the parts glowing [color=#0a9fc0]cyan[/color] until each one turns to its real colours. Parts done: %d / %d\n" % [pg.x, pg.y]
		if kit.stickers_enabled:
			t += "\n[b]STICKERS[/b]  (%d / %d)\n" % [kit.sticker_done, kit.sticker_total()]
			if kit.sticker_pending():
				t += "[b]Now:[/b] %s\n" % kit.sticker_label(kit.sticker_done) if not kit.paint_pending() else "after the paint is done\n"
				if not kit.paint_pending():
					t += "\n[b]How:[/b] the sticker you hold is shown bottom-left. The camera flies to the spot - [b]click the blinking sticker[/b] on the model to stick it on.\n"
		if not kit.finish_pending():
			t += "\n[b]All done![/b] Take a photo to post your build."
		_manual_label.text = t
		return
	if m == null:
		_manual_label.text = t + "\n[b]All steps complete![/b]\nTake a photo to post your build."
		return
	t += "Step %d of %d\n\n" % [kit.step_number(), kit.steps().size()]
	if m.in_place:
		t += "[b]Build the Body[/b]\n1. Clip these parts off the sprue with the nippers (click them on the tray)\n2. Plug them onto the frame in the centre\n\n"
	else:
		t += "[b]Build the %s[/b]\n1. Clip these parts off the sprue (click them on the tray)\n2. Plug them together on its pad\n3. Carry the finished %s to the model\n\n" % [m.name, m.name]
	if def.has("steps"):
		for st in def["steps"]:
			if String(st["module"]).replace(" ", "_") == m.name.replace(" ", "_") or (m.in_place and st["module"] == "Chassis"):
				t += "[b]Runner %s[/b]\n" % st["runner"]
				for line in st["text"]:
					t += "- %s\n" % line
				t += "\n"
	for k in m.part_names:
		var num: String = String(def.get("numbers", {}).get(k, ""))
		var mark := "[color=#2a8a3a]OK[/color]" if kit.placed[k] else ("[color=#c7791a]clipped[/color]" if kit.cut[k] else "[color=#777]on sprue[/color]")
		t += "%s  %s %s\n" % [mark, num, _pretty(k)]
	if m.complete() and not m.attached:
		t += "\n[b]Now carry it to the model.[/b]"
	_manual_label.text = t


func _label(parent: Control) -> Label:
	var l := Label.new()
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	parent.add_child(l)
	return l


func _button(parent: Control, text: String, cb: Callable) -> Button:
	var b := Button.new()
	b.text = text
	b.focus_mode = Control.FOCUS_NONE
	b.pressed.connect(cb)
	parent.add_child(b)
	return b


func _stats_text() -> String:
	return "Followers: %d    Money: $%d    Kits: %d" % [economy.followers, economy.money, economy.kits_built]


func _refresh_hud() -> void:
	_stats_label.text = _stats_text()
	if _player_hud != null:
		_player_hud.update(economy, kit.placed_count(), kit.total())
	_progress_label.text = "Parts: %d / %d     Modules on the model: %d / %d" % [kit.placed_count(), kit.total(), kit.attached_count(), kit.module_total()]
	_progress_bar.max_value = maxf(kit.total(), 1)
	_progress_bar.value = kit.placed_count()
	_photo_button.disabled = not kit.is_complete() or kit.finish_pending()
	if _card:
		var show_card := kit.is_complete() and kit.sticker_pending() and not kit.paint_pending()
		_card.visible = show_card
		if show_card:
			_card_tex.texture = kit.sticker_texture(kit.sticker_done)
			if _last_sticker != kit.sticker_done:
				_last_sticker = kit.sticker_done
				rig.focus_view(kit.sticker_target(kit.sticker_done), 6.5, kit.sticker_normal(kit.sticker_done))
				_set_status("Click the blinking sticker: %s" % kit.sticker_label(kit.sticker_done))


func _set_status(text: String) -> void:
	_status_label.text = text
	if wf != null and wf.coach != null:
		wf.coach.text = text
		_status_timer.start()


# ---------------------------------------------------------------- events

func _on_part_placed(_name: String, _placed: int, _total: int) -> void:
	_refresh_hud()


func _on_module_completed(module_name: String) -> void:
	_set_status("%s finished! Drag it onto the model (H shows where)." % module_name if module_name != "Body" else "Body finished - now build the other modules and attach them.")
	_refresh_hud()


func _on_module_attached(module_name: String, _count: int, _total: int) -> void:
	if module_name != "Body":
		_set_status("%s attached!" % module_name)
	_refresh_hud()


func _on_kit_completed() -> void:
	_set_status("Kit complete! Now paint it: sweep the mouse over the glowing parts (hold left button)" if kit.finish_pending() else "Kit complete! Take a photo to post it.")
	_refresh_hud()
	if wf != null:
		wf.go_view("paint" if kit.finish_pending() else "main", true)
		wf.manual.close_book()
		_rig_on()
		return
	_focus_finish() if kit.finish_pending() else _focus_stage()


func _on_tidy() -> void:
	var n := kit.tidy()
	_set_status("Sent %d loose pieces back to the tray" % n if n > 0 else "Nothing to tidy")


## H: where does THIS piece go? Uses the piece you're holding, else the one you last pointed at.
func _on_hint() -> void:
	var n: Node3D = kit.dragged() if kit.is_dragging() else _hover
	if n == null or not is_instance_valid(n):
		_set_status("Pick up a piece (or point at one) and press H to see where it goes")
		return
	if n is MeshInstance3D and kit.placed.get(String(n.name), false):
		_set_status("That piece is already in place")
		return
	var target := kit.hint_for(n)
	_set_status("Hint: this goes %s" % kit.describe_target(n))
	# frame the piece and its target together so you can see both
	var from := kit.subject_center(n)
	var dist := clampf(from.distance_to(target) * 1.3, 12.0, 44.0)
	rig.focus((from + target) / 2.0 + Vector3(0, 1, 0), dist)
	# a hint on a piece you are only pointing at fades after a few seconds; while holding it stays
	if not kit.is_dragging():
		_hint_token += 1
		var token := _hint_token
		await get_tree().create_timer(4.0).timeout
		if token == _hint_token and not kit.is_dragging():
			kit.hide_hint()


func on_display_model() -> void:
	if hub == null:
		return
	var made := hub.bench_model()
	if made.is_empty():
		wf.say("Finish the paint first, then display it")
		return
	hub.go("cabinet", {"place": made["uid"]})


func on_play_model() -> void:
	if hub == null:
		return
	var made := hub.bench_model()
	if made.is_empty():
		wf.say("Finish the paint first, then try its moving parts")
		return
	hub.go("play", made["uid"])


func on_store_model() -> void:
	if hub == null:
		return
	var made := hub.bench_model()
	if made.is_empty():
		wf.say("Finish the paint first, then store it")
		return
	hub.col.move(String(made["uid"]), "storage")
	hub.refresh_world()
	hub.show_room()
	hub.say("Stored. You will find it under MyCollection")


func on_next_project() -> void:
	if hub != null:
		hub.bench_model()                      # registers the finished model before the player walks away
		hub.go("computer")


func on_leave_bench() -> void:
	if hub != null:
		hub.bench_model()
		hub.show_room()


func _on_photo() -> void:
	if hub != null:                                   # photographs are taken in the real light tent
		var made := hub.bench_model()
		if made.is_empty():
			_set_status("Finish the model first")
		else:
			hub.go("photo", made["uid"])
		return
	if wf != null:
		wf.show_loose(false)
	studio.open(kit.paint_enabled)


func _on_feed() -> void:
	_hud.visible = false
	feed.show_feed()


func _on_studio_closed() -> void:
	if wf != null:
		wf.show_loose(true)
	_refresh_hud()


func _on_posted(post: Dictionary) -> void:
	_set_status("Posted! %d stars - followers and money roll in over the next minute" % int(post.get("stars", 1)))
	_refresh_hud()
	_on_feed()
