class_name AudioManager
extends Node
## Music, ambience and sound-effect mixing for the whole game. One persistent node (AudioManager.get_or_create) so music
## keeps playing across kit changes.
## - Buses Music / Ambience / SFX (children of Master) are created at run time; volumes are linear 0..1 and saved to user://audio.json.
## - Music: every audio file in res://assets/audio/music/ (ogg, mp3, wav) joins the playlist; sequential or shuffled (never the same track
##   twice in a row), cross-faded. With no files the manager stays silent and `tracks()` is empty (see docs/AUDIO.md for the track list).
##   On the web the browser plays these files itself (an <audio> element): Godot mixes on the drawing thread there (no
##   threads), so music played by the engine stutters. The files are copied next to index.html by the Pages workflow and
##   left out of the pck, so WEB_TRACKS must name them.
## - Ambience: res://assets/audio/ambience/* if present, otherwise a soft procedural room tone.
##   All other sounds go to the browser too (scripts/web_audio.gd): start them with AudioManager.play(player), never player.play().
## - Effects: WbSounds, the box, connectors and the shutter cue all play on the SFX bus.

signal track_changed(title: String)

const SETTINGS_PATH := "user://audio.json"
const MUSIC_DIR := "res://assets/audio/music"
const AMBIENCE_DIR := "res://assets/audio/ambience"
const FADE := 2.5                     # seconds of cross-fade between tracks
const BUSES := ["Music", "Ambience", "SFX", "UI"]       # SFX = interaction sounds (handling, cutting, snaps); UI = computer and menu sounds
const AUDIO_EXT := ["ogg", "mp3", "wav"]
const WEB_TRACKS := ["Glue_Drying", "Late_Night_Build", "Sprue_Bounce", "Sunny_Sprue"]
const WEB_PLAYER := """window.mkMusic = window.mkMusic || (function () {
  var a = new Audio(), m = {a: a, want: false};
  m.go = function () { if (m.want) a.play().catch(function () {}); };
  ['pointerdown', 'keydown', 'touchend'].forEach(function (e) { window.addEventListener(e, function () { if (a.paused) m.go(); }, true); });
  return m;
})();"""
const WebAudio = preload("res://scripts/web_audio.gd")
static var _web := OS.has_feature("web")
var _web_wait := 0.0

var settings := {"master": 0.9, "music": 0.55, "ambience": 0.5, "sfx": 0.5, "ui": 0.5, "music_on": true, "shuffle": true, "mix": 2.0}
const OLD_MIX := {"sfx": 0.85, "ui": 0.7}          # the defaults before "mix" 2: effects were louder than the music
var _playlist: Array[String] = []
var _order: Array[int] = []
var _pos := -1
var _cur: AudioStreamPlayer
var _next: AudioStreamPlayer
var _amb: AudioStreamPlayer
var _rain: AudioStreamPlayer
var _rain_on := false
var _fade_tw: Tween
var _paused := false
var _cues := {}
var current_title := ""
var settings_path := SETTINGS_PATH


static var _inst: AudioManager


static func get_or_create(tree: SceneTree) -> AudioManager:
	if is_instance_valid(_inst):
		return _inst
	var m := tree.root.get_node_or_null("AudioManager") as AudioManager
	if m == null:
		m = AudioManager.new()
		m.name = "AudioManager"
		m.load_settings()                       # callers may read the settings before the node is in the tree
		tree.root.add_child.call_deferred(m)     # the root can be busy setting up children when a scene calls this from _ready
	_inst = m
	return m


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	_make_buses()
	load_settings()
	_apply_all()
	_cur = _new_player("Music")
	_next = _new_player("Music")
	_amb = _new_player("Ambience")
	set_rain.call_deferred(_rain_on)
	if _web:
		JavaScriptBridge.eval(WEB_PLAYER, true)
	scan_music()
	_start_ambience()
	if _web:
		_warm_up()
	if bool(settings["music_on"]) and not _playlist.is_empty():
		next_track()


# ------------------------------------------------------------------ playing (every sound but the music)

## Use these instead of player.play() / stop() / playing: on the web the browser plays the sound, not the engine.
static func play(p: Node) -> void:
	if _web:
		WebAudio.play(p)
	else:
		p.play()


static func stop(p: Node) -> void:
	if _web:
		WebAudio.stop(p)
	else:
		p.stop()


