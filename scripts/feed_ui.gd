class_name FeedUI
extends CanvasLayer
## The player's profile feed: every posted photo with live likes, comments and followers earned.

signal closed

var economy: Economy
var _root: Control
var _list: VBoxContainer
var _head: Label
var _t := 0.0
var _thumbs: Dictionary = {}     # post id -> ImageTexture


func _init() -> void:
	layer = 20
	visible = false


func setup(eco: Economy) -> void:
	economy = eco
	_root = Control.new()
	_root.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(_root)
	var dim := ColorRect.new()
	dim.color = Color(0.03, 0.04, 0.06, 0.82)
	dim.set_anchors_preset(Control.PRESET_FULL_RECT)
	_root.add_child(dim)
	var panel := PanelContainer.new()
	panel.set_anchors_preset(Control.PRESET_CENTER)
	panel.custom_minimum_size = Vector2(760, 560)
	panel.offset_left = -380
	panel.offset_right = 380
	panel.offset_top = -290
	panel.offset_bottom = 290
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.11, 0.12, 0.16)
	sb.border_color = Color(0.28, 0.32, 0.42)
	sb.set_border_width_all(2)
	sb.set_corner_radius_all(10)
	sb.set_content_margin_all(16)
	panel.add_theme_stylebox_override("panel", sb)
	_root.add_child(panel)
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 10)
	panel.add_child(box)
	var top := HBoxContainer.new()
	box.add_child(top)
	_head = Label.new()
	_head.add_theme_font_size_override("font_size", 20)
	_head.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	top.add_child(_head)
	var close := Button.new()
	close.text = "Close"
	close.focus_mode = Control.FOCUS_NONE
	close.pressed.connect(hide_feed)
	top.add_child(close)
	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	box.add_child(scroll)
	_list = VBoxContainer.new()
	_list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_list.add_theme_constant_override("separation", 12)
	scroll.add_child(_list)


func show_feed() -> void:
	visible = true
	_rebuild()


func hide_feed() -> void:
	visible = false
	closed.emit()


func _process(delta: float) -> void:
	if not visible:
		return
	_t += delta
	if _t > 0.5:
		_t = 0.0
		_rebuild()


func _thumb(post: Dictionary) -> Texture2D:
	var id = post["id"]
	if _thumbs.has(id):
		return _thumbs[id]
	var img := Image.new()
	var raw := Marshalls.base64_to_raw(String(post.get("thumb", "")))
	if raw.size() > 0 and img.load_jpg_from_buffer(raw) == OK:
		var tex := ImageTexture.create_from_image(img)
		_thumbs[id] = tex
		return tex
	return null


func _rebuild() -> void:
	_head.text = "Your feed      Followers: %d      Money: $%d" % [economy.followers, economy.money]
	var scroll := _list.get_parent() as ScrollContainer
	var keep := scroll.scroll_vertical
	for c in _list.get_children():
		c.queue_free()
	if economy.posts.is_empty():
		var l := Label.new()
		l.text = "No posts yet.\nFinish a kit, open the Photo studio and post your first build!"
		l.modulate = Color(1, 1, 1, 0.6)
		_list.add_child(l)
		return
	var now := Time.get_unix_time_from_system()
	for post in economy.posts:
		_list.add_child(_card(post, Economy.live(post, now)))
	scroll.scroll_vertical = keep


func _card(post: Dictionary, lv: Dictionary) -> Control:
	var pc := PanelContainer.new()
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.16, 0.18, 0.23)
	sb.set_corner_radius_all(8)
	sb.set_content_margin_all(10)
	pc.add_theme_stylebox_override("panel", sb)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 14)
	pc.add_child(row)
	var tr := TextureRect.new()
	tr.custom_minimum_size = Vector2(220, 220)
	tr.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	tr.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	tr.texture = _thumb(post)
	row.add_child(tr)
	var col := VBoxContainer.new()
	col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	col.add_theme_constant_override("separation", 4)
	row.add_child(col)
	var cap := Label.new()
	cap.text = "@you   " + String(post["caption"])
	cap.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	cap.add_theme_font_size_override("font_size", 15)
	col.add_child(cap)
	var stars := int(post["stars"])
	var st := Label.new()
	st.text = "Rating: " + "*".repeat(stars) + "-".repeat(5 - stars) + "   (%d/100)" % int(post["score"])
	st.modulate = Color(1.0, 0.82, 0.3)
	col.add_child(st)
	var stats := Label.new()
	stats.text = "Likes: %d      New followers: +%d      Earned: $%d" % [lv["likes"], lv["followers"], lv["money"]]
	col.add_child(stats)
	if not lv["done"]:
		var bar := ProgressBar.new()
		bar.max_value = 1.0
		bar.value = Economy.progress(lv["age"])
		bar.show_percentage = false
		bar.custom_minimum_size = Vector2(0, 6)
		col.add_child(bar)
	var comments: Array = lv["comments"]
	for i in range(maxi(0, comments.size() - 4), comments.size()):
		var c := Label.new()
		c.text = "@%s: %s" % [comments[i]["u"], comments[i]["text"]]
		c.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		c.modulate = Color(1, 1, 1, 0.75)
		c.add_theme_font_size_override("font_size", 13)
		col.add_child(c)
	return pc
