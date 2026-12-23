class_name WbSounds
extends Node
## Small procedural handling sounds with a little random pitch, shared by the whole workbench.

var _players: Array[AudioStreamPlayer] = []
var _next := 0
var _bank: Dictionary = {}


func _ready() -> void:
	AudioManager.get_or_create(get_tree())
	for i in 6:
		var p := AudioStreamPlayer.new()
		p.bus = "SFX"
		add_child(p)
		_players.append(p)
	# [seconds, noise level, noise decay, tone Hz, tone level, tone decay, second click at]
	var spec := {
		"cardboard": [0.22, 0.45, 0.05, 130.0, 0.6, 0.05, 0.0],
		"box_open": [0.22, 0.45, 0.05, 130.0, 0.6, 0.05, 0.0],
		"box_close": [0.22, 0.45, 0.05, 130.0, 0.6, 0.05, 0.0],
		"paper": [0.28, 0.35, 0.10, 0.0, 0.0, 0.01, 0.11],
		"runner": [0.14, 0.35, 0.008, 640.0, 0.4, 0.035, 0.035],
		"snip": [0.12, 0.9, 0.006, 2300.0, 0.35, 0.012, 0.028],
		"snip_fall": [0.12, 0.9, 0.006, 2300.0, 0.35, 0.012, 0.028],
		"jaw": [0.07, 0.25, 0.004, 1500.0, 0.2, 0.01, 0.0],
		"tick": [0.07, 0.3, 0.004, 1750.0, 0.45, 0.012, 0.0],
		"set_down": [0.16, 0.4, 0.012, 190.0, 0.7, 0.04, 0.0],
		"thud": [0.16, 0.4, 0.012, 190.0, 0.7, 0.04, 0.0],
		"peg": [0.14, 0.5, 0.004, 320.0, 0.7, 0.03, 0.0],
		"connect": [0.14, 0.5, 0.004, 320.0, 0.7, 0.03, 0.0],
		"axle": [0.22, 0.4, 0.004, 720.0, 0.4, 0.028, 0.09],
		"sand": [0.2, 0.3, 0.07, 0.0, 0.0, 0.01, 0.0],
		"cash": [0.22, 0.0, 0.01, 1760.0, 0.32, 0.07, 0.07],
		"tab": [0.09, 0.45, 0.003, 1900.0, 0.5, 0.012, 0.03],
	}
	var seed_ := 5
	for key in spec:
		seed_ += 7
		_bank[key] = _make(spec[key], seed_)


## A short rising chord for a finished model.
func fanfare() -> void:
	var i := 0
	for hz in [523.0, 659.0, 784.0, 1046.0]:
		var w := _make([0.7, 0.0, 0.01, hz, 0.45, 0.22, 0.0], 3)
		var p := AudioStreamPlayer.new()
		p.stream = w
		p.bus = "SFX"
		p.volume_db = -8.0
		add_child(p)
		p.finished.connect(p.queue_free)
		get_tree().create_timer(0.11 * i).timeout.connect(func(): AudioManager.play(p))
		i += 1


## The built-in synthesized sound, never a recording (the stream's cash sound).
func play_synth(key: String, volume_db := -2.0, pitch := 1.0) -> void:
	if not _bank.has(key):
		return
	var p := _players[_next]
	_next = (_next + 1) % _players.size()
	p.stream = _bank[key]
	p.volume_db = volume_db
	p.pitch_scale = pitch * randf_range(0.97, 1.03)
	AudioManager.play(p)


func play(key: String, volume_db := -4.0, pitch := 1.0) -> void:
	if not _bank.has(key):
		return
	var p := _players[_next]
	_next = (_next + 1) % _players.size()
	var rec := AudioManager.sample(key)
	p.stream = rec if rec != null else _bank[key]
	p.volume_db = volume_db
	p.pitch_scale = pitch * randf_range(0.9, 1.1)
	AudioManager.play(p)


func _make(s: Array, seed_: int) -> AudioStreamWAV:
	var rate := 22050
	var n := int(rate * float(s[0]))
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_
	var data := PackedByteArray()
	data.resize(n * 2)
	for i in n:
		var t := float(i) / rate
		var v := 0.0
		var starts: Array = [0.0] if float(s[6]) == 0.0 else [0.0, float(s[6])]
		for at in starts:
			var u: float = t - float(at)
			if u < 0.0:
				continue
			v += rng.randf_range(-1.0, 1.0) * float(s[1]) * exp(-u / float(s[2]))
			v += sin(TAU * float(s[3]) * u) * float(s[4]) * exp(-u / float(s[5]))
		data.encode_s16(i * 2, int(clampf(v * 0.8, -1.0, 1.0) * 30000.0))
	var w := AudioStreamWAV.new()
	w.format = AudioStreamWAV.FORMAT_16_BITS
	w.mix_rate = rate
	w.data = data
	return w
