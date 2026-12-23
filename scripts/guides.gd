class_name Guides
extends CanvasLayer
## The tutorial: a small card that says what to do next and a ring round the thing to use. It only watches the game and
## never blocks it. Four guides, each shown once per saved game:
##   first   the first build of a new game (task steps, ticked off from the game's own state)
##   paint   the first visit to the painting station with modules to paint      (booth: with a finished model)
##   photo   the first visit to the photo booth with a model in the tent
##   pc      information cards on the first use of the computer
## Switched on by the title screen (tree meta "guides"), so scene tests that build the game directly never see it.

const FILE := "guides.json"
const WIDTH := 320.0

var main: Node3D
var _state := {}                 # {"first": bool, "done": {"guide.step": true}, "seen": {guide: true}}
var _loaded_for := ""
var _guide := ""                 # the guide on screen
var _step := {}
var _base := {}                  # what the view looked like when the current step appeared
var _booklet_was_open := false
var _card: PanelContainer
var _title: Label
var _text: Label
var _count: Label
var _next: Button
var _skip: Button
var _skip_all: Button
var _ring: Control
var _ring_rect := Rect2()
var _t := 0.0
var _held := false


static func make(m: Node3D) -> Guides:
	var g := Guides.new()
	g.name = "Guides"
	g.main = m
	g.layer = 15                                   # above the game's HUD, below the pause menu
	return g


## A new game starts with every guide still to come.
static func begin_new_game() -> void:
	SafeSave.write(Profile.path(FILE), {"first": true, "done": {}, "seen": {}})


func _ready() -> void:
	_build()


## Pause menu: show all guides again; the first-build steps tick off whatever is already done.
func replay() -> void:
	_state = {"first": true, "done": {}, "seen": {}}
	_loaded_for = Profile.path(FILE)
	_booklet_was_open = false
	_step = {}
	_save()


## Off while a photograph is being taken.
func hold(on: bool) -> void:
	_held = on
	if on:
		visible = false


func over_card(pos: Vector2) -> bool:
	return visible and _card.visible and _card.get_global_rect().has_point(pos)


func _load() -> void:
	if _loaded_for == Profile.path(FILE):
		return
	_loaded_for = Profile.path(FILE)
	_state = SafeSave.read(_loaded_for)
	for k in ["done", "seen"]:
		if not _state.has(k):
			_state[k] = {}
	_step = {}


func _save() -> void:
	SafeSave.write(_loaded_for, _state)


# ------------------------------------------------------------------ which guide, which step

func _process(dt: float) -> void:
	_t += dt
	var hub: StationHub = main.get("hub")
	var wf: Workbench = main.get("wf")
	if _held or not get_tree().root.has_meta("guides") or hub == null or wf == null or wf.kit == null or FrameBudget.loading \
			or main.get_node_or_null("CinematicIntro") != null or main.get_node_or_null("AdoptCat") != null \
			or is_instance_valid(main.receipt_layer):
		visible = false
		return
	_load()
	if wf.booklet != null and wf.booklet.is_open() or wf.manual != null and wf.manual.visible and not wf._view_before.is_empty():
		_booklet_was_open = true
	var pick := _pick(hub, wf)
	var steps: Array = pick[1]
	_guide = pick[0]
	if _step.get("fresh", false) and hub.is_flying():
		_base = _snapshot(hub)                     # the camera flying to a station is not the player moving it
	var current := {}
	var index := 0
	for i in steps.size():
		var s: Dictionary = steps[i]
		var key := "%s.%s" % [_guide, s["id"]]
		if _state["done"].has(key):
			continue
		if s.has("done") and _step.get("key", "") == key and (s["done"] as Callable).call():
			_state["done"][key] = true
			_save()
			continue
		if s.has("done") and _step.get("key", "") != key and not s.get("fresh", false) and (s["done"] as Callable).call():
			_state["done"][key] = true              # already true when we got here: nothing to teach
			_save()
			continue
		current = s
		index = i
		break
	if current.is_empty():
		if not steps.is_empty() and _guide != "note":
			_finish_guide()
		visible = false
		_step = {}
		return
	var key := "%s.%s" % [_guide, current["id"]]
	if _step.get("key", "") != key:
		_step = current
		_step["key"] = key
		_base = _snapshot(hub)
	visible = true
	_show(current, index, steps.size(), hub, wf)


