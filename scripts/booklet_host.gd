class_name BookletHost
extends CanvasLayer
## The illustrated paper assembly booklet (res://booklet/<kit>/ : pages.zip, links.json, manifest.json) shown full screen over a
## cutting mat with its reader (res://booklet/reader.gd; pages turn by dragging them). It only reads: nothing here completes a step or
## changes the build. A kit whose booklet is missing, or does not match the kit as the game builds it (different part numbers or
## modules, a legacy save), keeps the classic booklet: `problem` says why.

signal closed
signal part_selected(id: String)
signal page_changed(number: int)

const ROOT := "res://booklet/"
const Reader := preload("res://booklet/reader.gd")

var reader: Control
var kit_id := ""
var meta: Dictionary = {}
var links: Dictionary = {}
var paths: Array = []
var problem := "not loaded"
var page := 1
var _mat: Control
var _toast: Label
var _toast_tween: Tween


func _ready() -> void:
	layer = 30
	visible = false


## Does this kit have a booklet folder at all?
static func shipped(id: String) -> bool:
	ModelView.KitPacks.need(ModelView.KitPacks.booklet(id))
	return FileAccess.file_exists(ROOT + id + "/pages.zip") and FileAccess.file_exists(ROOT + id + "/manifest.json") \
		and FileAccess.file_exists(ROOT + id + "/links.json")


## Reads the manifest and compares it with the kit as the game builds it. Returns "" when the booklet may be shown.
func setup(k: Kit, def: Dictionary) -> String:
	kit_id = String(def["id"])
	problem = _check(k, def)
	if problem != "":
		push_warning("Booklet for %s not used: %s" % [kit_id, problem])
	return problem


func usable() -> bool:
	return problem == ""


func _check(k: Kit, def: Dictionary) -> String:
	if kit_id.ends_with("_legacy") or bool(def.get("legacy_kit", false)):
		return "legacy kit"
	if not shipped(kit_id):
		return "no booklet shipped"
	var mf = JSON.parse_string(FileAccess.get_file_as_string(ROOT + kit_id + "/manifest.json"))
	var lk = JSON.parse_string(FileAccess.get_file_as_string(ROOT + kit_id + "/links.json"))
	if not (mf is Dictionary) or not (lk is Dictionary):
		return "unreadable manifest"
	meta = mf
	links = lk
	var ids: Dictionary = meta.get("ids", {})
	var numbers: Dictionary = def.get("numbers", {})
	if k.parts.size() != ids.size() or int(meta.get("parts", -1)) != ids.size():
		return "part count differs"
	for name in k.parts:
		if String(ids.get(name, "")) != String(numbers.get(name, "?")):
			return "part number of %s differs" % name
	var steps := k.steps()
	var mods: Array = meta.get("modules", [])
	if mods.size() != steps.size():
		return "module count differs"
	for i in steps.size():
		var want: Array = []
		for p in (steps[i] as Kit.Mod).part_names:
			want.append(String(numbers[p]))
		want.sort()
		var have: Array = (mods[i] as Dictionary)["parts"].duplicate()
		have.sort()
		if want != have:
			return "module %d holds other parts" % (i + 1)
	var n := int(meta.get("pages", 0))
	paths = []
	for i in range(1, n + 1):
		paths.append(ROOT + kit_id + "/%02d.webp" % i)
	var z := ZIPReader.new()
	if n < 4 or z.open(ROOT + kit_id + "/pages.zip") != OK:
		return "page archive unreadable"
	var ok := z.get_files().size() == n
	z.close()
	return "" if ok else "page count differs"


## The printed front cover (page 1), for the booklet lying on the bench.
func cover() -> Texture2D:
	if not usable():
		return null
	var z := ZIPReader.new()
	if z.open(ROOT + kit_id + "/pages.zip") != OK:
		return null
	var data := z.read_file("01.webp")
	z.close()
	var img := Image.new()
	if img.load_webp_from_buffer(data) != OK:
		return null
	img.generate_mipmaps()
	return ImageTexture.create_from_image(img)


func is_open() -> bool:
	return visible


## Printed page of a build step: the manifest's own page numbers, by order (the booklet's "Chassis" is the game's "Body").
func page_of_step(step: int) -> int:
	var mods: Array = meta.get("modules", [])
	if step < 0 or step >= mods.size():
		return clampi(int(meta.get("pages", 2)) - 2, 1, 9999)       # all built: the final inspection spread
	return int((mods[step] as Dictionary)["page"])


func open_book(at_page: int) -> void:
	if not usable():
		return
	_ensure_ui()
	visible = true
	_mat.visible = true
	reader.open_book(paths, links, at_page)
	if OS.is_stdout_verbose():
		print("[booklet] %s open at page %d of %d, texture %s" % [kit_id, reader.page, paths.size(), reader.pages[0].texture != null])


func close_book() -> void:
	if not visible:
		return
	visible = false
	reader.hide()
	closed.emit()


func _ensure_ui() -> void:
	if reader != null:
		return
	_mat = Control.new()
	_mat.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_mat.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_mat.draw.connect(_draw_mat)
	_mat.resized.connect(_mat.queue_redraw)
	add_child(_mat)
	reader = Reader.new()
	add_child(reader)
	reader.closed.connect(func():
		visible = false
		closed.emit())
	reader.part_selected.connect(func(id): part_selected.emit(id))
	reader.page_changed.connect(func(n):
		page = n
		page_changed.emit(n))
	_toast = Label.new()
	_toast.add_theme_font_override("font", preload("res://assets/ui/fonts/Rajdhani-Bold.ttf"))
	_toast.add_theme_font_size_override("font_size", 22)
	_toast.add_theme_color_override("font_color", Color("fff9e9"))
	var pill := StyleBoxFlat.new()
	pill.bg_color = Color("1b2c3e")
	pill.set_corner_radius_all(8)
	pill.content_margin_left = 16
	pill.content_margin_right = 16
	pill.content_margin_top = 4
	pill.content_margin_bottom = 4
	_toast.add_theme_stylebox_override("normal", pill)
	_toast.anchor_left = 0.5
	_toast.anchor_right = 0.5
	_toast.anchor_top = 1.0
	_toast.anchor_bottom = 1.0
	_toast.grow_horizontal = Control.GROW_DIRECTION_BOTH
	_toast.grow_vertical = Control.GROW_DIRECTION_BEGIN
	_toast.offset_top = -64
	_toast.offset_bottom = -64
	_toast.modulate.a = 0.0
	_toast.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_toast)


func _draw_mat() -> void:
	var s := _mat.size
	_mat.draw_rect(Rect2(Vector2.ZERO, s), Color("27584a"))
	for i in range(0, int(s.x), 18):
		_mat.draw_line(Vector2(i, 0), Vector2(i, s.y), Color(1, 1, .88, .32 if i % 90 == 0 else .095))
	for i in range(0, int(s.y), 18):
		_mat.draw_line(Vector2(0, i), Vector2(s.x, i), Color(1, 1, .88, .32 if i % 90 == 0 else .095))


## A line of text at the top of the screen for a few seconds (where a clicked part is).
func say(text: String) -> void:
	if _toast == null:
		return
	_toast.text = text
	if _toast_tween != null:
		_toast_tween.kill()
	_toast.modulate.a = 1.0
	_toast_tween = create_tween()
	_toast_tween.tween_interval(3.0)
	_toast_tween.tween_property(_toast, "modulate:a", 0.0, 0.5)
