class_name Graphics
extends RefCounted
## Graphics presets shared by the web and desktop builds. The browser build never gets the heavy options (no resolution,
## fullscreen, vsync or frame limit controls there, and its presets stop at 2x MSAA), the desktop build gets all of them.
##
## Quality is one table per preset. Systems that depend on it (workbench contact shadows, the lamp, the photo studio, the cabinet)
## read `Graphics.s` and register a callable in `listeners`; `notify()` runs them after a change. Options a renderer cannot show
## (ambient occlusion and soft-penumbra shadows need Forward+/Mobile; the browser build runs Compatibility) are not offered.

const PATH := "user://graphics.json"
const NAMES := ["Low", "Medium", "High", "Ultra"]
## scale = render scale, msaa = 0/2/4/8 (samples), atlas = positional shadow map size, dir_atlas = directional shadow map size,
## filter = RenderingServer soft-shadow filter (0 hard .. 5 ultra), fps = frame limit (0 = none), casters = most shadow-casting
## studio lights, contact = contact shadow level (1 simple, 2 footprint + height, 3 stronger and wider), ao = screen-space AO,
## reflect = sky reflections for metals, cab_lights = most real (unshadowed) LED lights in the display cabinet,
## small_display = half-size textures on the models standing in the display cabinet, applied when the workshop loads,
## photo_hq = render scale of the captured photograph (1 = same as the preview), photo_msaa = MSAA used only for the capture
const PRESETS := {
	"Low": {"scale": 0.75, "msaa": 0, "atlas": 1024, "dir_atlas": 1024, "filter": 1, "fps": 60, "casters": 1, "contact": 1, "ao": false,
		"reflect": false, "cab_lights": 3, "photo_hq": 1.0, "photo_msaa": 2, "small_display": true},
	"Medium": {"scale": 1.0, "msaa": 0, "atlas": 2048, "dir_atlas": 2048, "filter": 2, "fps": 0, "casters": 2, "contact": 2, "ao": false,
		"reflect": false, "cab_lights": 6, "photo_hq": 1.5, "photo_msaa": 2, "small_display": false},
	"High": {"scale": 1.0, "msaa": 2, "atlas": 4096, "dir_atlas": 4096, "filter": 3, "fps": 0, "casters": 3, "contact": 2, "ao": true,
		"reflect": true, "cab_lights": 10, "photo_hq": 2.0, "photo_msaa": 4, "small_display": false},
	"Ultra": {"scale": 1.0, "msaa": 4, "atlas": 8192, "dir_atlas": 8192, "filter": 4, "fps": 0, "casters": 4, "contact": 3, "ao": true,
		"reflect": true, "cab_lights": 18, "photo_hq": 3.0, "photo_msaa": 8, "small_display": false},
}

static var s := {}
static var listeners: Array[Callable] = []


static func renderer() -> String:
	return RenderingServer.get_current_rendering_method()


static func is_web() -> bool:
	return OS.has_feature("web")


## Compatibility (the browser build, or a desktop run with --rendering-method gl_compatibility) has no SSAO and no soft penumbra.
static func has_forward() -> bool:
	return renderer() != "gl_compatibility"


## The presets this build offers: the browser stops at Medium (heavier ones need desktop hardware and options it does not have).
static func available() -> Array:
	return ["Low", "Medium"] if is_web() else NAMES.duplicate()


## What a preset really does on this renderer, as short lines for the settings panel (nothing is listed that has no effect here).
static func describe(name: String) -> Array:
	var p: Dictionary = PRESETS[name]
	var out := ["Shadow maps %d / %d" % [int(p["atlas"]), int(p["dir_atlas"])]]
	out.append("Studio shadow lights: %d" % effective_casters(p))
	out.append("Contact shadows: " + ["", "simple", "footprint + height", "wide + strong"][int(p["contact"])])
	if has_forward() and bool(p["ao"]) and not is_web():
		out.append("Ambient occlusion")
	if bool(p["reflect"]) and not is_web():
		out.append("Metal reflections")
	if int(p["msaa"]) > 0:
		out.append("%dx anti-aliasing" % int(p["msaa"]))
	if bool(p.get("small_display", false)):
		out.append("Smaller textures on displayed models (needs a reload)")
	out.append("Photo capture x%.1f, %dx AA" % [float(p["photo_hq"]), effective_photo_msaa(p)])
	return out


static func effective_casters(p: Dictionary) -> int:
	var n := int(p.get("casters", 2))
	if not has_forward() or is_web():
		n = mini(n, 2)                 # browser budget: two shadow maps in the studio
	return n


static func effective_photo_msaa(p: Dictionary) -> int:
	return mini(int(p.get("photo_msaa", 2)), 2) if is_web() else int(p.get("photo_msaa", 2))


static func defaults() -> Dictionary:
	var web := is_web()
	# Medium everywhere: measured on a weak dev GPU High costs about 4 ms more per frame in the bench scenes, so it is opt-in
	var d: Dictionary = PRESETS["Medium"].duplicate()
	d["preset"] = "Medium"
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
	if not available().has(String(s.get("preset", ""))):          # a desktop preset in a browser save: fall back to the browser default
		preset("Medium")
	else:                                                          # older saves lack the new keys: fill them from the preset
		var base: Dictionary = PRESETS[String(s["preset"])]
		for k in base:
			if not s.has(k):
				s[k] = base[k]
	_cap_weak_gpu()
	# Windowed Vulkan on the RX 550 missed refreshes even with ~9 ms of GPU work.
	# Migrate independently of weak_checked and respect subsequent VSync choices.
	if _rx550_windows() and not s.get("rx550_pacing_checked", false):
		s["rx550_pacing_checked"] = true
		s["vsync"] = false
		if s["preset"] == "Low" and s["fps"] == PRESETS["Low"]["fps"]:
			s["fps"] = 0
		save()