func _pick(hub: StationHub, wf: Workbench) -> Array:
	var seen: Dictionary = _state["seen"]
	match hub.current:
		"computer":
			if not seen.has("pc"):
				return ["pc", _pc_steps()]
		"photo":
			if not seen.has("photo"):
				var ph: StationPhoto = hub._stations["photo"]
				if is_instance_valid(ph._model):
					return ["photo", _photo_steps(hub, ph)]
				return ["note", [{"id": "nophoto", "title": "Photo booth", "text": "The tent is empty. Finish a model and bring it here: the photo guide starts then."}]]
		"paint":
			var pt: StationPaint = hub._stations["paint"]
			if pt.studio.active_now():
				if not seen.has("paint"):
					return ["paint", _paint_steps(hub, pt.studio, wf)]
			elif not seen.has("booth"):
				if is_instance_valid(pt._model):
					return ["booth", _booth_steps(hub, pt)]
				return ["note", [{"id": "nopaint", "title": "Painting station", "text": "Nothing to paint yet. Bring a finished model, or build an unpainted kit: the painting guide starts then."}]]
		"":
			if bool(_state.get("first", false)):
				return ["first", _first_steps(wf, hub)]
	return ["", []]


func _finish_guide() -> void:
	if _guide == "first":
		_state["first"] = false
	elif _guide != "":
		_state["seen"][_guide] = true
	_save()


func _snapshot(hub: StationHub) -> Dictionary:
	var rig: OrbitCamera = hub.rig
	var b := {"yaw": rig.yaw, "pitch": rig.pitch, "dist": rig.distance, "photos": hub.col.photos.size()}
	var st: StationPaintStudio = (hub._stations["paint"] as StationPaint).studio
	b["turn"] = Vector2(st.yaw, st.tilt)
	b["radius"] = st.radius
	b["painted"] = st.hub.wf.studio.finished_count() if st.hub != null and st.active_now() else 0
	return b


func _moved_view(hub: StationHub) -> bool:
	var rig: OrbitCamera = hub.rig
	return not _base.is_empty() and (absf(angle_difference(rig.yaw, _base["yaw"])) > 0.25 or absf(rig.pitch - _base["pitch"]) > 0.15 \
			or absf(rig.distance - float(_base["dist"])) > 0.12 * float(_base["dist"]))


# ------------------------------------------------------------------ the guides

static func _info(id: String, title: String, text: String, point := Callable()) -> Dictionary:
	var s := {"id": id, "title": title, "text": text}
	if point.is_valid():
		s["point"] = point
	return s


static func _task(id: String, title: String, text: String, done: Callable, point := Callable(), fresh := false) -> Dictionary:
	var s := _info(id, title, text, point)
	s["done"] = done
	s["fresh"] = fresh                                 # fresh: measured from when the step appears, so never "already done"
	return s


