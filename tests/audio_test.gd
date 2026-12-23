extends SceneTree
## Audio manager: buses, persistence, playlist order (no immediate repeats), cross-fade state, pause ducking, panel build.
##   godot --headless --path . -s tests/audio_test.gd
var ok := true


func check(c: bool, what: String) -> void:
	print(("ok   " if c else "FAIL ") + what)
	if not c:
		ok = false


func _tone(hz: float) -> AudioStreamWAV:
	var n := 2205
	var d := PackedByteArray()
	d.resize(n * 2)
	for i in n:
		d.encode_s16(i * 2, int(sin(TAU * hz * i / 22050.0) * 8000.0))
	var w := AudioStreamWAV.new()
	w.format = AudioStreamWAV.FORMAT_16_BITS
	w.mix_rate = 22050
	w.data = d
	return w


func _initialize() -> void:
	_run()


func _run() -> void:
	var path := "user://audio_test.json"
	DirAccess.remove_absolute(ProjectSettings.globalize_path(path))
	var m := AudioManager.new()
	m.settings_path = path
	root.add_child(m)
	await process_frame
	for b in AudioManager.BUSES:
		check(AudioServer.get_bus_index(b) >= 0, "bus %s exists" % b)
	var named := m.tracks().map(func(p): return p.get_file().get_basename())
	check(named == AudioManager.WEB_TRACKS, "the music folder matches the web track list")
	for k in ["cardboard", "paper", "rustle", "runner", "thud", "snip", "peg", "axle", "tab", "tick",
			"connect", "box_open", "box_close", "snip_fall", "set_down", "crinkle", "rip", "tear"]:
		check(AudioManager.sample(k) != null, "recorded sound for " + k)
	m._playlist.clear()   # the rest uses generated tones
	m._reshuffle()
	check(m._amb.playing and m._amb.stream is AudioStreamWAV, "procedural room tone plays")
	m.set_volume("music", 0.25)
	m.set_flag("shuffle", false)
	var m2 := AudioManager.new()
	m2.settings_path = path
	m2.load_settings()
	check(is_equal_approx(float(m2.settings["music"]), 0.25) and m2.settings["shuffle"] == false, "settings persist")
	check(is_equal_approx(AudioServer.get_bus_volume_db(AudioServer.get_bus_index("Music")), linear_to_db(0.25)), "music bus volume follows setting")
	m2.free()
	for old in [[0.85, 0.5], [0.3, 0.3]]:          # a save from before the quieter effects: untouched default lowered, own choice kept
		var f := FileAccess.open(path, FileAccess.WRITE)
		f.store_string(JSON.stringify({"master": 0.9, "music": 0.4, "sfx": old[0], "ui": 0.7}))
		f.close()
		var m3 := AudioManager.new()
		m3.settings_path = path
		m3.load_settings()
		check(is_equal_approx(float(m3.settings["sfx"]), old[1]) and is_equal_approx(float(m3.settings["ui"]), 0.5) and is_equal_approx(float(m3.settings["music"]), 0.4), "old save with effects at %.2f starts at %.2f" % old)
		m3.free()
	m.save_settings()
	for i in 4:
		m.add_stream_track("track %d" % i, _tone(220.0 + i * 55.0))
	m.set_shuffle(false)
	var seq := []
	for i in 6:
		m.next_track()
		seq.append(m.current_title)
	check(seq[0] == "track 0" and seq[3] == "track 3" and seq[4] == "track 0", "sequential playback wraps (%s)" % str(seq))
	m.set_shuffle(true)
	var rep := 0
	var last: String = m.current_title
	for i in 40:
		m.next_track()
		if m.current_title == last:
			rep += 1
		last = m.current_title
	check(rep == 0, "shuffle never repeats the same track back to back (%d repeats)" % rep)
	m.prev_track()
	check(m.is_playing(), "previous track plays")
	m.set_menu_open(true)
	check(m._paused, "menu ducks the music")
	m.set_menu_open(false)
	m.cue("shutter")
	check(m._cues["shutter"] != null, "shutter cue exists")
	var panel := AudioPanel.make(m)
	root.add_child(panel)
	panel.toggle()
	check(panel.visible and panel._sliders.size() == 4, "sound panel builds with 4 sliders")
	panel.toggle()
	DirAccess.remove_absolute(ProjectSettings.globalize_path(path))
	print("PASS" if ok else "FAILED")
	quit()
