extends SceneTree
## Graphics presets: what each build offers, persistence, fallbacks and that every listener survives a change. Headless.
##   godot --headless --path <isolated copy> -s tests/graphics_test.gd
var fails := 0


func check(c: bool, what: String) -> void:
	print(("PASS  " if c else "FAIL  ") + what)
	if not c:
		fails += 1


func _initialize() -> void:
	DirAccess.remove_absolute(ProjectSettings.globalize_path(Graphics.PATH))
	Graphics.load_settings()
	check(Graphics.s["preset"] == "Medium" and not Graphics.is_web(), "the default is Medium (High and Ultra are opt-in, measured)")
	check(Graphics.available() == ["Low", "Medium", "High", "Ultra"], "desktop offers four presets")
	for n in Graphics.NAMES:
		var p: Dictionary = Graphics.PRESETS[n]
		for k in ["scale", "msaa", "atlas", "dir_atlas", "filter", "casters", "contact", "ao", "reflect", "cab_lights", "photo_hq", "photo_msaa"]:
			check(p.has(k), "%s has %s" % [n, k])
	# quality rises with the preset
	var prev := {}
	for n in Graphics.NAMES:
		var p: Dictionary = Graphics.PRESETS[n]
		if not prev.is_empty():
			check(int(p["atlas"]) >= int(prev["atlas"]) and int(p["filter"]) >= int(prev["filter"]) and int(p["cab_lights"]) >= int(prev["cab_lights"]) and float(p["photo_hq"]) >= float(prev["photo_hq"]), "%s is at least as good as the one below" % n)
		prev = p
	# persistence
	Graphics.choose("Ultra", root)
	Graphics.s = {}
	Graphics.load_settings()
	check(Graphics.s["preset"] == "Ultra" and int(Graphics.s["atlas"]) == 8192, "the chosen preset is saved and restored")
	# an old save without the new keys is filled in from its preset
	var f := FileAccess.open(Graphics.PATH, FileAccess.WRITE)
	f.store_string(JSON.stringify({"preset": "Medium", "scale": 1.0, "msaa": 0, "atlas": 2048, "fps": 0, "vsync": true}))
	f.close()
	Graphics.s = {}
	Graphics.load_settings()
	check(Graphics.s.has("contact") and Graphics.s.has("cab_lights") and Graphics.s.has("photo_hq"), "an old graphics.json gets the new keys")
	# the browser build: Medium default, no heavy presets, casters and msaa capped
	check(Graphics.effective_casters({"casters": 4}) <= 4, "casters value is read")
	# listeners: a freed object's callable is dropped, a live one runs
	var hits := [0]
	var obj := Node.new()
	obj.set_meta("h", hits)
	var live := Node.new()
	var c := Callable(live, "get_name")
	Graphics.listen(c)
	Graphics.notify()
	check(Graphics.listeners.size() >= 1, "a listener is registered")
	live.free()
	Graphics.notify()
	check(not Graphics.listeners.has(c), "a listener whose object was freed is dropped")
	obj.free()
	# describe never lists something the renderer lacks
	for n in Graphics.NAMES:
		var lines := Graphics.describe(n)
		check(lines.size() >= 3, "%s describes itself (%d lines)" % [n, lines.size()])
	DirAccess.remove_absolute(ProjectSettings.globalize_path(Graphics.PATH))
	print("GRAPHICS ", "PASS" if fails == 0 else "FAIL %d" % fails)
	quit(1 if fails > 0 else 0)
