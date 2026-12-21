class_name StreamHud
extends Control
## HobbyLive panel on the workbench: LIVE light, duration, viewers, earnings, followers, streak, a few chat lines, pause / end.
## Sits in the top-right corner, collapses to one line, and only the panel itself takes the mouse (the bench stays free).

var sm: StreamManager
var _panel: PanelContainer
var _dot: Panel
var _tag: StyleBoxFlat
var _state: Label
var _time: Label
var _stats: GridContainer
var _vals := {}
var _chat: VBoxContainer
var _btns: HBoxContainer
var _pause: Button
var _collapse: Button
var _collapsed := false
var _pop: Label
var _pop_sum := 0.0
var _pop_tw: Tween
var _sound: Callable                       # called per payment: plays the small coin tick
var _news: Label                           # one line of small news, fading
var _news_tw: Tween
var _toggles: HBoxContainer
var _chat_on := true
var _muted := false


static func make(manager: StreamManager, sound: Callable) -> StreamHud:
	var h := StreamHud.new()
	h.sm = manager
	h._sound = sound
	h.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	h.mouse_filter = Control.MOUSE_FILTER_IGNORE
	h._build()
	return h


func blocks(pos: Vector2) -> bool:
	var card := get_node_or_null("StreamSummary") as StreamSummaryCard
	if card != null and card.blocks(pos):
		return true
	return _panel.is_visible_in_tree() and _panel.get_global_rect().has_point(pos)


func _label(parent: Node, text := "", variation := "") -> Label:
	var l := Label.new()
	l.text = text
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	if variation != "":
		l.theme_type_variation = variation
	parent.add_child(l)
	return l


