extends Node3D

# Keep the actor under a uniformly scaled parent. Local +Z is forward.
const MODEL = preload("Tabby.glb")
const CLIPS = [&"Idle", &"Walk", &"Sit", &"Sleep", &"Pet", &"JumpBox", &"JumpTable"]
const STRIDE_SPEED := 0.66
var player: AnimationPlayer
var moving := false

func _ready() -> void:
	var model := MODEL.instantiate()
	add_child(model)
	player = model.find_child("*AnimationPlayer*", true, false) as AnimationPlayer
	if not player:
		push_error("Tabby needs its imported AnimationPlayer")
		return
	for key in CLIPS:
		if not player.has_animation(key):
			push_error("Missing cat clip " + key)
			return
		player.get_animation(key).loop_mode = Animation.LOOP_NONE if key in [&"Pet", &"JumpBox", &"JumpTable"] else Animation.LOOP_LINEAR
	player.animation_finished.connect(_finished)
	player.play(&"Idle")

func _finished(key: StringName) -> void:
	if jumping and key == jump_clip:
		global_position = destination
		jumping = false
		rest()
		landed.emit()
		return
	if key == &"Pet":
		rest()

func rest(pose: StringName = &"Idle") -> void:
	if jumping: return
	if pose not in [&"Idle", &"Sit", &"Sleep"]:
		return
	moving = false
	if player.current_animation != pose:
		player.play(pose, 0.32)

func pet() -> bool:
	if player.current_animation != &"Idle":
		return false
	player.play(&"Pet", 0.16)
	return true

# Pass actual horizontal speed after movement, in world units per second.
func travel(speed: float) -> void:
	if jumping: return
	if speed <= 0.0001:
		if moving:
			rest()
		return
	var rate := speed / maxf(STRIDE_SPEED * global_basis.z.length(), 0.0001)
	if not moving:
		player.play(&"Walk", 0.18, rate)
		moving = true
	else:
		player.play(&"Walk", -1, rate)

signal landed
var jumping := false
var jump_clip: StringName
var departure: Vector3
var destination: Vector3
var lift: float

# Call only with a clear route and landing pad. Local +Z faces the target.
func jump_to(target: Vector3, table: bool) -> bool:
	if jumping or player.current_animation != &"Idle":
		return false
	var unit := global_basis.z.length()
	var delta_pos := target - global_position
	var rise := delta_pos.y / unit
	delta_pos.y = 0
	var gap := delta_pos.length() / unit
	if table:
		if absf(rise - 1.9) > 0.18 or absf(gap - 1.95) > 0.15: return false
	else:
		if absf(rise) > 0.10 or absf(gap - 1.71) > 0.09: return false
	departure = global_position
	destination = target
	look_at(departure + delta_pos, Vector3.UP, true)
	lift = unit * (0.98 if table else 0.81)
	jump_clip = &"JumpTable" if table else &"JumpBox"
	jumping = true
	player.play(jump_clip, 0.10)
	return true

func _process(_delta: float) -> void:
	if jumping:
		var span := 20.0 if jump_clip == &"JumpTable" else 15.0
		var u := clampf((player.current_animation_position * 30.0 - 12.0) / span, 0.0, 1.0)
		global_position = departure.lerp(destination, u) + Vector3.UP * lift * 4.0 * u * (1.0-u)

var voice: AudioStreamPlayer3D
func vocalize(purring: bool) -> void:
	if not is_instance_valid(voice):
		voice = AudioStreamPlayer3D.new()
		add_child(voice)
	if AudioManager.playing(voice): return
	voice.stream = preload("purr.wav") if purring else preload("meow.wav")
	voice.volume_db = -9.0 if purring else -12.0
	AudioManager.play(voice)
