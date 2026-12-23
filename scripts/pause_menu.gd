class_name PauseMenu
extends CanvasLayer
## Pause menu: pauses the tree, offers Resume, Sound settings, Kit shop, Start over (with confirmation) and Title screen.
## Esc closes it. Built on the shared UiStyle theme.

signal resumed
signal kit_shop
signal start_over
signal title
signal replay_intro
signal replay_guides

var _root: Control
var _sound: AudioPanel
var _confirm: Control
var _relaxed_btn: Button
var _camera_help: CheckBox
var _controls: Label
var open := false
var _vbox: VBoxContainer


static func make() -> PauseMenu:
	var p := PauseMenu.new()
	return p


func _ready() -> void:      # built once in the tree (the audio manager needs it)
	_build()


func _build() -> void:
	layer = 20
	process_mode = Node.PROCESS_MODE_ALWAYS
	_root = Control.new()
	_root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_root.theme = UiStyle.make_theme()
	_root.visible = false
	add_child(_root)
	var dim := ColorRect.new()
	dim.color = Color(0.04, 0.06, 0.05, 0.62)
	dim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_root.add_child(dim)
	var pc := PanelContainer.new()
	pc.set_anchors_and_offsets_preset(Control.PRESET_CENTER)
	pc.grow_horizontal = Control.GROW_DIRECTION_BOTH
	pc.grow_vertical = Control.GROW_DIRECTION_BOTH
	_root.add_child(pc)
	var v := VBoxContainer.new()
	v.custom_minimum_size = Vector2(260, 0)
	v.add_theme_constant_override("separation", 8)
	pc.add_child(v)
	_vbox = v
	var h := Label.new()
	h.text = "Paused"
	h.theme_type_variation = "Heading"
	v.add_child(h)
	_add(v, "Resume", close)
	_add(v, "Sound", func(): _sound.toggle())
	_add(v, "", _toggle_relaxed)
	_relaxed_btn = v.get_child(v.get_child_count() - 1) as Button
	_relaxed_btn.name = "Relaxed"
	_relaxed_btn.tooltip_text = "More forgiving snapping, hints on, fewer notifications, no stream panel"
	_relaxed_text()
	_camera_help = CheckBox.new()
	_camera_help.name = "CameraHelp"
	_camera_help.text = "Camera framing help (T)"
	_camera_help.focus_mode = Control.FOCUS_NONE
	_camera_help.button_pressed = bool(Prefs.get_value("relaxed_camera", true))
	_camera_help.visible = Relaxed.on()
	_camera_help.toggled.connect(func(on_: bool): Prefs.set_value("relaxed_camera", on_))
	v.add_child(_camera_help)
	_add(v, "Controls", func(): _controls.visible = not _controls.visible)
	_controls = Label.new()
	_controls.name = "ControlsList"
	_controls.text = CONTROLS
	_controls.theme_type_variation = "Muted"
	_controls.add_theme_font_size_override("font_size", 13)
	_controls.visible = false
	v.add_child(_controls)
	_add(v, "Kit shop", func(): _leave(kit_shop))
	_add(v, "Start this kit over", func(): _confirm.visible = true, "Danger")
	_add(v, "Title screen", func(): _leave(title))
	_add(v, "Replay introduction", func(): _leave(replay_intro))
	_add(v, "Replay tutorials", func(): _leave(replay_guides))
	_graphics_section(v)
	_sound = AudioPanel.make(AudioManager.get_or_create(get_tree()))
	_sound.process_mode = Node.PROCESS_MODE_ALWAYS
	_sound.duck = false
	_sound.set_anchors_and_offsets_preset(Control.PRESET_CENTER_RIGHT, Control.PRESET_MODE_MINSIZE, 24)
	_root.add_child(_sound)
	_confirm = _make_confirm()
	_root.add_child(_confirm)


const CONTROLS := "Drag: pick up and place     Right drag: look around\nWheel: zoom                 Space: bench view\nM: manual    H: hints       G: gather loose pieces\nR: line up   Q / E: turn    I: inspect a piece\nV: trim nub  F: sand        C: build style\nT: frame my pieces (Relaxed Mode)\nEsc: back, then pause"


func _toggle_relaxed() -> void:
	Relaxed.set_on(not Relaxed.on())
	_relaxed_text()
	_camera_help.visible = Relaxed.on()


func _relaxed_text() -> void:
	_relaxed_btn.text = "Relaxed Mode: %s" % ("ON" if Relaxed.on() else "OFF")