static func playing(p: Node) -> bool:
	return WebAudio.playing(p) if _web else p.playing


## Web: hand the recorded effects to the browser one at a time, so the first use of a sound costs nothing.
func _warm_up() -> void:
	for f in ResourceLoader.list_directory("res://assets/audio/sfx"):
		if f.get_extension() == "ogg":
			var r := sample(f.get_basename().rsplit("_", true, 1)[0]) as AudioStreamRandomizer
			if r != null:
				for i in r.streams_count:
					if not r.get_stream(i).has_meta("web_id"):
						WebAudio.ready(r.get_stream(i))
						await get_tree().create_timer(0.1).timeout


# ------------------------------------------------------------------ buses and settings

func _make_buses() -> void:
	for b in BUSES:
		if AudioServer.get_bus_index(b) == -1:
			AudioServer.add_bus()
			var i := AudioServer.bus_count - 1
			AudioServer.set_bus_name(i, b)
			AudioServer.set_bus_send(i, "Master")


func _new_player(bus: String) -> AudioStreamPlayer:
	var p := AudioStreamPlayer.new()
	p.bus = bus
	p.process_mode = Node.PROCESS_MODE_ALWAYS
	add_child(p)
	return p


func set_volume(key: String, v: float) -> void:
	settings[key] = clampf(v, 0.0, 1.0)
	_apply_all()
	_web_volume()
	save_settings()


func set_flag(key: String, v: bool) -> void:
	settings[key] = v
	if key == "music_on" and _web and _current_path.begins_with(MUSIC_DIR):
		JavaScriptBridge.eval("window.mkMusic.want = %s; window.mkMusic.want ? window.mkMusic.go() : window.mkMusic.a.pause();" % str(v), true)
	elif key == "music_on":
		if v:
			if _cur != null and not _cur.playing and not _playlist.is_empty():
				next_track()
			elif _cur != null:
				_fade(_cur, 1.0, 0.8)
		elif _cur != null:
			_fade(_cur, 0.0, 0.8)
	save_settings()


func _apply_all() -> void:
	_bus_vol("Master", float(settings["master"]))
	_bus_vol("Music", float(settings["music"]))
	_bus_vol("Ambience", float(settings["ambience"]))
	_bus_vol("SFX", float(settings["sfx"]))
	_bus_vol("UI", float(settings["ui"]))


func _bus_vol(bus: String, lin: float) -> void:
	var i := AudioServer.get_bus_index(bus)
	if i >= 0:
		AudioServer.set_bus_volume_db(i, linear_to_db(maxf(lin, 0.0001)))
		AudioServer.set_bus_mute(i, lin <= 0.001)
	if _web:
		WebAudio.bus_volume(bus, lin if lin > 0.001 else 0.0)


func save_settings() -> void:
	var f := FileAccess.open(settings_path, FileAccess.WRITE)
	if f != null:
		f.store_string(JSON.stringify(settings))


func load_settings() -> void:
	if not FileAccess.file_exists(settings_path):
		return
	var d = JSON.parse_string(FileAccess.get_file_as_string(settings_path))
	if d is Dictionary:
		for k in settings:
			if d.has(k) and typeof(d[k]) == typeof(settings[k]):
				settings[k] = d[k]
		if not d.has("mix"):                       # saved with the old defaults: lower the ones the player never changed
			for k in OLD_MIX:
				if is_equal_approx(float(d.get(k, OLD_MIX[k])), float(OLD_MIX[k])):
					settings[k] = 0.5


# ------------------------------------------------------------------ music

## Files in the music folder. Exported builds list "x.ogg.import" or "x.ogg.remap": the suffix is stripped.
func scan_music() -> void:
	_playlist.clear()
	if _web:
		for n in WEB_TRACKS:
			_playlist.append(MUSIC_DIR + "/" + n + ".mp3")
		_reshuffle()
		return
	var d := DirAccess.open(MUSIC_DIR)
	if d != null:
		var names := d.get_files()
		names.sort()
		for n in names:
			var f: String = n.trim_suffix(".import").trim_suffix(".remap")
			if f.get_extension().to_lower() in AUDIO_EXT and not _playlist.has(MUSIC_DIR + "/" + f):
				_playlist.append(MUSIC_DIR + "/" + f)
	_reshuffle()


