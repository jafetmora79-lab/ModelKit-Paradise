class_name StreamSummaryCard
extends Control
## Shown when the player ends a stream: what happened, in one card. Display only, nothing is paid here.


static func rows(r: Dictionary, sandbox: bool) -> Array:
	var t := int(r.get("t", 0))
	var out := [["Duration", "%d:%02d" % [t / 60, t % 60]], ["Peak viewers", str(int(r.get("peak", 0)))],
		["Average viewers", str(int(r.get("average", 0)))]]
	if not sandbox:
		out.append(["Followers gained", "+%d" % int(r.get("followers", 0))])
		out.append(["Donations", "$%.2f" % float(r.get("donations", 0.0))])
		out.append(["Total earned", "$%.2f" % float(r.get("money", 0.0))])
	var kit := String(r.get("kit", ""))
	out.append(["Model", String(KitDefs.get_def(kit)["title"]) if KitDefs.IDS.has(kit) else "-"])
	out.append(["Assembly", "%d%% to %d%%" % [int(r.get("progress_start", 0)), int(r.get("progress", 0))]])
	out.append(["Completed", "yes" if bool(r.get("done", false)) else "not yet"])
	if int(r.get("painted", 0)) > 0:
		out.append(["Modules painted", str(int(r["painted"]))])
	return out


static func make(r: Dictionary) -> StreamSummaryCard:
	var c := StreamSummaryCard.new()
	c.name = "StreamSummary"
	c.theme = UiStyle.make_theme()
	c.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	c.mouse_filter = Control.MOUSE_FILTER_IGNORE
	c._build(r)
	return c


func blocks(pos: Vector2) -> bool:
	return get_child_count() > 0 and (get_child(0).get_child(0) as Control).get_global_rect().has_point(pos)


func _build(r: Dictionary) -> void:
	var center := CenterContainer.new()
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(center)
	var pc := PanelContainer.new()
	center.add_child(pc)
	var v := VBoxContainer.new()
	v.custom_minimum_size = Vector2(340, 0)
	v.add_theme_constant_override("separation", 7)
	pc.add_child(v)
	var h := Label.new()
	h.text = "Stream over"
	h.theme_type_variation = "Heading"
	v.add_child(h)
	var g := GridContainer.new()
	g.columns = 2
	g.add_theme_constant_override("h_separation", 24)
	g.add_theme_constant_override("v_separation", 2)
	v.add_child(g)
	for row in rows(r, Profile.sandbox()):
		var n := Label.new()
		n.text = row[0]
		n.theme_type_variation = "Muted"
		n.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		g.add_child(n)
		var val := Label.new()
		val.text = row[1]
		val.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
		g.add_child(val)
	var moments: Array = r.get("highlights", [])
	if not moments.is_empty():
		var t := Label.new()
		t.text = "Highlights"
		t.theme_type_variation = "Muted"
		v.add_child(t)
		for m in moments.slice(maxi(0, moments.size() - 4)):
			var l := Label.new()
			l.text = "- " + String(m)
			l.add_theme_font_size_override("font_size", 12)
			v.add_child(l)
	var close := Button.new()
	close.name = "Close"
	close.text = "Back to the bench"
	close.focus_mode = Control.FOCUS_NONE
	close.pressed.connect(queue_free)
	v.add_child(close)


func _unhandled_key_input(event: InputEvent) -> void:
	if is_visible_in_tree() and event.is_action_pressed("ui_cancel"):
		get_viewport().set_input_as_handled()
		queue_free()