func _first_steps(wf: Workbench, hub: StationHub) -> Array:
	var box := func(): return _obj_point(wf, "box")
	var bag_open := func(): return wf.box.bag_state.any(func(s): return s == "torn" or s == "open" or s == "gone")
	var runner := func(): return wf._objs.keys().any(func(k): return String(k).begins_with("r:")) or not wf.quality.is_empty() or wf.done
	var joined := func(): return wf.done or _largest(wf) >= 2
	var built := func(): return wf.done or wf._all_joined() \
			or wf.studio != null and (wf.studio.stage != "build" or wf.studio_modules_built())     # unpainted: modules first
	var steps := [
		_task("look", "Look around", "Right-drag to turn the view and use the mouse wheel to zoom.", func(): return _moved_view(hub), Callable(), true),
		_task("finish", "Choose your finish", "Pre-painted parts come in their final colours.\nUnpainted parts you paint yourself after building.",
				func(): return wf._ask == null and wf.finish != ""),
		_task("unwrap", "Unwrap the box", "The box is shrink-wrapped. Press Flip box, make the two cuts along the lines, then pull the film off. (Quick unwrap skips this.)",
				func(): return wf.unwrap == null, box),
		_task("cover", "Open the box", "Drag the art cover off by its top. Dragging a side moves the whole box.", func(): return not wf.lid_on, box),
		_task("booklet", "The booklet", "Take the booklet out and click it to read it. Turn pages with the arrow keys, then close it with X. Press M any time.",
				func(): return _booklet_was_open and not (wf.booklet != null and wf.booklet.is_open()) and wf._view_before.is_empty(), box),
		_task("bag", "Open a bag", "Take a bag out of the box. Hold its sealed upper-left edge and drag to tear it open.", bag_open, box),
		_task("runner", "Take a runner", "Drag a runner out through the open edge of the bag.", runner),
		_task("cut", "Nip off a part", "Bring the nippers to a gate (it lights up) and click. Cut close to the part for a clean result. Esc leaves.",
				func(): return not wf.quality.is_empty() or wf.done),
		_task("trim", "Trim the nub", "A stub of gate is left. Hold the part and press V to trim it.",
				func(): return not _has_nub(wf, 2)),
	]
	if wf.owns_sander():
		steps.append(_task("sand", "Sand the spot", "Hold a part, then hold F and rub the marked spot until it is smooth.", func(): return not _needs_sanding(wf)))
	else:
		steps.append(_info("sand", "Sanding", "Sanding tools are sold in HobbySupply on the computer. Until you own one, leftover marks only lower your build rating."))
	steps.append_array([
		_task("join", "Join two parts", "Cut another part, then drag it onto the part it fits. Green means let go to join.", joined),
		_info("helpers", "Handy keys", "H shows where a piece goes.\nG gathers loose pieces.\nI inspects a piece.\nC changes the building style.\nEsc goes back."),
		_task("free", "Keep building", "Finish every part. %s\nThe booklet shows the order." % _progress(wf), built),
	])
	if wf.studio != null:
		steps.append(_task("tobooth", "Time to paint", "Press Move to painting station, then click the spray booth.",
				func(): return wf.done or wf.studio == null or wf.studio.stage == "final" or wf.studio.all_finished(),
				func(): return _button(main, "Move to painting station")))
	steps.append(_task("display", "Stand it up", "Join what is left and press Display model.", func(): return wf.done,
			func(): return _button(main, "Display model")))
	steps.append(_info("end", "Your first kit is built!", "The computer sells new kits and tools, and the photo booth takes pictures of your models. A short guide appears the first time you use each."))
	return steps


func _paint_steps(hub: StationHub, st: StationPaintStudio, wf: Workbench) -> Array:
	return [
		_info("intro", "Painting station", "Your modules wait in the tray. One at a time stands on the platform. Pick a colour on the right (or keys 1-6)."),
		_task("spray", "Spray", "Hold the left mouse button and sweep over the part.",
				func(): return wf.studio != null and (wf.studio.finished_count() > 0 or wf.studio.module_progress(st.cur) > 0.04)),
		_task("turn", "Turn the part", "Right-drag to turn and tilt it so you can reach every side.",
				func(): return wf.studio != null and wf.studio.finished_count() > 0 or Vector2(st.yaw, st.tilt).distance_to(_base.get("turn", Vector2.ZERO)) > 0.35, Callable(), true),
		_task("brush", "Brush size", "Roll the mouse wheel to make the spray wider or finer.",
				func(): return wf.studio != null and wf.studio.finished_count() > 0 or st.radius != int(_base.get("radius", st.radius)), Callable(), true),
		_info("tools", "Helpers", "F turns the part to what is still unpainted.\nH shows a guide.\nZ undoes.\nShift touches up every colour at once."),
		_task("finish", "Finish this part", "Keep spraying until the part says completed. The next one then comes up by itself.",
				func(): return wf.studio != null and wf.studio.finished_count() > 0),
		_info("after", "Nicely done", "When every part is painted you go back to the bench to finish assembly."),
	]


