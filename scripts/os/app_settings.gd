class_name AppSettings
extends OsApp

var section := "Profile"


func _apply_graphics() -> void:
	Graphics.apply(os.get_viewport())
	Graphics.save()
	os.refresh()


func title() -> String:
	return "Settings"


func build(root: VBoxContainer) -> void:
	var head := OsUi.flow(root)
	head.add_child(OsIcon.make("gear", 31, Color(HobbyOs.APPS["settings"][3], 0.15), HobbyOs.APPS["settings"][3]))
	OsUi.label(head, "Settings", "Heading")
	for page in ["Profile","Display","Graphics","Cutting","Audio","Pet"]:
		OsUi.chip(head, page, section == page, func():
			section = page
			os.refresh()).name = "Page" + page
	var body := OsUi.scroll(root)
	match section:
		"Profile": _profile(body)
		"Graphics": _graphics(body)
		"Display": _display(body)
		"Cutting": _cutting(body)
		"Audio": _audio(body)
		"Pet": _pet(body)


func _profile(body: VBoxContainer) -> void:
	var row := OsUi.hbox(body, 16)
	if os.size.x >= 940:
		var profile := OsUi.card(row, OsUi.SURFACE_2, 18, false)
		profile.custom_minimum_size.x = 218
		profile.alignment = BoxContainer.ALIGNMENT_CENTER
		var portrait := OsIcon.make("user", 64, Color("244859"), Color("65efd8"))
		portrait.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
		profile.add_child(portrait)
		OsUi.label(profile, col().social.name, "Heading", true).horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		OsUi.label(profile, eco().rank_name(), "Muted").horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	var c := OsUi.card(row, OsUi.SURFACE, 14)
	OsUi.label(c, "Profile name", "Muted")
	var name := LineEdit.new()
	name.name = "ProfileName"
	name.text = col().social["name"]
	name.max_length = 18
	c.add_child(name)
	OsUi.label(c, "Profile bio", "Muted")
	var bio := LineEdit.new()
	bio.text = col().social["bio"]
	bio.max_length = 90
	c.add_child(bio)
	OsUi.button(c, "Save changes", func():
		if name.text.strip_edges() != "":
			col().social["name"] = name.text.strip_edges()
		col().social["bio"] = bio.text.strip_edges()
		col().save()
		os.notify("Profile saved", false)
		os.refresh(), "Primary")


func _display(body: VBoxContainer) -> void:
	var t := OsUi.card(body, OsUi.SURFACE, 14)
	OsUi.label(t, "Text size", "Muted")
	var sizes := OsUi.flow(t)
	for spec in [["Small", 1.0], ["Medium", 1.15], ["Large", 1.35]]:
		OsUi.chip(sizes, spec[0], is_equal_approx(os.pc.text_scale(), spec[1]), os.pc.set_text_scale.bind(spec[1])).name = "Text" + spec[0]
	var w := OsUi.card(body, OsUi.SURFACE, 14)
	OsUi.label(w, "Desktop picture", "Muted")
	OsUi.label(w, "Use any picture from this computer as the background of HobbyOS.", "", true)
	var wr := OsUi.flow(w)
	OsUi.button(wr, "Choose picture", os.choose_wallpaper, "Primary").name = "ChoosePicture"
	OsUi.button(wr, "Default background", os.clear_wallpaper).name = "DefaultPicture"


func _graphics(body: VBoxContainer) -> void:
	var g := OsUi.card(body, OsUi.SURFACE, 14)
	OsUi.label(g, "Graphics", "Muted")
	var gp := OsUi.flow(g)
	for n in Graphics.NAMES:
		OsUi.chip(gp, n, Graphics.s["preset"] == n, func():
			Graphics.preset(n)
			_apply_graphics()).name = "Gfx" + n
	var web := OS.has_feature("web")
	OsUi.label(g, "Anti-aliasing", "Muted")
	var aa := OsUi.flow(g)
	for spec in [["Off", 0], ["2x", 2], ["4x", 4]]:
		if web and spec[1] > 2:
			continue
		OsUi.chip(aa, spec[0], int(Graphics.s["msaa"]) == spec[1], func():
			Graphics.s["msaa"] = spec[1]
			Graphics.s["preset"] = "Custom"
			_apply_graphics()).name = "AA" + spec[0]
	OsUi.label(g, "Render scale", "Muted")
	var rs := OsUi.flow(g)
	for spec in [["75%", 0.75], ["100%", 1.0]]:
		OsUi.chip(rs, spec[0], is_equal_approx(float(Graphics.s["scale"]), spec[1]), func():
			Graphics.s["scale"] = spec[1]
			Graphics.s["preset"] = "Custom"
			_apply_graphics()).name = "Scale" + spec[0]
	if not web:
		OsUi.label(g, "Frame limit and window", "Muted")
		var fr := OsUi.flow(g)
		for spec in [["30 fps", 30], ["60 fps", 60], ["120 fps", 120], ["No limit", 0]]:
			OsUi.chip(fr, spec[0], int(Graphics.s["fps"]) == spec[1], func():
				Graphics.s["fps"] = spec[1]
				_apply_graphics()).name = "Fps" + str(spec[1])
		OsUi.chip(fr, "VSync on" if Graphics.s["vsync"] else "VSync off", bool(Graphics.s["vsync"]), func():
			Graphics.s["vsync"] = not bool(Graphics.s["vsync"])
			_apply_graphics()).name = "VSync"
		OsUi.chip(fr, "Fullscreen" if Graphics.s["fullscreen"] else "Windowed", bool(Graphics.s["fullscreen"]), func():
			Graphics.s["fullscreen"] = not bool(Graphics.s["fullscreen"])
			_apply_graphics()).name = "Fullscreen"
	OsUi.chip(g, "Performance overlay (F3)", bool(Graphics.s.get("overlay", false)), func():
		var ov := os.get_tree().root.find_child("PerfOverlay", true, false) as PerfOverlay
		if ov != null:
			ov.set_on(not ov.visible)
		os.refresh()).name = "Overlay"


