class_name TitleScreen
extends CanvasLayer
## Title screen: New game (asks before erasing a save), Continue (only with a save), Sound, Quit (not on the web).

signal start_game              # go to the kit shop (after New game or Continue)

var economy: Economy
var _root: Control
var _confirm: Control
var _confirm_text: Label
var _picker: Control
var _picker_box: VBoxContainer
var _sound: AudioPanel
var _menu


static func make(eco: Economy) -> TitleScreen:
	var t := TitleScreen.new()
	t.economy = eco
	return t


func _ready() -> void:      # built once in the tree (the audio manager needs it)
	_build()


func _build() -> void:
	layer = 10
	_root = Control.new()
	_root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_root.theme = UiStyle.make_theme()
	add_child(_root)
	var menu = preload("res://workshop/menu.gd").new()
	_menu = menu
	menu.can_resume = Profile.has_save(Profile.CAREER) or Profile.has_save(Profile.SANDBOX)
	_root.add_child(menu)
	if KitDefs.Demo.on():
		menu.add_note("DEMO", "%d kits to build, tutorial included" % KitDefs.IDS.size())
	menu.chosen.connect(_on_chosen)
	_sound = AudioPanel.make(AudioManager.get_or_create(get_tree()))
	_sound.set_anchors_and_offsets_preset(Control.PRESET_CENTER_RIGHT, Control.PRESET_MODE_MINSIZE, 24)
	_sound.duck = false
	_root.add_child(_sound)
	_picker = _make_picker()
	_root.add_child(_picker)
	_confirm = _make_confirm()
	_root.add_child(_confirm)


## Continue / New game / Sound / Quit from the workshop menu (indices 0..3).
func _on_chosen(i: int) -> void:
	if _confirm.visible or _picker.visible:
		return
	match i:
		0:
			var career := Profile.has_save(Profile.CAREER)
			var box := Profile.has_save(Profile.SANDBOX)
			if career and box:
				_pick(false)
			elif career or box:
				_play(Profile.CAREER if career else Profile.SANDBOX)
		1:
			if KitDefs.Demo.on():             # one game, no choice of modes
				_fresh = true
				_choose(Profile.CAREER)
			else:
				_pick(true)
		2:
			_sound.toggle()
		3:
			if not OS.has_feature("web"):
				get_tree().quit()


const MODES := [
	[Profile.CAREER, "Career Mode", "Start your hobby journey, build your collection, grow your audience and create your dream workshop."],
	[Profile.SANDBOX, "Sandbox Mode", "Your workbench. Your rules. Every model and tool available from the beginning. Just relax and build."]]
var _fresh := false


func _play(mode: String) -> void:
	Profile.mode = mode
	_picker.hide()
	start_game.emit()


## The two mode cards: for a new game (`fresh`) or to say which saved game to continue.
func _pick(fresh: bool) -> void:
	_fresh = fresh
	for c in _picker_box.get_children():
		c.queue_free()
	var h := Label.new()
	h.text = "New game" if fresh else "Continue which game?"
	h.theme_type_variation = "Heading"
	_picker_box.add_child(h)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 14)
	_picker_box.add_child(row)
	for m in MODES:
		var mode: String = m[0]
		var saved := Profile.has_save(mode)
		var card := PanelContainer.new()
		row.add_child(card)
		var v := VBoxContainer.new()
		v.add_theme_constant_override("separation", 10)
		card.add_child(v)
		var name_ := Label.new()
		name_.text = m[1]
		name_.theme_type_variation = "Heading"
		v.add_child(name_)
		var text := Label.new()
		text.text = m[2]
		text.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		text.custom_minimum_size = Vector2(300, 90)
		v.add_child(text)
		var note := Label.new()
		note.text = "Saved game found" if saved else "No saved game yet"
		note.theme_type_variation = "Muted"
		v.add_child(note)
		var go := Button.new()
		go.name = "Mode_" + mode
		go.text = ("Start " if fresh else "Continue ") + String(m[1]).get_slice(" ", 0)
		go.disabled = not fresh and not saved
		go.focus_mode = Control.FOCUS_NONE
		go.pressed.connect(func(): _choose(mode))
		v.add_child(go)
	var back := Button.new()
	back.name = "Back"
	back.text = "Back (Esc)"
	back.focus_mode = Control.FOCUS_NONE
	back.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	back.pressed.connect(_close_picker)
	_picker_box.add_child(back)
	_picker.show()


func _choose(mode: String) -> void:
	if not _fresh:
		_play(mode)
		return
	if Profile.has_save(mode):
		Profile.mode = mode
		_picker.hide()
		_confirm_text.text = "This erases your %s game only: its models, unfinished builds and progress." % ("demo" if KitDefs.Demo.on() else "Sandbox" if mode == Profile.SANDBOX else "Career")
		_confirm.show()
	else:
		Profile.mode = mode
		economy.reset_all()
		_play(mode)


func _close_picker() -> void:
	_picker.hide()
	_menu.restore()


func _unhandled_key_input(event: InputEvent) -> void:
	if _picker != null and _picker.visible and event.is_action_pressed("ui_cancel"):
		get_viewport().set_input_as_handled()
		_close_picker()


func _make_picker() -> Control:
	var dim := ColorRect.new()
	dim.color = Color(0, 0, 0, 0.6)
	dim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	dim.visible = false
	var center := CenterContainer.new()
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	dim.add_child(center)
	var pc := PanelContainer.new()
	center.add_child(pc)
	_picker_box = VBoxContainer.new()
	_picker_box.add_theme_constant_override("separation", 12)
	pc.add_child(_picker_box)
	return dim


func _make_confirm() -> Control:
	var dim := ColorRect.new()
	dim.color = Color(0, 0, 0, 0.6)
	dim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	dim.visible = false
	var pc := PanelContainer.new()
	pc.set_anchors_and_offsets_preset(Control.PRESET_CENTER)
	pc.grow_horizontal = Control.GROW_DIRECTION_BOTH
	pc.grow_vertical = Control.GROW_DIRECTION_BOTH
	dim.add_child(pc)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 10)
	pc.add_child(v)
	var h := Label.new()
	h.text = "Start a new game?"
	h.theme_type_variation = "Heading"
	v.add_child(h)
	var m := Label.new()
	m.text = "This erases your money, followers, posts and unfinished builds."
	_confirm_text = m
	v.add_child(m)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 10)
	v.add_child(row)
	var no := Button.new()
	no.text = "Keep my game"
	no.focus_mode = Control.FOCUS_NONE
	no.pressed.connect(func():
		dim.visible = false
		_menu.restore())
	row.add_child(no)
	var yes := Button.new()
	yes.text = "Erase and start"
	yes.theme_type_variation = "Danger"
	yes.focus_mode = Control.FOCUS_NONE
	yes.pressed.connect(func():
		economy.reset_all()
		dim.visible = false
		_play(Profile.mode))
	row.add_child(yes)
	return dim
