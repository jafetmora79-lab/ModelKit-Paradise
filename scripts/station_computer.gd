class_name StationComputer
extends Station
## The computer at its own desk, running HobbyHub: kit store, tools and paints, the hobby feed, the collection and
## (later) commissions.

const TABS := ["Kit store", "Tools and paints", "Hobby feed", "Collection", "Commissions"]
const REPEAT_FREE_KIT := 50            # a second box of the free starter kit

var tab := "Kit store"
var _window: Control
var _body: VBoxContainer
var _wait := 0.0


func title() -> String:
	return ""


func view() -> Array:
	return [Vector3(-322, 40, -135), 92.0, PI / 2.0, 0.05, 60.0, 200.0]


func panel_width() -> float:
	return 0.0


func enter(arg: Variant) -> void:
	if arg is String and TABS.has(arg):
		tab = arg
	_wait = 0.55                      # the desktop comes up once the camera has arrived


func exit() -> void:
	if is_instance_valid(_window):
		_window.queue_free()
	_window = null


func process(dt: float) -> void:
	if _window == null and _wait >= 0.0:
		_wait -= dt
		if _wait < 0.0:
			_open()


func _open() -> void:
	var holder := Control.new()
	holder.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	holder.offset_left = 46
	holder.offset_right = -46
	holder.offset_top = 22
	holder.offset_bottom = -62
	hub.ui_root().add_child(holder)
	_window = holder
	var frame := PanelContainer.new()                    # the monitor's bezel
	frame.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.07, 0.10, 0.13, 0.98)
	sb.border_color = Color(0.02, 0.02, 0.03)
	sb.set_border_width_all(10)
	sb.set_corner_radius_all(10)
	sb.set_content_margin_all(18)
	frame.add_theme_stylebox_override("panel", sb)
	holder.add_child(frame)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 8)
	frame.add_child(v)
	var head := HBoxContainer.new()
	v.add_child(head)
	var name := StationHub.label(head, "HobbyHub")
	name.theme_type_variation = "Heading"
	name.custom_minimum_size = Vector2(150, 0)
	name.autowrap_mode = TextServer.AUTOWRAP_OFF
	for t in TABS:
		StationHub.button(head, t, func():
			tab = t
			fill()).name = "Tab" + t.replace(" ", "")
	var gap := Control.new()
	gap.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	head.add_child(gap)
	StationHub.button(head, "Close", hub.show_room)
	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	v.add_child(scroll)
	_body = VBoxContainer.new()
	_body.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_body.add_theme_constant_override("separation", 8)
	scroll.add_child(_body)
	fill()


func fill() -> void:
	if not is_instance_valid(_body):
		return
	for c in _body.get_children():
		_body.remove_child(c)
		c.queue_free()
	StationHub.label(_body, "$%d    Followers: %d    %s" % [hub.eco.money, hub.eco.followers, hub.eco.rank_name()], true)
	match tab:
		"Kit store": _store()
		"Tools and paints": _supplies()
		"Hobby feed": _feed()
		"Collection": _collection()
		_: StationHub.label(_body, "Commissions are not available yet. Customers will be able to order builds here in a later update.")


static func pieces(id: String) -> int:
	return 27 if id == "wolf" else (KitDefs.pipeline_data(id)["numbers"] as Dictionary).size()


static func level_of(id: String) -> int:
	var n := pieces(id)
	return 1 if n <= 32 else (2 if n <= 44 else 3)


static func price_of(id: String) -> int:
	var p: int = KitDefs.get_def(id)["price"]
	return p if p > 0 else REPEAT_FREE_KIT


## "" on success. A first purchase follows the follower gate; further boxes only need the money.
func buy_kit(id: String) -> String:
	var def := KitDefs.get_def(id)
	var price := price_of(id)
	if not hub.eco.has_kit(id):
		var why := hub.eco.buy_kit(id, int(def["price"]), int(def["need_followers"]))
		if why != "":
			return why
	else:
		if hub.eco.money < price:
			return "Needs $%d" % price
		hub.eco.money -= price
		hub.eco.save()
	hub.col.add_box(id)
	hub.refresh_world()
	return ""


func _grid(cols: int) -> GridContainer:
	var g := GridContainer.new()
	g.columns = cols
	g.add_theme_constant_override("h_separation", 10)
	g.add_theme_constant_override("v_separation", 10)
	_body.add_child(g)
	return g


func _card(parent: Control) -> VBoxContainer:
	var pc := PanelContainer.new()
	pc.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	parent.add_child(pc)
	var v := VBoxContainer.new()
	pc.add_child(v)
	return v


func _picture(parent: Control, tex: Texture2D, size: Vector2) -> void:
	var tr := TextureRect.new()
	tr.texture = tex
	tr.custom_minimum_size = size
	tr.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	tr.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	parent.add_child(tr)


func _store() -> void:
	var width := hub.get_viewport().get_visible_rect().size.x - 150.0
	var g := _grid(clampi(int(width / 230.0), 2, 5))
	for id in KitDefs.IDS:
		var def := KitDefs.get_def(id)
		var c := _card(g)
		var cover := "res://assets/kits/%s/%s_cover.jpg" % [id, id]
		if ResourceLoader.exists(cover):
			_picture(c, load(cover), Vector2(200, 110))
		StationHub.label(c, def["title"])
		var owned := hub.eco.has_kit(id)
		StationHub.label(c, "%d pieces - level %d%s" % [pieces(id), level_of(id), "  - sealed: %d" % int(hub.col.stock.get(id, 0)) if owned else ""], true)
		var need := int(def["need_followers"])
		var locked := not owned and hub.eco.followers < need
		var text := "Needs %d followers" % need if locked else "Buy  $%d" % (price_of(id) if owned else int(def["price"]))
		StationHub.button(c, text, func():
			var why := buy_kit(id)
			hub.say(why if why != "" else "%s is on the storage shelves" % def["title"])
			fill(), not locked and hub.eco.money >= (price_of(id) if owned else int(def["price"])))
	StationHub.button(_body, "TEST: +50 followers, +$500", func():
		hub.eco.followers += 50
		hub.eco.money += 500
		hub.eco.save()
		fill())