func _booth_steps(hub: StationHub, pt: StationPaint) -> Array:
	return [
		_task("pick", "Pick a part", "Click a part of the model, or choose it from the list on the right.", func(): return pt.part != "", Callable(), true),
		_info("colour", "Choose a paint", "Click a paint swatch to try it on the part. Whole model paints everything. New colours are sold on the computer."),
		_info("save", "Keep it", "Press Save paint to keep your colours, or Discard changes. Factory colour restores the original."),
	]


func _photo_steps(hub: StationHub, ph: StationPhoto) -> Array:
	return [
		_task("camera", "Move the camera", "Right-drag orbits round the model and the wheel zooms.", func(): return _moved_view(hub), Callable(), true),
		_info("frame", "Compose", "The white line is the edge of your photograph. The panel on the right has camera angles, frame shapes and buttons that turn or move the model."),
		_info("light", "Light and scenery", "The other sections of the panel change the lights, the backdrop or place, the platform and props."),
		_task("take", "Take the picture", "Press TAKE PHOTOGRAPH.", func(): return hub.col.photos.size() > int(_base.get("photos", 0)),
				func(): return _button(hub, "TAKE PHOTOGRAPH"), true),
	]


func _pc_steps() -> Array:
	return [
		_info("home", "Your computer", "The desktop holds your hobby apps. Click an icon to open it. Leaving the computer takes you back."),
		_info("market", "KitMarket", "Buy new model kits here. A bought kit arrives as a sealed box."),
		_info("supply", "HobbySupply", "Tools and paints: better nippers, sanding tools, topcoats and new colours."),
		_info("live", "HobbyLive", "Stream your building to earn followers and money."),
		_info("commissions", "CommissionDesk", "Customers order models from you. Deliver what they ask for to be paid."),
		_info("collection", "MyCollection", "Every model you own, with its build rating and where it is."),
		_info("more", "Awards and Settings", "Awards shows your rank and achievements. Settings changes the computer's look."),
	]


# ------------------------------------------------------------------ reading the bench

static func _largest(wf: Workbench) -> int:
	var n := 0
	for o in wf._clusters():
		n = maxi(n, (o.get_meta("members") as Dictionary).size())
	return n


static func _has_nub(wf: Workbench, min_n: int) -> bool:
	for k in wf.quality:
		for r in (wf.quality[k] as Array):
			if int(r["n"]) >= min_n:
				return true
	return false


static func _needs_sanding(wf: Workbench) -> bool:
	for o in wf._clusters():
		if not wf.cleanup_list(o).is_empty():
			return true
	return false


static func _progress(wf: Workbench) -> String:
	return "%d of %d parts in the biggest piece." % [_largest(wf), wf.kit.total()]


func _obj_point(wf: Workbench, uid: String) -> Variant:
	var o = wf._objs.get(uid)
	var cam: Camera3D = main.rig.camera
	if o == null or not is_instance_valid(o) or cam == null or cam.is_position_behind((o as Node3D).global_position):
		return null
	return cam.unproject_position((o as Node3D).global_position)


func _button(root: Node, text: String) -> Variant:
	for b in root.find_children("*", "Button", true, false):
		if (b as Button).text.begins_with(text) and (b as Button).is_visible_in_tree():
			return b
	return null


# ------------------------------------------------------------------ the card