func tracks() -> Array[String]:
	return _playlist


## For tests and future downloadable packs: add a track that is already a stream.
var _extra: Dictionary = {}


func add_stream_track(title: String, s: AudioStream) -> void:
	_extra["mem://" + title] = s
	_playlist.append("mem://" + title)
	_reshuffle()


func _reshuffle() -> void:
	_order.clear()
	for i in _playlist.size():
		_order.append(i)
	if bool(settings["shuffle"]) and _order.size() > 1:
		var last := _order[_pos] if _pos >= 0 and _pos < _order.size() else -1
		_order.shuffle()
		if _order[0] == _order_track_at(_pos) and last != -1:     # never repeat the track that just ended
			var t: int = _order[0]
			_order[0] = _order[_order.size() - 1]
			_order[_order.size() - 1] = t
	_pos = -1


func _order_track_at(p: int) -> int:
	return _order[p] if p >= 0 and p < _order.size() else -1


func set_shuffle(on: bool) -> void:
	var playing := current_title
	settings["shuffle"] = on
	var cur_idx := _playlist.find(_current_path)
	_reshuffle()
	if cur_idx >= 0:
		_pos = _order.find(cur_idx)
	save_settings()


var _current_path := ""


func next_track() -> void:
	if _playlist.is_empty():
		return
	var before := _current_path
	_pos += 1
	if _pos >= _order.size():
		_reshuffle()
		_pos = 0
		if _order.size() > 1 and _playlist[_order[0]] == before:     # a fresh shuffle must not start with the track that just ended
			var t: int = _order[0]
			_order[0] = _order[1]
			_order[1] = t
	_play_path(_playlist[_order[_pos]])


func prev_track() -> void:
	if _playlist.is_empty():
		return
	_pos = (_pos - 1 + _order.size()) % _order.size()
	_play_path(_playlist[_order[_pos]])


func _load_stream(path: String) -> AudioStream:
	if _extra.has(path):
		return _extra[path]
	var s = load(path)
	return s as AudioStream


func _play_path(path: String) -> void:
	if _web and path.begins_with(MUSIC_DIR):
		_current_path = path
		current_title = path.get_file().get_basename().replace("_", " ")
		_web_volume()
		JavaScriptBridge.eval("window.mkMusic.a.src = 'music/%s'; window.mkMusic.want = true; window.mkMusic.go();" % path.get_file(), true)
		track_changed.emit(current_title)
		return
	var s := _load_stream(path)
	if s == null:
		return
	if s is AudioStreamOggVorbis or s is AudioStreamMP3:
		(s as Object).set("loop", false)
	# cross-fade: the old player fades out while the new one fades in
	var old := _cur
	_cur = _next
	_next = old
	_cur.stream = s
	_cur.volume_db = -60.0
	_cur.play()
	_current_path = path
	current_title = path.get_file().get_basename().replace("_", " ") if not path.begins_with("mem://") else path.substr(6)
	if not _cur.finished.is_connected(_on_finished):
		_cur.finished.connect(_on_finished)
	if _next.finished.is_connected(_on_finished):
		_next.finished.disconnect(_on_finished)
	if _fade_tw != null:
		_fade_tw.kill()
	_fade_tw = create_tween().set_parallel(true)
	_fade_tw.tween_property(_cur, "volume_db", 0.0 if not _paused else -12.0, FADE)
	if _next.playing:
		_fade_tw.tween_property(_next, "volume_db", -60.0, FADE)
		_fade_tw.chain().tween_callback(_next.stop)
	track_changed.emit(current_title)


func _web_volume() -> void:
	if _web:
		var v := float(settings["master"]) * float(settings["music"]) * (0.25 if _paused else 1.0)
		JavaScriptBridge.eval("window.mkMusic && (window.mkMusic.a.volume = %f);" % clampf(v, 0.0, 1.0), true)


func _process(delta: float) -> void:
	if not _web:
		return
	_web_wait -= delta
	if _web_wait <= 0.0:
		_web_wait = 0.5
		if bool(settings["music_on"]) and bool(JavaScriptBridge.eval("!!(window.mkMusic && window.mkMusic.a.ended)", true)):
			next_track()


func _on_finished() -> void:
	if bool(settings["music_on"]):
		next_track()


