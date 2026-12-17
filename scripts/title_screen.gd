class_name TitleScreen
extends CanvasLayer
## Title screen: New game (asks before erasing a save), Continue (only with a save), Sound, Quit (not on the web).

signal start_game              # go to the kit shop (after New game or Continue)

var economy: Economy
var _root: Control
var _confirm: Control
var _sound: AudioPanel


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
	var bg := TextureRect.new()
	var g := Gradient.new()
	g.colors = PackedColorArray([Color(0.06, 0.10, 0.08), Color(0.15, 0.25, 0.20), Color(0.09, 0.12, 0.11)])
	g.offsets = PackedFloat32Array([0.0, 0.55, 1.0])
	var gt := GradientTexture2D.new()
	gt.gradient = g
	gt.fill_from = Vector2(0.5, 0.0)
	gt.fill_to = Vector2(0.5, 1.0)
	bg.texture = gt
	bg.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	bg.stretch_mode = TextureRect.STRETCH_SCALE
	bg.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_root.add_child(bg)
	var col := VBoxContainer.new()
	col.set_anchors_and_offsets_preset(Control.PRESET_CENTER)
	col.grow_horizontal = Control.GROW_DIRECTION_BOTH
	col.grow_vertical = Control.GROW_DIRECTION_BOTH
	col.add_theme_constant_override("separation", 12)
	col.custom_minimum_size = Vector2(320, 0)
	_root.add_child(col)
	var title := Label.new()
	title.text = "ModelKit Paradise"
	title.theme_type_variation = "Title"
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	col.add_child(title)
	var sub := Label.new()
	sub.text = "A quiet little hobby room"
	sub.theme_type_variation = "Muted"
	sub.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	col.add_child(sub)
	var rule := ColorRect.new()
	rule.color = UiStyle.BRASS
	rule.custom_minimum_size = Vector2(0, 2)
	col.add_child(rule)
	var gap := Control.new()
	gap.custom_minimum_size = Vector2(0, 10)
	col.add_child(gap)
	var cont := _button(col, "Continue")
	cont.disabled = not Economy.has_save()
	cont.pressed.connect(func(): start_game.emit())
	var ng := _button(col, "New game")
	ng.pressed.connect(func():
		if Economy.has_save():
			_confirm.visible = true
		else:
			start_game.emit())
	var snd := _button(col, "Sound")
	snd.pressed.connect(func(): _sound.toggle())
	if not OS.has_feature("web"):
		var q := _button(col, "Quit")
		q.pressed.connect(func(): get_tree().quit())
	_sound = AudioPanel.make(AudioManager.get_or_create(get_tree()))
	_sound.set_anchors_and_offsets_preset(Control.PRESET_CENTER_RIGHT, Control.PRESET_MODE_MINSIZE, 24)
	_sound.duck = false
	_root.add_child(_sound)
	_confirm = _make_confirm()
	_root.add_child(_confirm)


func _button(parent: Node, text: String) -> Button:
	var b := Button.new()
	b.text = text
	b.theme_type_variation = "TitleButton"
	b.focus_mode = Control.FOCUS_NONE
	parent.add_child(b)
	return b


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
	no.pressed.connect(func(): dim.visible = false)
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
