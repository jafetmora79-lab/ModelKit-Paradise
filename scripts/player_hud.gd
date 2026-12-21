class_name PlayerHud
extends Control
## The workbench HUD: two small pills at the top edge (money / followers / rank, and the current model with its progress).
## Nothing sits over the work area; contextual controls stay in the bottom bar and the coach line.

var _money: Label
var _followers: Label
var _rank: Label
var _model: Label
var _count: Label
var _bar: ProgressBar
var _saved: Label
var _saved_tw: Tween


static func make(model_name: String) -> PlayerHud:
	var h := PlayerHud.new()
	h.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	h.mouse_filter = Control.MOUSE_FILTER_IGNORE
	h._build(model_name)
	return h


func _pill(anchor_preset: int) -> HBoxContainer:
	var pc := PanelContainer.new()
	pc.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var sb := UiStyle.box(Color(UiStyle.CHARCOAL.r, UiStyle.CHARCOAL.g, UiStyle.CHARCOAL.b, 0.78), 14, 8, Color(UiStyle.SAGE.r, UiStyle.SAGE.g, UiStyle.SAGE.b, 0.3), 1)
	pc.add_theme_stylebox_override("panel", sb)
	pc.set_anchors_and_offsets_preset(anchor_preset, Control.PRESET_MODE_MINSIZE, 10)
	add_child(pc)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 6)
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	pc.add_child(row)
	return row


func _label(parent: Node, variation := "") -> Label:
	var l := Label.new()
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	if variation != "":
		l.theme_type_variation = variation
	parent.add_child(l)
	return l


func _build(model_name: String) -> void:
	theme = UiStyle.make_theme()
	var left := _pill(Control.PRESET_TOP_LEFT)
	left.add_child(UiStyle.icon_rect("coin"))
	_money = _label(left, "Money")
	left.add_child(_spacer())
	left.add_child(UiStyle.icon_rect("followers"))
	_followers = _label(left)
	left.add_child(_spacer())
	left.add_child(UiStyle.icon_rect("star"))
	_rank = _label(left, "Muted")
	var mid := _pill(Control.PRESET_CENTER_TOP)
	_model = _label(mid)
	_model.text = ("SANDBOX   " if Profile.sandbox() else "") + model_name
	_bar = ProgressBar.new()
	_bar.show_percentage = false
	_bar.custom_minimum_size = Vector2(120, 10)
	_bar.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	mid.add_child(_bar)
	_count = _label(mid, "Muted")
	_saved = _label(mid, "Muted")
	_saved.text = "Saved"
	_saved.modulate.a = 0.0


## A quiet word that the project is safe on disk; it fades and never moves anything.
func flash_saved() -> void:
	if _saved == null or not is_inside_tree():
		return
	if _saved_tw != null and _saved_tw.is_valid():
		_saved_tw.kill()
	_saved.modulate.a = 1.0
	_saved_tw = create_tween()
	_saved_tw.tween_property(_saved, "modulate:a", 0.0, 0.6).set_delay(1.2)


func _spacer() -> Control:
	var c := Control.new()
	c.custom_minimum_size = Vector2(8, 0)
	c.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return c


func update(eco: Economy, placed: int, total: int) -> void:
	(_money.get_parent().get_parent() as Control).visible = not Profile.sandbox()
	_money.text = "$%d" % eco.money
	_followers.text = "%d" % eco.followers
	_rank.text = "%s (%d)" % [eco.rank_name(), eco.reputation()]
	_bar.max_value = maxf(total, 1)
	UiStyle.ease_bar(_bar, placed)
	_count.text = "%d / %d parts" % [placed, total]