func _fade(p: AudioStreamPlayer, target_lin: float, t: float) -> void:
	var tw := create_tween()
	tw.tween_property(p, "volume_db", linear_to_db(maxf(target_lin, 0.0001)), t)


## Pause menu integration: music and ambience duck (softer, not stopped) while a menu is open.
func set_menu_open(open: bool) -> void:
	_paused = open
	_web_volume()
	if _cur != null and _cur.playing:
		_fade(_cur, 0.25 if open else 1.0, 0.4)


func is_playing() -> bool:
	return _cur != null and _cur.playing


# ------------------------------------------------------------------ ambience

func _start_ambience() -> void:
	var s: AudioStream = null
	var d := DirAccess.open(AMBIENCE_DIR)
	if d != null:
		for n in d.get_files():
			var f: String = n.trim_suffix(".import").trim_suffix(".remap")
			if f.get_extension().to_lower() in AUDIO_EXT:
				var r = load(AMBIENCE_DIR + "/" + f)
				if r is AudioStream:
					s = r
					break
	if s == null:
		s = room_tone()
	_amb.stream = s
	_amb.volume_db = -24.0
	play(_amb)


## The recorded effects assets/audio/sfx/<key>_<n>.ogg as one stream that picks a take on every play,
## or null if there are none for this key.
static var _samples := {}


func _make_noise(secs: float, level: float, attack: float, release: float) -> AudioStreamWAV:
	var rate := 22050
	var n := int(rate * secs)
	var rng := RandomNumberGenerator.new()
	rng.seed = 77
	var data := PackedByteArray()
	data.resize(n * 2)
	var low := 0.0
	for i in n:
		var t := float(i) / rate
		var white := rng.randf_range(-1.0, 1.0)
		low = lerpf(low, white, 0.35)                 # the difference is the airy top end
		var env := minf(t / attack, 1.0) * minf((secs - t) / release, 1.0)
		data.encode_s16(i * 2, int(clampf((white - low) * level * env, -1.0, 1.0) * 30000.0))
	return _wav(data, rate)


## A few short knocks, each [start, pitch Hz, decay s, level], with `grain` parts noise: steps, clicks, a chair.
func _make_thuds(hits: Array, secs: float, grain: float) -> AudioStreamWAV:
	var rate := 22050
	var n := int(rate * secs)
	var rng := RandomNumberGenerator.new()
	rng.seed = 19
	var data := PackedByteArray()
	data.resize(n * 2)
	var low := 0.0
	for i in n:
		var t := float(i) / rate
		low = lerpf(low, rng.randf_range(-1.0, 1.0), 0.22)
		var v := 0.0
		for h in hits:
			var u: float = t - float(h[0])
			if u >= 0.0:
				v += (sin(TAU * float(h[1]) * u) * (1.0 - grain) + low * 2.0 * grain) * float(h[3]) * exp(-u / float(h[2]))
		data.encode_s16(i * 2, int(clampf(v, -1.0, 1.0) * 30000.0))
	return _wav(data, rate)


## A door swinging: soft moving air with a faint, uneven hinge tone.
func _make_creak(secs: float) -> AudioStreamWAV:
	var rate := 22050
	var n := int(rate * secs)
	var rng := RandomNumberGenerator.new()
	rng.seed = 23
	var data := PackedByteArray()
	data.resize(n * 2)
	var low := 0.0
	var phase := 0.0
	for i in n:
		var t := float(i) / rate
		low = lerpf(low, rng.randf_range(-1.0, 1.0), 0.08)
		var env := sin(PI * t / secs)
		phase += (190.0 + 60.0 * sin(t * 5.0) + 25.0 * sin(t * 17.0)) / rate
		var v := low * 0.35 * env + sin(TAU * phase) * 0.035 * env * env * (0.6 + 0.4 * sin(t * 31.0))
		data.encode_s16(i * 2, int(clampf(v, -1.0, 1.0) * 30000.0))
	return _wav(data, rate)


func _make_notes(notes: Array, gap: float, decay: float, level: float) -> AudioStreamWAV:
	var rate := 22050
	var n := int(rate * (gap * notes.size() + decay * 3.0))
	var data := PackedByteArray()
	data.resize(n * 2)
	for i in n:
		var t := float(i) / rate
		var v := 0.0
		for k in notes.size():
			var u: float = t - gap * k
			if u >= 0.0:
				v += sin(TAU * float(notes[k]) * u) * level * minf(u / 0.004, 1.0) * exp(-u / decay)
		data.encode_s16(i * 2, int(clampf(v, -1.0, 1.0) * 30000.0))
	return _wav(data, rate)