func _build() -> void:
	_ring = Control.new()
	_ring.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_ring.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_ring.draw.connect(_draw_ring)
	add_child(_ring)
	_card = PanelContainer.new()
	_card.theme = UiStyle.make_theme()
	_card.custom_minimum_size = Vector2(WIDTH, 0)
	_card.mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(_card)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 8)
	_card.add_child(v)
	_count = Label.new()
	_count.theme_type_variation = "Muted"
	_count.add_theme_font_size_override("font_size", 12)
	v.add_child(_count)
	_title = Label.new()
	_title.theme_type_variation = "Heading"
	v.add_child(_title)
	_text = Label.new()
	_text.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_text.custom_minimum_size = Vector2(WIDTH - 30.0, 0)
	_text.add_theme_font_size_override("font_size", 14)
	v.add_child(_text)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 6)
	v.add_child(row)
	_next = _small(row, "Next", _advance)
	_next.theme_type_variation = "Primary"
	_skip = _small(row, "Skip step", _advance)
	_skip_all = _small(row, "Close guide", _close)
	visible = false


func _small(row: HBoxContainer, text: String, cb: Callable) -> Button:
	var b := Button.new()
	b.text = text
	b.focus_mode = Control.FOCUS_NONE
	b.add_theme_font_size_override("font_size", 13)
	b.pressed.connect(cb)
	row.add_child(b)
	return b


func _advance() -> void:
	if _step.has("key"):
		_state["done"][_step["key"]] = true
		_save()
		_step = {}


func _close() -> void:
	if _guide == "note":
		_state["done"][_step.get("key", "")] = true
		_save()
	else:
		_finish_guide()
	_step = {}
	visible = false


func _show(s: Dictionary, index: int, total: int, hub: StationHub, wf: Workbench) -> void:
	var text: String = s["text"]
	if _guide == "first" and s["id"] == "free":
		text = "Finish every part. %s\nThe booklet shows the order." % _progress(wf)
	_title.text = s["title"]
	_text.text = text
	_count.text = "" if _guide == "note" else "%s  %d / %d" % [{"first": "FIRST BUILD", "paint": "PAINTING", "booth": "PAINTING", "photo": "PHOTO BOOTH", "pc": "YOUR COMPUTER"}[_guide], index + 1, total]
	_count.visible = _count.text != ""
	var task := s.has("done")
	_next.visible = not task and _guide != "note"
	_next.text = "Done" if index == total - 1 else "Next"
	_skip.visible = task
	_skip_all.visible = task or _guide == "note" or index < total - 1
	_skip_all.text = "Close" if _guide == "note" else ("Skip tutorial" if _guide == "first" else "Close guide")
	# left side, clear of the station panel (right) and the bench's bottom bar
	_card.reset_size()
	var size := _card.get_viewport_rect().size
	var low := _guide == "pc"                      # the computer's screen fills the middle
	_card.position = Vector2(16, size.y - _card.size.y - 16.0 if low else maxf(90.0, (size.y - _card.size.y) * 0.4))
	_ring_rect = Rect2()
	if s.has("point"):
		var p = (s["point"] as Callable).call()
		if p is Control:
			_ring_rect = (p as Control).get_global_rect().grow(5)
		elif p is Vector2:
			_ring_rect = Rect2(p - Vector2(46, 46), Vector2(92, 92))
	_ring.queue_redraw()


func _draw_ring() -> void:
	if _ring_rect.size == Vector2.ZERO:
		return
	var pulse := 0.5 + 0.5 * sin(_t * 5.0)
	var sb := StyleBoxFlat.new()
	sb.draw_center = false
	sb.set_border_width_all(3)
	sb.border_color = Color(1.0, 0.82, 0.3, 0.55 + 0.45 * pulse)
	sb.set_corner_radius_all(int(minf(_ring_rect.size.x, _ring_rect.size.y) * 0.5) if absf(_ring_rect.size.x - _ring_rect.size.y) < 1.0 else 10)
	_ring.draw_style_box(sb, _ring_rect.grow(4.0 * pulse))