func _build() -> void:
	theme = UiStyle.make_theme()
	_panel = PanelContainer.new()
	_panel.name = "StreamPanel"
	_panel.set_anchors_and_offsets_preset(Control.PRESET_TOP_RIGHT, Control.PRESET_MODE_MINSIZE, 10)
	_panel.custom_minimum_size = Vector2(236, 0)
	_panel.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	add_child(_panel)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 5)
	_panel.add_child(v)
	var head := HBoxContainer.new()
	head.add_theme_constant_override("separation", 7)
	v.add_child(head)
	_dot = Panel.new()                                  # the small red LIVE tag: a pill with the word in it
	_dot.custom_minimum_size = Vector2(52, 22)
	_dot.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_tag = StyleBoxFlat.new()
	_tag.bg_color = Color(0.86, 0.14, 0.16)
	_tag.set_corner_radius_all(4)
	_dot.add_theme_stylebox_override("panel", _tag)
	_dot.mouse_filter = Control.MOUSE_FILTER_IGNORE
	head.add_child(_dot)
	_state = _label(_dot, "LIVE")
	_state.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_state.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_state.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_state.add_theme_font_override("font", UiStyle.F_HEAD)
	_state.add_theme_font_size_override("font_size", 14)
	_state.add_theme_color_override("font_color", Color.WHITE)
	_time = _label(head, "00:00")
	_time.add_theme_font_override("font", UiStyle.F_MONO)
	_time.add_theme_font_size_override("font_size", 13)
	_time.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_time.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_collapse = Button.new()
	_collapse.text = "-"
	_collapse.focus_mode = Control.FOCUS_NONE
	_collapse.custom_minimum_size = Vector2(28, 0)
	_collapse.tooltip_text = "Collapse the stream panel"
	_collapse.pressed.connect(func():
		_collapsed = not _collapsed
		_refresh())
	head.add_child(_collapse)
	_stats = GridContainer.new()
	_stats.columns = 2
	_stats.add_theme_constant_override("h_separation", 12)
	_stats.add_theme_constant_override("v_separation", 2)
	v.add_child(_stats)
	for k in [["viewers", "Viewers"], ["money", "Earned"], ["fol", "Followers"], ["streak", "Streak"]]:
		var cell := HBoxContainer.new()
		cell.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		cell.mouse_filter = Control.MOUSE_FILTER_IGNORE
		_stats.add_child(cell)
		var n := _label(cell, k[1], "Muted")
		n.add_theme_font_size_override("font_size", 11)
		var val := _label(cell, "0")
		val.add_theme_font_override("font", UiStyle.F_MONO)
		val.add_theme_font_size_override("font_size", 13)
		val.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		val.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
		_vals[k[0]] = val
	(_vals["money"] as Label).add_theme_color_override("font_color", UiStyle.AMBER)
	_chat = VBoxContainer.new()
	_chat.add_theme_constant_override("separation", 1)
	_chat.custom_minimum_size = Vector2(0, 62)
	_chat.clip_contents = true
	_chat.mouse_filter = Control.MOUSE_FILTER_IGNORE
	v.add_child(_chat)
	_news = _label(v, "", "Muted")
	_news.add_theme_color_override("font_color", UiStyle.AMBER)
	_news.add_theme_font_size_override("font_size", 11)
	_news.visible = false
	_toggles = HBoxContainer.new()
	_toggles.add_theme_constant_override("separation", 6)
	v.add_child(_toggles)
	_chat_on = bool(Prefs.get_value("stream_chat", true))
	_muted = bool(Prefs.get_value("stream_muted", false))
	for spec in [["ChatToggle", "Hides the chat lines"], ["MuteToggle", "No coin sounds or news lines"]]:
		var b := Button.new()
		b.name = spec[0]
		b.tooltip_text = spec[1]
		b.focus_mode = Control.FOCUS_NONE
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		b.add_theme_font_size_override("font_size", 12)
		b.pressed.connect(func():
			if spec[0] == "ChatToggle":
				_chat_on = not _chat_on
				Prefs.set_value("stream_chat", _chat_on)
			else:
				_muted = not _muted
				Prefs.set_value("stream_muted", _muted)
			_refresh())
		_toggles.add_child(b)
	_btns = HBoxContainer.new()
	_btns.add_theme_constant_override("separation", 6)
	v.add_child(_btns)
	_pause = Button.new()
	_pause.text = "Pause"
	_pause.focus_mode = Control.FOCUS_NONE
	_pause.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_pause.pressed.connect(func():
		if sm.is_paused():
			sm.resume()
		else:
			sm.pause())
	_btns.add_child(_pause)
	var end := Button.new()
	end.text = "End"
	end.theme_type_variation = "Danger"
	end.focus_mode = Control.FOCUS_NONE
	end.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	end.pressed.connect(func(): sm.end())
	_btns.add_child(end)
	sm.changed.connect(_refresh)
	sm.state_changed.connect(_refresh)
	sm.chat_line.connect(func(_u, _t): _refresh_chat())
	sm.earned.connect(_on_earned)
	sm.notice.connect(_on_notice)
	sm.ended.connect(func(r):
		var old := get_node_or_null("StreamSummary")
		if old != null:
			old.free()
		if float(r.get("t", 0)) >= 5.0:
			add_child(StreamSummaryCard.make(r)))
	_collapsed = (Engine.get_main_loop() as SceneTree).root.get_visible_rect().size.x < 1000.0
	_refresh()


func _process(_d: float) -> void:
	if visible and sm.is_active():
		_dot.modulate.a = 0.78 + 0.22 * sin(Time.get_ticks_msec() / 1000.0 * 3.0)