func _supplies() -> void:
	StationHub.label(_body, "Paints (used at the painting station)")
	var g := _grid(3)
	for id in PaintShop.PAINTS:
		var spec: Array = PaintShop.PAINTS[id]
		var c := _card(g)
		var swatch := ColorRect.new()
		swatch.color = spec[1]
		swatch.custom_minimum_size = Vector2(0, 14)
		c.add_child(swatch)
		StationHub.label(c, spec[0])
		var have := hub.col.paints.has(id)
		StationHub.button(c, "Owned" if have else "Buy  $%d" % spec[3], func():
			var why := PaintShop.buy_paint(hub.col, hub.eco, id)
			hub.say(why if why != "" else "Added to the paint rack")
			hub.refresh_world()
			fill(), not have and hub.eco.money >= int(spec[3]))
	StationHub.label(_body, "Tools (placed in the organizer and tool cabinet - display only until their mechanics exist)")
	var t := _grid(2)
	for id in PaintShop.TOOLS:
		var spec: Array = PaintShop.TOOLS[id]
		var c := _card(t)
		StationHub.label(c, spec[0])
		var have := hub.col.tools.has(id)
		StationHub.button(c, "Owned" if have else "Buy  $%d" % spec[1], func():
			var why := PaintShop.buy_tool(hub.col, hub.eco, id)
			hub.say(why if why != "" else "Delivered to the workshop")
			hub.refresh_world()
			fill(), not have and hub.eco.money >= int(spec[1]))


func _thumb(b64: String) -> Texture2D:
	var img := Image.new()
	if b64 == "" or img.load_jpg_from_buffer(Marshalls.base64_to_raw(b64)) != OK:
		return null
	return ImageTexture.create_from_image(img)


func _feed() -> void:
	var waiting: Array = hub.col.photos.filter(func(p): return not bool(p["posted"]))
	StationHub.label(_body, "Saved photographs (%d not uploaded)" % waiting.size())
	if waiting.is_empty():
		StationHub.label(_body, "Take photographs at the photography station, then upload them here.", true)
	var g := _grid(4)
	for p in waiting:
		var c := _card(g)
		_picture(c, _thumb(p["thumb"]), Vector2(160, 130))
		StationHub.button(c, "Upload", func():
			hub.col.upload(p["id"], hub.eco)
			fill())
	StationHub.label(_body, "Your posts")
	var now := Time.get_unix_time_from_system()
	for post in hub.eco.posts:
		var live := Economy.live(post, now)
		var r := HBoxContainer.new()
		r.add_theme_constant_override("separation", 12)
		_body.add_child(r)
		_picture(r, _thumb(String(post.get("thumb", ""))), Vector2(120, 100))
		var v := VBoxContainer.new()
		v.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		r.add_child(v)
		StationHub.label(v, String(post.get("caption", "")))
		StationHub.label(v, "%d likes   +%d followers   +$%d   %d comments" % [live["likes"], live["followers"], live["money"], (live["comments"] as Array).size()], true)
		for cm_ in (live["comments"] as Array).slice(-2):
			StationHub.label(v, "%s: %s" % [cm_["u"], cm_["text"]], true)


func _collection() -> void:
	StationHub.label(_body, "Completed models")
	if hub.col.models.is_empty():
		StationHub.label(_body, "None yet.", true)
	for m in hub.col.models:
		var r := HBoxContainer.new()
		_body.add_child(r)
		var l := StationHub.label(r, "%s  -  %s" % [hub.col.label(m), hub.col.where(m)])
		l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		StationHub.button(r, "Locate", locate.bind(m["uid"]))
	StationHub.label(_body, "Unfinished projects")
	var any := false
	for id in KitDefs.IDS:
		var state := Collection.build_state(id)
		if state.is_empty() or Collection.build_finished(state):
			continue
		any = true
		var r := HBoxContainer.new()
		_body.add_child(r)
		var on_bench: bool = id == hub.kit.def["id"] and not hub.col.bench_empty
		var l := StationHub.label(r, "%s  -  %s" % [KitDefs.get_def(id)["title"], "on the workbench" if on_bench else "stored on the shelves"])
		l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		StationHub.button(r, "Go to workbench" if on_bench else "Bring to workbench", func():
			if on_bench:
				hub.to_bench()
			else:
				hub.say(hub.start_kit(id)))
	if not any:
		StationHub.label(_body, "None.", true)
	StationHub.label(_body, "Sealed boxes")
	for id in hub.col.stock:
		if int(hub.col.stock[id]) > 0:
			var r := HBoxContainer.new()
			_body.add_child(r)
			var l := StationHub.label(r, "%s  x %d" % [KitDefs.get_def(id)["title"], int(hub.col.stock[id])])
			l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			StationHub.button(r, "Show on shelves", hub.go.bind("shelves", id))


## Fly to wherever a model is.
func locate(uid: String) -> void:
	var m := hub.col.model(uid)
	match String(m.get("loc", "")):
		"cabinet": hub.go("cabinet", String(m["slot"]))
		"photo": hub.go("photo")
		"paint": hub.go("paint")
		"bench": hub.to_bench()
		"storage": hub.go("cabinet", {"place": uid})
