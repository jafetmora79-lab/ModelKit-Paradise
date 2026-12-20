class_name TitleScreen
extends CanvasLayer
## Title screen: New game (asks before erasing a save), Continue (only with a save), Sound, Quit (not on the web).

signal start_game              # go to the kit shop (after New game or Continue)

var economy: Economy
var _root: Control
var _confirm: Control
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
	menu.can_resume = Economy.has_save()
	_root.add_child(menu)
	menu.chosen.connect(_on_chosen)
	_sound = AudioPanel.make(AudioManager.get_or_create(get_tree()))
	_sound.set_anchors_and_offsets_preset(Control.PRESET_CENTER_RIGHT, Control.PRESET_MODE_MINSIZE, 24)
	_sound.duck = false
	_root.add_child(_sound)
	_confirm = _make_confirm()
	_root.add_child(_confirm)


## Continue / New game / Sound / Quit from the workshop menu (indices 0..3).
func _on_chosen(i: int) -> void:
	if _confirm.visible:
		return
	match i:
		0:
			if Economy.has_save():
				start_game.emit()
		1:
			if Economy.has_save():
				_confirm.show()
			else:
				start_game.emit()
		2:
			_sound.toggle()
		3:
			if not OS.has_feature("web"):
				get_tree().quit()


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
		start_game.emit())
	row.add_child(yes)
	return dim