func _wav(data: PackedByteArray, rate: int) -> AudioStreamWAV:
	var w := AudioStreamWAV.new()
	w.format = AudioStreamWAV.FORMAT_16_BITS
	w.mix_rate = rate
	w.data = data
	return w


static func sample(key: String) -> AudioStream:
	if not _samples.has(key):
		var r := AudioStreamRandomizer.new()
		for i in range(1, 13):
			var path := "res://assets/audio/sfx/%s_%d.ogg" % [key, i]
			if ResourceLoader.exists(path):
				r.add_stream(-1, load(path))
		_samples[key] = r if r.streams_count > 0 else null
	return _samples[key]


## Rain on the window, on top of the room tone (the "Rain" room lighting). Follows the Ambience volume.
func set_rain(on: bool) -> void:
	_rain_on = on
	if not is_inside_tree():
		return                                   # _ready starts it
	if on and _rain == null:
		_rain = _new_player("Ambience")
		_rain.stream = rain_tone()
		_rain.volume_db = -17.0
	if _rain != null and on != playing(_rain):
		if on:
			play(_rain)
		else:
			stop(_rain)


## A 5 second seamless loop: a soft hiss with scattered drops tapping the pane; no files needed.
static func rain_tone() -> AudioStreamWAV:
	var rate := 16000
	var n := rate * 5
	var rng := RandomNumberGenerator.new()
	rng.seed = 23
	var vals := PackedFloat32Array()
	vals.resize(n)
	var low := 0.0
	var lower := 0.0
	for i in n:
		var white := rng.randf_range(-1.0, 1.0)
		low += (white - low) * 0.45
		lower += (white - lower) * 0.04
		vals[i] = (low - lower) * 0.55
	for d in 260:
		var at := rng.randi_range(0, n - 400)
		var f := rng.randf_range(900.0, 2600.0)
		var amp := rng.randf_range(0.08, 0.3)
		for i in 300:
			vals[at + i] += sin(TAU * f * i / rate) * amp * exp(-i / 45.0)
	var xf := rate / 2
	for i in xf:
		var k := float(i) / xf
		vals[n - xf + i] = vals[n - xf + i] * (1.0 - k) + vals[i] * k
	var data := PackedByteArray()
	data.resize(n * 2)
	for i in n:
		data.encode_s16(i * 2, int(clampf(vals[i], -1.0, 1.0) * 20000.0))
	var w := AudioStreamWAV.new()
	w.format = AudioStreamWAV.FORMAT_16_BITS
	w.mix_rate = rate
	w.data = data
	w.loop_mode = AudioStreamWAV.LOOP_FORWARD
	w.loop_begin = xf
	w.loop_end = n - 1
	return w


## A 6 second seamless loop of soft low room noise (brown noise with a slow swell); no files needed.
## A clean, calm room tone: three soft low sines (no noise at all), every one a whole number of cycles in the loop so it
## repeats without a click. The old tone was filtered random noise, which is what sounded like radio static.
static func room_tone() -> AudioStreamWAV:
	var rate := 22050
	var secs := 6
	var n := rate * secs
	var data := PackedByteArray()
	data.resize(n * 2)
	for i in n:
		var t := float(i) / rate
		var v := sin(TAU * 98.0 * t) * 0.5 + sin(TAU * 147.0 * t + 1.0) * 0.3 + sin(TAU * 196.0 * t + 2.0) * 0.2
		v *= 0.8 + 0.2 * sin(TAU * t / secs)                    # one slow swell per loop
		data.encode_s16(i * 2, int(clampf(v * 0.5, -1.0, 1.0) * 12000.0))
	var w := AudioStreamWAV.new()
	w.format = AudioStreamWAV.FORMAT_16_BITS
	w.mix_rate = rate
	w.data = data
	w.loop_mode = AudioStreamWAV.LOOP_FORWARD
	w.loop_begin = 0
	w.loop_end = n
	return w


# ------------------------------------------------------------------ one-shot cues