func _refresh() -> void:
	_panel.visible = sm.is_live() and not Relaxed.hide_stream()
	if not _panel.visible:
		return
	var paused := sm.is_paused()
	_state.text = "PAUSED" if paused else "LIVE"
	_tag.bg_color = Color(0.55, 0.38, 0.08) if paused else Color(0.86, 0.14, 0.16)
	_dot.modulate.a = 1.0
	_pause.text = "Resume" if paused else "Pause"
	var t := int(sm.s.get("t", 0.0))
	_time.text = "%02d:%02d" % [t / 60, t % 60]
	(_vals["viewers"] as Label).text = str(int(sm.s.get("viewers", 0)))
	(_vals["money"] as Label).text = "$%.2f" % float(sm.s.get("money", 0.0))
	(_vals["fol"] as Label).text = "+%d" % int(sm.s.get("fol_paid", 0))
	(_vals["streak"] as Label).text = "%d  x%s" % [int(sm.s.get("streak", 0)), String.num(StreamManager.streak_mult(int(sm.s.get("streak", 0))), 2)]
	_stats.visible = not _collapsed
	for k in ["money", "fol", "streak"]:
		(_vals[k] as Label).get_parent().visible = not Profile.sandbox()
	_chat.visible = not _collapsed and _chat_on
	_toggles.visible = not _collapsed
	(_toggles.get_node("ChatToggle") as Button).text = "Hide chat" if _chat_on else "Show chat"
	(_toggles.get_node("MuteToggle") as Button).text = "Unmute" if _muted else "Mute"
	if _muted:
		_news.visible = false
	_btns.visible = not _collapsed
	_collapse.text = "+" if _collapsed else "-"
	_collapse.tooltip_text = "Show the stream panel" if _collapsed else "Collapse the stream panel"
	_refresh_chat()


func _refresh_chat() -> void:
	if not _panel.visible or _collapsed or not _chat_on:
		return
	for c in _chat.get_children():
		c.queue_free()
	var lines: Array = sm.chat.slice(maxi(0, sm.chat.size() - 3))
	for ln in lines:
		var l := Label.new()
		l.text = "%s: %s" % [ln[0], ln[1]]
		l.theme_type_variation = "Muted"
		l.add_theme_font_size_override("font_size", 11)
		l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		l.custom_minimum_size = Vector2(150, 0)
		l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		l.mouse_filter = Control.MOUSE_FILTER_IGNORE
		l.max_lines_visible = 2
		_chat.add_child(l)


## "+$1.00" floats up under the panel; payments within a moment of each other merge into one number.
func _on_notice(text: String) -> void:
	if not _panel.visible or _muted or _collapsed or Relaxed.quiet():
		return
	AudioManager.get_or_create(get_tree()).cue("notify", -14.0, "UI")
	_news.text = text
	_news.visible = true
	_news.modulate.a = 1.0
	if _news_tw != null and _news_tw.is_valid():
		_news_tw.kill()
	_news_tw = create_tween()
	_news_tw.tween_property(_news, "modulate:a", 0.0, 1.0).set_delay(4.0)
	_news_tw.tween_callback(_news.hide)


func _on_earned(amount: float, _label_kind: String) -> void:
	if _muted or not _panel.visible:
		return
	if _sound.is_valid():
		_sound.call(amount)
	if _pop == null or not is_instance_valid(_pop) or _pop_tw == null or not _pop_tw.is_valid():
		_pop_sum = 0.0
		_pop = Label.new()
		_pop.mouse_filter = Control.MOUSE_FILTER_IGNORE
		_pop.add_theme_font_override("font", UiStyle.F_HEAD)
		_pop.add_theme_font_size_override("font_size", 22)
		_pop.add_theme_color_override("font_color", UiStyle.AMBER)
		_pop.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.8))
		_pop.add_theme_constant_override("outline_size", 4)
		add_child(_pop)
	_pop_sum += amount
	_pop.text = "+$%.2f" % _pop_sum
	var r := _panel.get_global_rect()
	_pop.position = Vector2(r.end.x - 110.0, r.end.y + 6.0)
	_pop.modulate.a = 1.0
	if _pop_tw != null and _pop_tw.is_valid():
		_pop_tw.kill()
	var l := _pop
	_pop_tw = create_tween()
	_pop_tw.tween_property(l, "position:y", l.position.y + 26.0, 1.0).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	_pop_tw.parallel().tween_property(l, "modulate:a", 0.0, 0.5).set_delay(0.6)
	_pop_tw.tween_callback(l.queue_free)
