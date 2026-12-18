class_name AudioPanel
extends PanelContainer
## Volume sliders, music on/shuffle and track skip. Self-contained so the later pause menu / settings screen can embed it.
## Opening it ducks the music (AudioManager.set_menu_open).

var am: AudioManager
var duck := true            # false when embedded in a menu that already ducks the music
var _title: Label
var _status: Label
var _sliders := {}


static func make(am_: AudioManager) -> AudioPanel:
	var p := AudioPanel.new()
	p.am = am_
	p._build()
	return p


func _build() -> void:
	visible = false
	mouse_filter = Control.MOUSE_FILTER_STOP
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.08, 0.10, 0.09, 0.94)
	sb.set_corner_radius_all(10)
	sb.set_content_margin_all(14)
	add_theme_stylebox_override("panel", sb)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 8)
	add_child(v)
	var h := Label.new()
	h.text = "Sound"
	h.add_theme_font_size_override("font_size", 18)
	v.add_child(h)
	for row in [["master", "Master"], ["music", "Music"], ["ambience", "Room ambience"], ["sfx", "Interaction"], ["ui", "UI sounds"]]:
		var r := HBoxContainer.new()
		var l := Label.new()
		l.text = row[1]
		l.custom_minimum_size = Vector2(120, 0)
		r.add_child(l)
		var s := HSlider.new()
		s.min_value = 0.0
		s.max_value = 1.0
		s.step = 0.01
		s.value = float(am.settings[row[0]])
		s.custom_minimum_size = Vector2(190, 22)
		s.focus_mode = Control.FOCUS_NONE
		s.value_changed.connect(func(x): am.set_volume(row[0], x))
		r.add_child(s)
		_sliders[row[0]] = s
		v.add_child(r)
	var opts := HBoxContainer.new()
	var on := CheckBox.new()
	on.text = "Music"
	on.button_pressed = bool(am.settings["music_on"])
	on.focus_mode = Control.FOCUS_NONE
	on.toggled.connect(func(x): am.set_flag("music_on", x))
	opts.add_child(on)
	var sh := CheckBox.new()
	sh.text = "Shuffle"
	sh.button_pressed = bool(am.settings["shuffle"])
	sh.focus_mode = Control.FOCUS_NONE
	sh.toggled.connect(func(x): am.set_shuffle(x))
	opts.add_child(sh)
	v.add_child(opts)
	var tr := HBoxContainer.new()
	for spec in [["<", func(): am.prev_track()], [">", func(): am.next_track()]]:
		var b := Button.new()
		b.text = spec[0]
		b.focus_mode = Control.FOCUS_NONE
		b.pressed.connect(spec[1])
		tr.add_child(b)
	_title = Label.new()
	_title.add_theme_font_size_override("font_size", 13)
	tr.add_child(_title)
	v.add_child(tr)
	var test := Button.new()
	test.text = "Play test sound"
	test.focus_mode = Control.FOCUS_NONE
	test.pressed.connect(func(): am.cue("test", 0.0, "UI"))
	v.add_child(test)
	var st := Label.new()
	st.theme_type_variation = "Muted"
	st.add_theme_font_size_override("font_size", 11)
	st.text = am.status_text()
	_status = st
	v.add_child(st)
	var close := Button.new()
	close.text = "Close"
	close.focus_mode = Control.FOCUS_NONE
	close.pressed.connect(toggle)
	v.add_child(close)
	am.track_changed.connect(func(_t): _refresh())
	_refresh()


func _refresh() -> void:
	if am.tracks().is_empty():
		_title.text = "  No music files yet (assets/audio/music)"
	else:
		_title.text = "  " + (am.current_title if am.current_title != "" else "-")


func toggle() -> void:
	visible = not visible
	if visible and _status != null:
		_status.text = am.status_text()
	if duck:
		am.set_menu_open(visible)
	_refresh()