## Cues that are not part of WbSounds: "shutter" (camera, two clicks and a short whirr).
func cue(key: String, volume_db := -4.0, bus := "SFX") -> void:
	if not _cues.has(key):
		_cues[key] = _make_cue(key)
	if _cues[key] == null:
		return
	var p := AudioStreamPlayer.new()
	p.bus = bus
	p.stream = _cues[key]
	p.volume_db = volume_db + (0.0 if key == "test" else randf_range(-1.0, 1.0))
	p.pitch_scale = 1.0 if key == "test" else randf_range(0.96, 1.04)
	add_child(p)
	p.finished.connect(p.queue_free)
	play(p)


func _make_cue(key: String) -> AudioStreamWAV:
	if key == "test":
		return _make_chime()
	match key:
		"footstep": return _make_thuds([[0.0, 95.0, 0.035, 0.55], [0.012, 60.0, 0.05, 0.35]], 0.22, 0.10)
		"door_handle": return _make_thuds([[0.0, 1400.0, 0.006, 0.30], [0.09, 900.0, 0.012, 0.35], [0.16, 420.0, 0.03, 0.25]], 0.30, 0.25)
		"door_open": return _make_creak(1.35)
		"lamp_switch": return _make_thuds([[0.0, 2200.0, 0.004, 0.45], [0.035, 700.0, 0.012, 0.3]], 0.12, 0.35)
		"chair": return _make_thuds([[0.0, 130.0, 0.09, 0.3], [0.14, 210.0, 0.06, 0.18], [0.30, 85.0, 0.12, 0.35]], 0.7, 0.18)
		"title_accent": return _make_notes([392.0, 523.25, 659.25, 783.99], 0.16, 0.55, 0.16)
		"spray": return _make_noise(0.55, 0.22, 0.06, 0.16)                       # air brush: a soft hiss that opens and closes
		"achievement": return _make_notes([784.0, 988.0, 1319.0], 0.09, 0.22, 0.30)
		"notify": return _make_notes([880.0, 1175.0], 0.08, 0.10, 0.22)         # stream news
		"glass": return _make_notes([2093.0, 2637.0], 0.015, 0.09, 0.12)        # a model set down behind the cabinet glass
	if key != "shutter":
		return null
	var rate := 22050
	var n := int(rate * 0.32)
	var rng := RandomNumberGenerator.new()
	rng.seed = 41
	var data := PackedByteArray()
	data.resize(n * 2)
	for i in n:
		var t := float(i) / rate
		var v := 0.0
		for at in [0.0, 0.07]:                       # open and close of the shutter
			var u: float = t - at
			if u >= 0.0:
				v += rng.randf_range(-1.0, 1.0) * 0.5 * exp(-u / 0.006) + sin(TAU * 2600.0 * u) * 0.35 * exp(-u / 0.01)
		if t > 0.12:                                 # soft motor whirr
			v += sin(TAU * (420.0 - (t - 0.12) * 700.0) * t) * 0.12 * exp(-(t - 0.12) / 0.08)
		data.encode_s16(i * 2, int(clampf(v * 0.8, -1.0, 1.0) * 30000.0))
	var w := AudioStreamWAV.new()
	w.format = AudioStreamWAV.FORMAT_16_BITS
	w.mix_rate = rate
	w.data = data
	return w


## A clear two-note chime for the "Play test sound" button.
func _make_chime() -> AudioStreamWAV:
	var rate := 22050
	var n := int(rate * 0.7)
	var data := PackedByteArray()
	data.resize(n * 2)
	for i in n:
		var t := float(i) / rate
		var v := sin(TAU * 660.0 * t) * 0.5 * exp(-t / 0.18)
		if t > 0.18:
			v += sin(TAU * 880.0 * (t - 0.18)) * 0.5 * exp(-(t - 0.18) / 0.2)
		data.encode_s16(i * 2, int(clampf(v, -1.0, 1.0) * 26000.0))
	var w := AudioStreamWAV.new()
	w.format = AudioStreamWAV.FORMAT_16_BITS
	w.mix_rate = rate
	w.data = data
	return w


## One line for the sound panel: what the engine reports, so "no sound" can be diagnosed.
func status_text() -> String:
	return "Output: %s, %d Hz. Music files: %d. Ambience: %s" % [AudioServer.get_driver_name(), int(AudioServer.get_mix_rate()), _playlist.size(), "playing" if (_amb != null and playing(_amb)) else "off"]
