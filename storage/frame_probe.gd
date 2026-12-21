extends Node
# Attach temporarily under the game root. F8 is reserved by the editor.
var last := 0
var times := PackedFloat32Array()
func _process(_delta: float) -> void:
	var now := Time.get_ticks_usec()
	if last > 0:
		times.append((now-last)/1000.0)
	last = now
	if times.size() == 240:
		times.sort()
		print("Frame ms median %.2f  p95 %.2f  worst %.2f | calls %d" % [times[120],times[227],times[239],Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME)])
		times.clear()
