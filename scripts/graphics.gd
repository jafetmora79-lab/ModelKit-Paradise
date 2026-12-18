class_name Graphics
extends RefCounted
## Graphics presets shared by the web and desktop builds. The browser build never gets the heavy options (no resolution,
## fullscreen, vsync or frame limit controls there, and its presets stop at 2x MSAA), the desktop build gets all of them.

const PATH := "user://graphics.json"
const NAMES := ["Low", "Medium", "High", "Ultra"]
## scale = render scale, msaa = 0/2/4/8 (samples), atlas = shadow map size, fps = frame limit (0 = none)
const PRESETS := {
	"Low": {"scale": 0.75, "msaa": 0, "atlas": 1024, "fps": 60},
	"Medium": {"scale": 1.0, "msaa": 0, "atlas": 2048, "fps": 0},
	"High": {"scale": 1.0, "msaa": 2, "atlas": 4096, "fps": 0},
	"Ultra": {"scale": 1.0, "msaa": 4, "atlas": 8192, "fps": 0},
}

static var s := {}


static func defaults() -> Dictionary:
	var web := OS.has_feature("web")
	var d: Dictionary = (PRESETS["Medium"] if web else PRESETS["High"]).duplicate()
	d["preset"] = "Medium" if web else "High"
	d["vsync"] = true
	d["fullscreen"] = false
	d["overlay"] = false
	d["assist"] = "Standard"
	return d


static func load_settings() -> void:
	s = defaults()
	if FileAccess.file_exists(PATH):
		var j = JSON.parse_string(FileAccess.get_file_as_string(PATH))
		if j is Dictionary:
			for k in j:
				s[k] = j[k]


static func save() -> void:
	var f := FileAccess.open(PATH, FileAccess.WRITE)
	if f != null:
		f.store_string(JSON.stringify(s))


static func preset(name: String) -> void:
	if not PRESETS.has(name):
		return
	for k in PRESETS[name]:
		s[k] = PRESETS[name][k]
	s["preset"] = name
	if OS.has_feature("web"):
		s["msaa"] = mini(int(s["msaa"]), 2)
		s["fps"] = 0


static func apply(vp: Viewport) -> void:
	if s.is_empty():
		load_settings()
	vp.scaling_3d_scale = clampf(float(s["scale"]), 0.5, 1.0)
	vp.msaa_3d = {0: Viewport.MSAA_DISABLED, 2: Viewport.MSAA_2X, 4: Viewport.MSAA_4X, 8: Viewport.MSAA_8X}.get(int(s["msaa"]), Viewport.MSAA_DISABLED)
	vp.positional_shadow_atlas_size = int(s["atlas"])
	if OS.has_feature("web"):
		return
	Engine.max_fps = int(s["fps"])
	DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_ENABLED if bool(s["vsync"]) else DisplayServer.VSYNC_DISABLED)
	var full := bool(s["fullscreen"])
	var is_full := DisplayServer.window_get_mode() == DisplayServer.WINDOW_MODE_FULLSCREEN
	if full != is_full:
		DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_FULLSCREEN if full else DisplayServer.WINDOW_MODE_WINDOWED)
