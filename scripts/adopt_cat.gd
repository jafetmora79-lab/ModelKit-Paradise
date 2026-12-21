class_name AdoptCat
extends CanvasLayer
## The one-time offer in a new game, after the walk into the workshop.

signal closed

var _name: LineEdit


static func offer(m: Node3D) -> AdoptCat:
	var a := AdoptCat.new()
	a.name = "AdoptCat"
	a.layer = 60
	a._build()
	m.add_child(a)
	a.closed.connect(func():
		var cat := RoomCat.get_in(m)
		if cat != null:
			cat.refresh())
	return a


func _build() -> void:
	var dim := ColorRect.new()
	dim.color = Color(0, 0, 0, 0.6)
	dim.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(dim)
	var centre := CenterContainer.new()
	centre.set_anchors_preset(Control.PRESET_FULL_RECT)
	centre.theme = UiStyle.make_theme()
	add_child(centre)
	var panel := PanelContainer.new()
	panel.add_theme_stylebox_override("panel", UiStyle.panel_style(0.97))
	centre.add_child(panel)
	var box := VBoxContainer.new()
	box.custom_minimum_size.x = 440
	box.add_theme_constant_override("separation", 14)
	panel.add_child(box)
	var head := Label.new()
	head.text = "A tabby has found the workshop"
	head.add_theme_font_override("font", UiStyle.F_HEAD)
	head.add_theme_font_size_override("font_size", 26)
	box.add_child(head)
	var info := Label.new()
	info.text = "Would you like to adopt it? No feeding, costs or chores: it just keeps you company in the hobby room.\nYou can rename it or switch it off at the computer, under Settings > Pet."
	info.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	box.add_child(info)
	_name = LineEdit.new()
	_name.name = "CatNameEdit"
	_name.text = PetData.DEFAULT_NAME
	_name.max_length = PetData.MAX_NAME
	_name.select_all_on_focus = true
	_name.text_submitted.connect(func(_t): decide(true))
	box.add_child(_name)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 10)
	row.alignment = BoxContainer.ALIGNMENT_END
	box.add_child(row)
	for spec in [["NotNow", "Not now", false], ["Adopt", "Adopt", true]]:
		var b := Button.new()
		b.name = spec[0]
		b.text = spec[1]
		b.pressed.connect(decide.bind(spec[2]))
		row.add_child(b)


func decide(yes: bool) -> void:
	var d := PetData.load_pet()
	d["decided"] = true
	d["adopted"] = yes
	d["enabled"] = true
	d["name"] = PetData.clean_name(_name.text)
	PetData.save_pet(d)
	closed.emit()
	queue_free()


func _input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and not event.echo and event.keycode == KEY_ESCAPE:
		get_viewport().set_input_as_handled()
		decide(false)
