class_name PerfOverlay
extends CanvasLayer
## Developer overlay (F3, or Settings): fps, frame time, physics time, draw calls, active bodies, memory. Off by default.

var _label: Label
var _t := 0.0


func _ready() -> void:
	layer = 100
	_label = Label.new()
	_label.position = Vector2(8, 40)
	_label.add_theme_font_size_override("font_size", 13)
	_label.add_theme_color_override("font_color", Color(0.7, 1.0, 0.8))
	_label.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.9))
	_label.add_theme_constant_override("outline_size", 4)
	_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_label)
	visible = bool(Graphics.s.get("overlay", false))


func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and not event.echo and event.keycode == KEY_F3:
		set_on(not visible)


func set_on(on: bool) -> void:
	visible = on
	Graphics.s["overlay"] = on
	Graphics.save()


func _process(dt: float) -> void:
	if not visible:
		return
	_t -= dt
	if _t > 0.0:
		return
	_t = 0.25
	_label.text = "%d fps  %.1f ms\nphysics %.1f ms  process %.1f ms\ndraws %d  objects %d\nactive bodies %d\nmemory %.0f MB" % [
		Engine.get_frames_per_second(), 1000.0 / maxf(Engine.get_frames_per_second(), 1.0),
		Performance.get_monitor(Performance.TIME_PHYSICS_PROCESS) * 1000.0, Performance.get_monitor(Performance.TIME_PROCESS) * 1000.0,
		Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME), Performance.get_monitor(Performance.RENDER_TOTAL_OBJECTS_IN_FRAME),
		Performance.get_monitor(Performance.PHYSICS_3D_ACTIVE_OBJECTS), Performance.get_monitor(Performance.MEMORY_STATIC) / 1048576.0]