static func _rx550_windows() -> bool:
	if OS.get_name() != "Windows" or renderer() != "forward_plus":
		return false
	var adapter := RenderingServer.get_video_adapter_name().to_lower().replace(" ", "")
	return adapter.contains("rx550/550") or adapter.ends_with("rx550") or adapter.contains("rx550series")


## Entry-level cards (RX 5xx, integrated graphics ...) cannot hold Ultra or High: measured on an RX 550, Ultra is several times slower than
## Medium and the game feels frozen. Once, on the first start with this check, such a card is put back on Medium (the player can raise it again).
static func _cap_weak_gpu() -> void:
	if is_web() or bool(s.get("weak_checked", false)):
		return
	s["weak_checked"] = true
	var name := RenderingServer.get_video_adapter_name().to_lower()
	var weak := false
	for m in ["rx 5", "rx550", "rx 550", "rx560", "rx 460", "rx 470", "rx 480", "intel", "uhd", "vega", "gt 7", "gt 10", "gtx 9", "gtx 10", "mx1", "mx2"]:
		if name.contains(m):
			weak = true
	if weak and (s.get("preset", "") == "Ultra" or s.get("preset", "") == "High"):
		preset("Medium")
	save()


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
	# The 60 fps limiter also paced unevenly on this adapter. Manual limits still apply.
	if name == "Low" and _rx550_windows():
		s["fps"] = 0
	if is_web():
		s["msaa"] = mini(int(s["msaa"]), 2)
		s["fps"] = 0


static func apply(vp: Viewport) -> void:
	if s.is_empty():
		load_settings()
	vp.scaling_3d_scale = clampf(float(s["scale"]), 0.5, 1.0)
	vp.msaa_3d = {0: Viewport.MSAA_DISABLED, 2: Viewport.MSAA_2X, 4: Viewport.MSAA_4X, 8: Viewport.MSAA_8X}.get(int(s["msaa"]), Viewport.MSAA_DISABLED)
	vp.positional_shadow_atlas_size = int(s["atlas"])
	_shadow_filters(int(s["filter"]), int(s["dir_atlas"]))
	if not is_web():
		Engine.max_fps = int(s["fps"])
		DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_ENABLED if bool(s["vsync"]) else DisplayServer.VSYNC_DISABLED)
		var full := bool(s["fullscreen"])
		var is_full := DisplayServer.window_get_mode() == DisplayServer.WINDOW_MODE_FULLSCREEN
		if full != is_full:
			DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_FULLSCREEN if full else DisplayServer.WINDOW_MODE_WINDOWED)
	notify()


static func _shadow_filters(q: int, dir_atlas: int) -> void:
	q = clampi(q, 0, 5)
	RenderingServer.positional_soft_shadow_filter_set_quality(q as RenderingServer.ShadowQuality)
	RenderingServer.directional_soft_shadow_filter_set_quality(q as RenderingServer.ShadowQuality)
	RenderingServer.directional_shadow_atlas_set_size(dir_atlas, true)


## Change preset, apply it, save it, tell the systems that depend on it.
static func choose(name: String, vp: Viewport) -> void:
	preset(name)
	save()
	apply(vp)


static func notify() -> void:
	var alive: Array[Callable] = []
	for c in listeners:
		if c.is_valid():
			alive.append(c)
			c.call()
	listeners = alive


static func listen(c: Callable) -> void:
	if not listeners.has(c):
		listeners.append(c)


## Environment features: screen-space AO and sky reflections for metals (Forward+/Mobile and desktop only).
static func apply_env(env: Environment) -> void:
	if env == null or s.is_empty():
		return
	var ao := bool(s.get("ao", false)) and has_forward() and not is_web()
	env.ssao_enabled = ao
	if ao:
		env.ssao_radius = 1.6
		env.ssao_intensity = 1.1
		env.ssao_power = 1.4
		env.ssao_light_affect = 0.25
		env.ssao_ao_channel_affect = 0.4
	var refl := bool(s.get("reflect", false)) and not is_web()
	if refl:
		if env.sky == null:
			var sky := Sky.new()
			var pm := ProceduralSkyMaterial.new()
			pm.sky_top_color = Color(0.78, 0.82, 0.88)
			pm.sky_horizon_color = Color(0.88, 0.9, 0.93)
			pm.ground_horizon_color = Color(0.42, 0.45, 0.5)
			pm.ground_bottom_color = Color(0.12, 0.13, 0.15)
			pm.sun_angle_max = 0.0
			sky.sky_material = pm
			sky.radiance_size = Sky.RADIANCE_SIZE_128
			env.sky = sky
		env.reflected_light_source = Environment.REFLECTION_SOURCE_SKY
	else:
		env.reflected_light_source = Environment.REFLECTION_SOURCE_BG


## A spot light with the active preset's shadow settings (map blur, soft penumbra where the renderer has it, small bias so small
## pieces stay attached to their shadow).
static func tune_spot(sp: SpotLight3D, blur := 2.0, size := 0.0) -> void:
	sp.shadow_blur = blur * (1.0 + 0.3 * float(int(s.get("filter", 2)) - 2))
	sp.light_size = size if (has_forward() and not is_web() and int(s.get("filter", 2)) >= 3) else 0.0
	sp.shadow_bias = 0.03
	sp.shadow_normal_bias = 0.6