## Graphics quality: only the presets this build offers (the browser stops at Medium), saved, applied at once. The lines below the
## buttons list what the chosen preset really changes on this renderer.
func _graphics_section(v: VBoxContainer) -> void:
	var h := Label.new()
	h.text = "Graphics quality (%s renderer)" % ("compatibility" if not Graphics.has_forward() else "forward")
	h.theme_type_variation = "Muted"
	v.add_child(h)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 6)
	v.add_child(row)
	var info := Label.new()
	info.theme_type_variation = "Muted"
	info.add_theme_font_size_override("font_size", 12)
	var group := ButtonGroup.new()
	var refresh := func():
		info.text = "\n".join(Graphics.describe(String(Graphics.s.get("preset", "Medium"))))
	for n in Graphics.available():
		var b := Button.new()
		b.text = n
		b.toggle_mode = true
		b.button_group = group
		b.focus_mode = Control.FOCUS_NONE
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		b.button_pressed = n == String(Graphics.s.get("preset", ""))
		b.pressed.connect(func():
			Graphics.choose(n, get_viewport())
			refresh.call())
		row.add_child(b)
	v.add_child(info)
	refresh.call()


## Room lighting: atmosphere presets and the RGB accent colour (both saved). Called by main once the room exists.
func attach_room(room: HobbyRoom, env: Environment, fill: OmniLight3D, spot: SpotLight3D) -> void:
	var h := Label.new()
	h.text = "Room lighting"
	h.theme_type_variation = "Muted"
	_vbox.add_child(h)
	var presets := HBoxContainer.new()
	presets.add_theme_constant_override("separation", 6)
	_vbox.add_child(presets)
	for p in ["day", "evening", "night", "rain"]:
		var b := Button.new()
		b.text = p.capitalize()
		b.focus_mode = Control.FOCUS_NONE
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		b.pressed.connect(func():
			room.apply_preset(p, env, fill, spot, 1.2)
			room.save_settings())
		presets.add_child(b)
	var sw := HBoxContainer.new()
	sw.add_theme_constant_override("separation", 6)
	_vbox.add_child(sw)
	for n in HobbyRoom.ACCENTS:
		var c: Color = HobbyRoom.ACCENTS[n]
		var b := Button.new()
		b.tooltip_text = n
		b.focus_mode = Control.FOCUS_NONE
		b.custom_minimum_size = Vector2(32, 22)
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		for st in ["normal", "hover", "pressed"]:
			b.add_theme_stylebox_override(st, UiStyle.box(c.darkened(0.15), 6, 4, Color.WHITE if st != "normal" else Color(0, 0, 0, 0), 2))
		b.pressed.connect(func(): room.set_accent(c))
		sw.add_child(b)


func _add(parent: Node, text: String, cb: Callable, variation := "") -> void:
	var b := Button.new()
	b.text = text
	b.focus_mode = Control.FOCUS_NONE
	if variation != "":
		b.theme_type_variation = variation
	b.pressed.connect(cb)
	parent.add_child(b)


func _make_confirm() -> Control:
	var dim := ColorRect.new()
	dim.color = Color(0, 0, 0, 0.55)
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
	var m := Label.new()
	m.text = "Discard this build and begin the kit again?"
	v.add_child(m)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 10)
	v.add_child(row)
	var no := Button.new()
	no.text = "Cancel"
	no.focus_mode = Control.FOCUS_NONE
	no.pressed.connect(func(): dim.visible = false)
	row.add_child(no)
	var yes := Button.new()
	yes.text = "Start over"
	yes.theme_type_variation = "Danger"
	yes.focus_mode = Control.FOCUS_NONE
	yes.pressed.connect(func(): _leave(start_over))
	row.add_child(yes)
	return dim


func _leave(sig: Signal) -> void:
	close()
	sig.emit()


func toggle() -> void:
	if open:
		close()
	else:
		open_menu()


func open_menu() -> void:
	open = true
	_root.visible = true
	_confirm.visible = false
	get_tree().paused = true
	AudioManager.get_or_create(get_tree()).set_menu_open(true)


func close() -> void:
	if not open:
		return
	open = false
	_root.visible = false
	_sound.visible = false
	get_tree().paused = false
	AudioManager.get_or_create(get_tree()).set_menu_open(false)
	resumed.emit()


func _input(event: InputEvent) -> void:
	if FrameBudget.loading:
		return
	if open and event is InputEventKey and event.pressed and not event.echo and event.keycode == KEY_ESCAPE:
		close()
		get_viewport().set_input_as_handled()