func _cutting(body: VBoxContainer) -> void:
	var cs := OsUi.card(body, OsUi.SURFACE, 14)
	OsUi.label(cs, "Cutting assist", "Muted")
	OsUi.label(cs, "Relaxed shows the whole cutting zone, Standard only a perfect cut, Precision gives no help. Changes apply at once.", "", true)
	var cf := OsUi.flow(cs)
	for n in GateQuality.ASSIST:
		OsUi.chip(cf, n, GateQuality.assist() == n, func():
			Graphics.s["assist"] = n
			Graphics.save()
			os.refresh()).name = "Assist" + n
	OsUi.label(cs, "Guide: click a runner to start cutting. Slide the nippers along a gate with the mouse; the dot is the blade contact (green = perfect). Cut close to the part but not into it. A cut far from the part leaves a nub: hold the piece (or press I) and press V to trim, F to sand. Sanding too long leaves a dull patch. Neat work raises the build rating (S, A, B, C, D) on the completion screen. Nothing here stops a model from being built.", "Muted", true)


func _audio(body: VBoxContainer) -> void:
	var s := OsUi.card(body, OsUi.SURFACE, 14)
	OsUi.label(s, "Sound", "Muted")
	var am := AudioManager.get_or_create(os.get_tree())
	for row in [["master", "Master"], ["music", "Music"], ["ambience", "Room ambience"], ["sfx", "Interaction sounds"], ["ui", "UI sounds"]]:
		var channel := OsUi.hbox(s)
		var caption := OsUi.label(channel, row[1], "Muted")
		caption.custom_minimum_size.x = 170
		var sl := HSlider.new()
		sl.min_value = 0.0
		sl.max_value = 1.0
		sl.step = 0.01
		sl.value = float(am.settings[row[0]])
		sl.custom_minimum_size = Vector2(240, 22)
		sl.name = "Vol_" + row[0]
		sl.value_changed.connect(func(x): am.set_volume(row[0], x))
		sl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		channel.add_child(sl)


func _pet(body: VBoxContainer) -> void:
	var d := PetData.load_pet()
	var c := OsUi.card(body, OsUi.SURFACE, 14)
	OsUi.label(c, "Workshop cat", "Muted")
	OsUi.label(c, "A tabby for the hobby room. No feeding, costs or chores. Click it in the room view to pet it." if not d["adopted"]
		else ("%s lives in the hobby room." % d["name"] if d["enabled"] else "%s is switched off." % d["name"]), "", true)
	var name := LineEdit.new()
	name.name = "CatNameEdit"
	name.text = d["name"]
	name.max_length = PetData.MAX_NAME
	c.add_child(name)
	var row := OsUi.flow(c)
	var keep := func(changes: Dictionary, message: String):
		var now := PetData.load_pet()
		now.merge(changes, true)
		now["decided"] = true
		now["name"] = PetData.clean_name(name.text)
		PetData.save_pet(now)
		var cat := RoomCat.get_in(os.pc.hub.main)
		if cat != null:
			cat.refresh()
		os.notify(message, false)
		os.refresh()
	if not d["adopted"]:
		OsUi.button(row, "Adopt", keep.bind({"adopted": true, "enabled": true}, "Welcome to the workshop"), "Primary").name = "AdoptCat"
	else:
		OsUi.button(row, "Save name", keep.bind({}, "Name saved"), "Primary").name = "RenameCat"
		OsUi.button(row, "Switch off" if d["enabled"] else "Switch on", keep.bind({"enabled": not d["enabled"]}, "Saved")).name = "ToggleCat"
	var credit := OsUi.card(body, OsUi.SURFACE, 14)
	OsUi.label(credit, "Cat sound credits", "Muted")
	OsUi.label(credit, "\"Cat Meow 2\" by Cat Stevens, SoundBible (soundbible.com/1954-Cat-Meow-2.html), CC BY 3.0 (creativecommons.org/licenses/by/3.0). Edited to a single meow, filtered, faded, level adjusted, mono.\n\"Whiskers' purr edit\" by Adam Cuerden, edited by X! (Wikimedia Commons), public domain. Filtered, faded, resampled, mono.", "Muted", true)
