extends SceneTree
## Layout audit of the interface screens: text that does not fit its box, children sticking out of their parent, siblings that overlap.
## Needs a window, run on a COPY of the project:  godot --path <copy> --resolution 1280x720 -s tests/layout_audit.gd -- <out dir>
var report: PackedStringArray = []


func _initialize() -> void:
	_run()


func _is_clipped_by_scroll(n: Control) -> bool:
	var p := n.get_parent()
	while p != null:
		if p is ScrollContainer:
			return true
		p = p.get_parent()
	return false


func _visible(n: Control) -> bool:
	return n.is_visible_in_tree() and n.size.x > 0.0 and n.size.y > 0.0


func audit(root_c: Control, tag: String) -> void:
	var n_issues := 0
	var seen := 0
	for n in root_c.find_children("*", "Control", true, false):
		var c := n as Control
		if not _visible(c) or c is SubViewportContainer:
			continue
		var gr := c.get_global_rect()
		seen += 1
		if root_c is HobbyOs and not _is_clipped_by_scroll(c) and not root_c.get_global_rect().grow(2.0).encloses(gr) and not (c.get_parent() is Container and c.get_parent().get_parent() is Container and false):
			report.append("%s  OFF-SCREEN    %s %s at %s is outside the screen %s" % [tag, c.get_class(), str(gr.size), str(gr.position), str(root_c.get_global_rect().size)])
			n_issues += 1
		# 1. text that does not fit
		if c is Label:
			var l := c as Label
			if l.text != "" and l.autowrap_mode == TextServer.AUTOWRAP_OFF and not l.clip_text:
				var f := l.get_theme_font("font")
				var fs := l.get_theme_font_size("font_size")
				var w := f.get_string_size(l.text, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x
				if w > l.size.x + 1.5:
					report.append("%s  TEXT-WIDE   '%s' needs %d, box %d  (%s)" % [tag, l.text.left(40), w, l.size.x, l.get_path().get_concatenated_names().right(60)])
					n_issues += 1
			elif l.text != "" and l.autowrap_mode != TextServer.AUTOWRAP_OFF:
				var need := l.get_minimum_size().y
				if need > l.size.y + 1.5 and not l.clip_text:
					report.append("%s  TEXT-TALL   '%s' needs %d, box %d" % [tag, l.text.left(40), need, l.size.y])
					n_issues += 1
			if l.clip_text and l.text != "":
				var f2 := l.get_theme_font("font")
				var w2 := f2.get_string_size(l.text, HORIZONTAL_ALIGNMENT_LEFT, -1, l.get_theme_font_size("font_size")).x
				if w2 > l.size.x + 1.5:
					report.append("%s  TEXT-CLIPPED '%s' needs %d, box %d" % [tag, l.text.left(40), w2, l.size.x])
					n_issues += 1
		elif c is Button:
			var b := c as Button
			if b.text != "" and not b.clip_text and b.get_child_count() == 0:
				var f3 := b.get_theme_font("font")
				var fs3 := b.get_theme_font_size("font_size")
				var tw := f3.get_string_size(b.text, HORIZONTAL_ALIGNMENT_LEFT, -1, fs3).x
				var st := b.get_theme_stylebox("normal")
				var inner := b.size.x - st.get_margin(SIDE_LEFT) - st.get_margin(SIDE_RIGHT)
				if b.icon != null:
					inner -= minf(b.icon.get_width(), float(b.get_theme_constant("icon_max_width")) if b.get_theme_constant("icon_max_width") > 0 else 999.0) + 4
				if tw > inner + 1.5:
					report.append("%s  BTN-TEXT     '%s' needs %d, inner %d" % [tag, b.text.left(40), tw, inner])
					n_issues += 1
		# 2. sticking out of the parent (ignore scroll content and manual overlays)
		var par := c.get_parent()
		if par is Control and not (par is ScrollContainer) and not _is_clipped_by_scroll(c) and not (par is Button) and not (par is TabContainer):
			var pr := (par as Control).get_global_rect().grow(2.0)
			if not pr.encloses(gr) and (par as Control).is_visible_in_tree():
				report.append("%s  OUTSIDE      %s %s sticks out of %s %s" % [tag, c.get_class(), str(gr.size), par.get_class(), str((par as Control).get_global_rect().size)])
				n_issues += 1
		# 3. siblings overlapping inside a container (overflow squeezes them together)
		if par is Container and not _is_clipped_by_scroll(c) and not (par is ScrollContainer):
			for sib in par.get_children():
				if sib is Control and sib != c and sib.get_index() > c.get_index() and _visible(sib as Control):
					var inter := gr.intersection((sib as Control).get_global_rect())
					if inter.size.x > 3.0 and inter.size.y > 3.0:
						report.append("%s  OVERLAP      %s %s with %s %s" % [tag, c.get_class(), str(gr.size), sib.get_class(), str((sib as Control).get_global_rect().size)])
						n_issues += 1
	print("AUDIT ", tag, " controls=", seen, " issues=", n_issues)


func _run() -> void:
	var out: String = OS.get_cmdline_user_args()[0]
	KitDefs.selected = "wolf"
	var main: Node = load("res://scenes/main.tscn").instantiate()
	root.add_child(main)
	await create_timer(1.5).timeout
	var vs := root.get_visible_rect().size
	var res := "%dx%d" % [vs.x, vs.y]
	var hub: StationHub = main.hub
	# HobbyLive: a running stream with chat, and the stream HUD on the bench
	main.wf.choose_finish("prepainted")
	main.wf.stream_start()
	var sm: StreamManager = main.stream
	for i in 12:
		sm.on_cut("a%d#0" % i, "perfect")
	sm.on_step("0", "Left foreleg armour")
	sm.s["t"] = 3725.0
	sm.s["viewers"] = 1234
	await create_timer(0.5).timeout
	audit(main._stream_hud, res + " stream-hud")
	main._stream_hud._collapsed = true
	main._stream_hud._refresh()
	await create_timer(0.3).timeout
	audit(main._stream_hud, res + " stream-hud-collapsed")
	main._stream_hud._collapsed = false
	hub.to_bench()
	hub.show_room()
	await create_timer(0.6).timeout
	audit(hub._root, res + " room")
	for st in ["paint", "photo", "cabinet", "shelves", "organizer"]:
		var col: Collection = hub.col
		if st == "paint" and not col.models.is_empty():
			hub.claim(col.models[0]["uid"], "paint")
		hub.go(st)
		await create_timer(0.8).timeout
		audit(hub._root, res + " " + st)
	hub.go("computer")
	await create_timer(1.6).timeout
	var pc: StationComputer = hub.station
	for id in ["", "market", "supply", "modelgram", "collection", "commissions", "settings"]:
		pc.os.open(id)
		pc.os.refresh()
		await create_timer(0.7).timeout
		audit(pc.os, res + " os:" + (id if id != "" else "desktop"))
	var lv: AppLive = pc.os.apps["live"]
	for t in AppLive.TABS:
		lv.tab = t
		pc.os.open("live")
		pc.os.refresh()
		await create_timer(0.6).timeout
		audit(pc.os, res + " os:live-" + t)
	sm.end()
	for i in 4:
		sm.s["money"] = 1234.56
		sm._log_history({"kit": "rex", "money": 1234.56, "followers": 48, "peak": 321, "best": 27, "t": 3725, "rating": "S"}, true)
	lv.tab = "Past streams"
	pc.os.open("live")
	pc.os.refresh()
	await create_timer(0.6).timeout
	audit(pc.os, res + " os:live-history-full")
	var mk: AppMarket = pc.os.apps["market"]
	mk.detail = "wolf"
	pc.os.open("market")
	pc.os.refresh()
	await create_timer(0.6).timeout
	audit(pc.os, res + " os:market-detail")
	var mg: AppModelgram = pc.os.apps["modelgram"]
	for page in ["feed", "explore", "create", "activity", "profile"]:
		mg.page = page
		pc.os.open("modelgram")
		pc.os.refresh()
		await create_timer(0.6).timeout
		audit(pc.os, res + " os:modelgram-" + page)
	var sp: AppSupply = pc.os.apps["supply"]
	for cat in ["Paints", "Cutters", "Sanding", "Painting", "Photography", "Display"]:
		sp.category = cat
		pc.os.open("supply")
		pc.os.refresh()
		await create_timer(0.5).timeout
		audit(pc.os, res + " os:supply-" + cat)
	var q := {"rating": "S", "score": 98, "cutting": 99, "perfect": 40, "good": 10, "corrected": 12, "rough": 11, "residue": 12, "close": 13, "damage": 14, "blemish": 15}
	var card := CompleteScreen.make(KitDefs.get_def("riftspine"), 120, 12345, q, [["Photograph model", func(): pass], ["Place in display cabinet", func(): pass], ["Store model", func(): pass], ["Start another project", func(): pass], ["Customize and paint", func(): pass], ["Return to workshop", func(): pass]], {"money": 4321.55, "followers": 123, "peak": 4567, "best": 31, "donations": 88.5, "payout": 1200.25, "t": 3725})
	hub._ui.add_child(card)
	await create_timer(0.6).timeout
	audit(card, res + " completion")
	var f := FileAccess.open("%s/audit_%s.txt" % [out, res], FileAccess.WRITE)
	f.store_string("\n".join(report))
	f.close()
	quit()
