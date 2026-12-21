class_name Relaxed
extends RefCounted
## Relaxed Mode: an optional comfort setting, separate from Career and Sandbox. It only changes how forgiving and how quiet
## the game is; kit geometry, pegs and pieces are the same.

static var _on := -1


static func on() -> bool:
	if _on < 0:
		_on = 1 if bool(Prefs.get_value("relaxed", false)) else 0
	return _on == 1


static func set_on(v: bool) -> void:
	_on = 1 if v else 0
	Prefs.set_value("relaxed", v)


## The optional camera framing inside Relaxed Mode; it can be switched off on its own.
static func camera_help() -> bool:
	return on() and bool(Prefs.get_value("relaxed_camera", true))


static func quiet() -> bool:
	return on()


static func hide_stream() -> bool:
	return on() and bool(Prefs.get_value("relaxed_hide_stream", true))


## How much further a snap reaches.
static func snap_factor() -> float:
	return 1.6 if on() else 1.0
