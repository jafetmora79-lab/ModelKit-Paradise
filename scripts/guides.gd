class_name Guides
extends CanvasLayer
## The tutorial: a small card that says what to do next and a marker on the thing to use. Until a step is done or skipped the
## game only takes what that step needs (blocks() for clicks and keys, lets() for things on the bench); looking around, the
## pause menu and the card itself always work, and whatever an earlier skipped step left undone stays possible, so nobody
## gets stuck. Four guides, each shown once per saved game:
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
var _ring_tag := ""              # a number on the marker, when two pieces are marked
var _ring_more := []             # the other marked pieces: [rect, number]
var _grab: Variant = null        # where to take the next bag, looked up a few times a second (_grab_point)
var _grab_t := -1.0
var _seen_state := []            # what the bench looked like, and since when (_free_point)
var _seen_at := 0.0
var _t := 0.0
var _warn: Label
var _warn_left := 0.0
var _ate := false                # the press was refused: its release is too
var _pair := []                  # two pieces that fit each other, looked up a few times a second
var _pair_at := -1.0

const LOOK := "look"             # a step's "lock": only the view may be moved ...
const STAY := "stay"             # ... or everything in this station, but not another station; "" = nothing is locked
## Bench keys and buttons the tutorial holds back, with the first step that has them.
const KEYS := {KEY_M: "booklet", KEY_V: "trim", KEY_F: "trim", KEY_G: "trim", KEY_I: "join", KEY_H: "join", KEY_R: "join", KEY_Q: "join",
	KEY_E: "join", KEY_T: "join", KEY_C: "end"}
const BUTTONS := {"Flip box": "unwrap", "Quick unwrap": "unwrap", "Manual": "booklet", "Gather loose": "trim", "Tidy loose": "join", "Hints": "join",
	"Bring fitting": "join", "Room": "tobooth", "Photo": "end", "Go Live": "end", "End stream": "end", "Style": "end", "Box to": "end", "Lid ": "end"}
const ORDER := ["finish", "look", "unwrap", "cover", "booklet", "bag", "runner", "cut", "trim", "sand", "join", "helpers", "free", "tobooth", "display", "end"]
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


# ------------------------------------------------------------------ one step at a time

func _locks() -> bool:
	return visible and _guide != "" and _guide != "note" and _step.has("id") and not (main._pause != null and main._pause.open) \
			and not (main._sound_panel != null and main._sound_panel.visible)


## Has the first-build guide reached this step?
func _reached(id: String) -> bool:
	return ORDER.find(_step["id"]) >= ORDER.find(id)


## Cleaning parts one by one: clicking a second part must not open the joining view.
func one_at_a_time() -> bool:
	return visible and _guide == "first" and _step.get("id", "") in ["trim", "sand"]


## The card explains the joining view step by step: the line at the bottom would say it twice.
func explains() -> bool:
	return visible and _guide == "first" and _step.get("id", "") == "join"


## While the first-build card is up the standing line at the bottom stays empty; it still answers what the player does.
func speaks() -> bool:
	return visible and _guide == "first" and _step.has("id")


## Buttons that have to wait look like it.
func _dim_buttons(wf: Workbench) -> void:
	var on := _locks() and _guide == "first"
	for b in wf._row.get_children():
		if b is Button:
			(b as Button).modulate.a = 0.35 if on and _waits(b) else 1.0


func _waits(b: Button) -> bool:
	for k in BUTTONS:
		if b.text.begins_with(k):
			return not _reached(BUTTONS[k])
	return false


## The bench asks before anything is picked up, opened or cut.
func lets(kind: String, bag := -1) -> bool:
	if not _locks() or _guide != "first":
		return true
	var wf: Workbench = main.wf
	var ok := false
	match String(_step["id"]):
		"free", "tobooth", "display", "end", "join":
			ok = true
		"finish", "look", "unwrap", "helpers":
			ok = false
		"cover":
			ok = kind == "lid"
		"booklet":
			ok = kind == "lid" or kind == "manual"
		"bag":
			ok = kind == "lid" or kind == "bag"
		"runner":
			ok = kind in ["lid", "runner"] or kind == "bag" and _bag_ok(wf, bag)
		"cut":
			ok = kind in ["lid", "runner", "gate"] or kind == "bag" and _bag_ok(wf, bag) and _runner_out(wf) == null
		"trim":
			ok = kind in ["lid", "part", "runner", "gate"]     # a runner that is not finished can still be cut
		"sand":
			ok = kind in ["lid", "runner", "gate"] or kind == "part" and _step.has("done")
	if not ok and kind != "":
		_refuse()
	return ok


## With a bag torn open, that is the one to use; otherwise any (a skipped step).
static func _bag_ok(wf: Workbench, i: int) -> bool:
	return i < 0 or wf.box.bag_state[i] == "torn" or not wf.box.bag_state.has("torn")


## Called for every event before the game sees it. Releases, movement and turning the view always pass.
func blocks(event: InputEvent) -> bool:
	if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT and not event.pressed and _ate:
		_ate = false
		return true
	if not _locks():
		return false
	var hub: StationHub = main.hub
	var wf: Workbench = main.wf
	if event is InputEventKey:
		if not event.pressed or event.keycode == KEY_ESCAPE:
			return false
		var no := false
		if hub.away():
			no = _step.get("lock", "") == LOOK
		elif not (wf.booklet != null and wf.booklet.is_open()):
			no = KEYS.has(event.keycode) and not _reached(KEYS[event.keycode])
		if no and not event.echo:
			_refuse()
		return no
	if not (event is InputEventMouseButton) or event.button_index != MOUSE_BUTTON_LEFT or not event.pressed:
		return false
	var at: Vector2 = event.position
	var stop := false
	if hub.away():
		if _step.get("lock", "") == LOOK:
			if _guide == "pc" and _ring_rect.has_point(at):
				_ate = true
				_advance()                              # clicking what the card points at means "seen it"
				return true
			stop = true
		elif _step.get("lock", "") == STAY:
			stop = hub._bar.is_visible_in_tree() and hub._bar.get_global_rect().has_point(at)
	elif not (wf.booklet != null and wf.booklet.is_open()):
		for b in wf._row.get_children():
			if b is Button and (b as Button).is_visible_in_tree() and (b as Button).get_global_rect().has_point(at):
				stop = _waits(b)
	if stop:
		_ate = true
		_refuse()
	return stop


## Say why nothing happened: the card shakes and points back at the step.
func _refuse() -> void:
	_warn_left = 2.5
	_warn.text = "Press Next to go on" if not _step.has("done") else "Do this step first, or press Skip step"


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
	_warn_left = maxf(0.0, _warn_left - dt)
	_follow()
	if main.get("wf") != null and main.wf.get("_row") != null and is_instance_valid(main.wf._row):
		_dim_buttons(main.wf)


func _follow() -> void:
	var hub: StationHub = main.get("hub")
	var wf: Workbench = main.get("wf")
	if _held or not get_tree().root.has_meta("guides") or hub == null or wf == null or wf.kit == null or FrameBudget.loading \
			or main.get_node_or_null("CinematicIntro") != null or main.get_node_or_null("AdoptCat") != null \
			or is_instance_valid(main.receipt_layer) or hub.current == "" and is_instance_valid(wf._panel):     # the Model complete window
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
		if not s.has("lock"):
			s["lock"] = STAY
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
		if hub.current == "":
			if _guide == "first":
				wf.focus_build.clear_selection()
				if _step["id"] in ["join", "free", "display"] and not wf._ghosts:
					wf._toggle_ghosts()                # Hints: the blue copy that shows where part 2 goes; H turns it off again
			wf.refresh_coach()
	visible = true
	_step["lock"] = current["lock"]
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


## Marks a step with what it holds back (LOOK, STAY).
static func _lock(s: Dictionary, how: String) -> Dictionary:
	s["lock"] = how
	return s


static func _task(id: String, title: String, text: String, done: Callable, point := Callable(), fresh := false) -> Dictionary:
	var s := _info(id, title, text, point)
	s["done"] = done
	s["fresh"] = fresh                                 # fresh: measured from when the step appears, so never "already done"
	return s


func _first_steps(wf: Workbench, hub: StationHub) -> Array:
	var bag_open := func(): return wf.box.bag_state.any(func(s): return s == "torn" or s == "open" or s == "gone")
	var runner := func(): return _runner_out(wf) != null or not wf.quality.is_empty() or wf.done
	var joined := func(): return wf.done or _largest(wf) >= 2
	var built := func(): return wf.done or wf._all_joined() \
			or wf.studio != null and (wf.studio.stage != "build" or wf.studio_modules_built())     # unpainted: modules first
	var steps := [
		_task("finish", "Choose your finish", "Pre-painted parts come in their final colours.\nUnpainted parts you paint yourself after building.",
				func(): return wf._ask == null and wf.finish != ""),
		_task("look", "Look around", "Right-drag to turn the view and use the mouse wheel to zoom.", func(): return _moved_view(hub), Callable(), true),
		_task("unwrap", "Unwrap the box", _unwrap_text(wf), func(): return wf.unwrap == null,
				func(): return _button(wf._row, "Flip box") if wf.unwrap != null and wf.unwrap.seal != null and wf.unwrap.seal.phase == 0 else null),
		_task("cover", "Open the box", "Hold the cover by its top and drag it off the box.", func(): return not wf.lid_on, func(): return _lid_point(wf)),
		_task("booklet", "The booklet", _booklet_text(wf),
				func(): return _booklet_was_open and not (wf.booklet != null and wf.booklet.is_open()) and wf._view_before.is_empty(),
				func(): return _lid_point(wf) if wf.lid_on else (_button(wf._row, "Manual") if wf.manual_out else _at(wf.box._booklet))),
		_task("bag", "Open a bag", _bag_text(wf), bag_open, func(): return _bag_point(wf)),
		_task("runner", "Take a runner", "The parts hang on a frame, the runner. Drag it out of the bag through the torn edge.", runner,
				func(): return _bag_point(wf)),
		_task("cut", "Cut off the parts", _cut_text(wf), func(): return _runner_cut(wf) or wf.done, func(): return _gate_point(wf)),
		_task("trim", "Trim the nubs", _trim_text(wf), func(): return not _has_nub(wf, 2),
				func(): return _gate_point(wf) if wf.mode == "cut" else _part_point(wf, func(o): return not wf._members_with_nub(o, 2).is_empty())),
	]
	if wf.owns_sander():
		steps.append(_task("sand", "Sand the spots", _sand_text(wf), func(): return not _needs_sanding(wf),
				func(): return _gate_point(wf) if wf.mode == "cut" else _part_point(wf, func(o): return not wf.cleanup_list(o).is_empty())))
	else:
		steps.append(_info("sand", "Sanding", "Sanding tools are sold in HobbySupply on the computer. Until you own one, leftover marks only lower your build rating."))
	steps.append_array([
		_task("join", "Join two parts", _join_text(wf), joined, func(): return _join_point(wf)),
		_info("helpers", "Joined!", "You are still in the close-up. Click another part to add it, N brings the next one that fits, Esc goes back to the mat.\nOn the mat, G gathers loose parts and double-click looks at one closely."),
		_task("free", "Keep building", _free_text(wf), built, func(): return _free_point(wf)),
	])
	if wf.studio != null:
		steps.append(_task("tobooth", "Time to paint", "Press Move to painting station." if wf.studio.stage == "build" else "Press Room, then click the painting station to carry on.",
				func(): return wf.done or wf.studio == null or wf.studio.stage == "final" or wf.studio.all_finished(),
				func(): return _button(wf._row, "Move to painting station" if wf.studio.stage == "build" else "Room")))
	steps.append(_task("display", "Stand it up", _display_text(wf), func(): return wf.done,
			func(): return _button(wf._row, "Display model") if _largest(wf) >= wf.kit.total() else _join_point(wf)))
	steps.append(_info("end", "Your first kit is built!", ("Two more kits are free at KitMarket on the computer, and the" if KitDefs.Demo.on() else "The computer sells new kits and tools, and the") + " photo booth takes pictures of your models. A short guide appears the first time you use each."))
	return steps


static func _unwrap_text(wf: Workbench) -> String:
	if wf.unwrap == null or wf.unwrap.seal == null:
		return ""
	return ["The box is shrink-wrapped. Press Flip box at the bottom left.\n(Quick unwrap does it for you.)", "Turning the box over...",
		"Hold the orange dot and drag it along the dashed line to cut the film.", "One more cut: drag the orange dot along the other line.",
		"Hold the blue dot and drag it to the right to pull the film off.", "Turning the box back...", ""][wf.unwrap.seal.phase]


static func _booklet_text(wf: Workbench) -> String:
	if wf.lid_on:
		return "Drag the cover off the box again: the booklet is inside."
	if not wf.manual_out:
		return "Drag the booklet out of the box."
	return "Press Manual (M) or double-click the booklet to read it. Drag a page to turn it, then press Close."


static func _cut_text(wf: Workbench) -> String:
	if wf.mode != "cut":
		return "Click the marked gate to bring the runner closer."
	var left := (wf.kit.runner_parts[wf._station.get_meta("rn")] as Array).filter(func(k): return not wf.kit.cut[k]).size() if is_instance_valid(wf._station) else 0
	return "Bring the nippers to a gate (it lights up) and click. Cut close to the part for a clean result.\nParts left on this runner: %d" % left


static func _trim_text(wf: Workbench) -> String:
	if wf.mode == "cut":
		return "Cut the rest of this runner first.\n" + _cut_text(wf)
	if wf.mode == "inspect":
		return "Press V to trim the stub on this part. Esc goes back to the mat."
	var left := wf._clusters().filter(func(o): return not wf._members_with_nub(o, 2).is_empty())
	return ("Press V to trim the stub off this part." if left.has(wf._quality_target()) else "Some parts still have a stub of gate on them. Click the marked part.") \
			+ "\nParts left to trim: %d" % left.size()


static func _sand_text(wf: Workbench) -> String:
	if wf.mode == "cut":
		return "Cut the rest of this runner first.\n" + _cut_text(wf)
	var left := wf._clusters().filter(func(o): return not wf.cleanup_list(o).is_empty())
	return ("Hold F and rub the mouse over the cyan dot until it is smooth." if left.has(wf._quality_target()) else "Some parts are still rough where they were cut. Click the marked part.") \
			+ "\nParts left to sand: %d" % left.size()


## Is there a runner with every part cut off?
static func _runner_cut(wf: Workbench) -> bool:
	return wf.kit.runner_parts.keys().any(func(rn): return not (wf.kit.runner_parts[rn] as Array).is_empty() and wf._runner_empty(rn))


static func _bag_text(wf: Workbench) -> String:
	if wf.lid_on:
		return "Drag the cover off the box again: the bags are inside."
	if _loose_bag(wf) < 0:
		if wf.box.bag_state.has("table"):
			return "The bag still touches the box. Drag it further away, onto the mat."
		return "Drag the marked bag out of the box and let it go on the mat."
	return "Hold the marked corner of the bag and drag along its sealed edge to tear it open."


func _paint_steps(hub: StationHub, st: StationPaintStudio, wf: Workbench) -> Array:
	return [
		_lock(_info("intro", "Painting station", "Your modules wait in the tray. One at a time stands on the platform. Pick a colour on the right (or keys 1-6)."), LOOK),
		_task("spray", "Spray", "Hold the left mouse button and sweep over the part.",
				func(): return wf.studio != null and (wf.studio.finished_count() > 0 or wf.studio.module_progress(st.cur) > 0.04)),
		_lock(_task("turn", "Turn the part", "Right-drag to turn and tilt it so you can reach every side.",
				func(): return wf.studio != null and wf.studio.finished_count() > 0 or Vector2(st.yaw, st.tilt).distance_to(_base.get("turn", Vector2.ZERO)) > 0.35, Callable(), true), LOOK),
		_lock(_task("brush", "Brush size", "Roll the mouse wheel to make the spray wider or finer.",
				func(): return wf.studio != null and wf.studio.finished_count() > 0 or st.radius != int(_base.get("radius", st.radius)), Callable(), true), LOOK),
		_info("tools", "Helpers", "F turns the part to what is still unpainted.\nH shows a guide.\nZ undoes.\nShift touches up every colour at once."),
		_task("finish", "Finish this part", "Keep spraying until the part says completed. The next one then comes up by itself.",
				func(): return wf.studio != null and wf.studio.finished_count() > 0),
		_lock(_info("after", "Nicely done", "When every part is painted you go back to the bench to finish assembly."), ""),
	]


func _booth_steps(hub: StationHub, pt: StationPaint) -> Array:
	if KitDefs.Demo.on():
		return [_info("demo", "Spray booth", "Sand gate marks and spray a matte or gloss topcoat here. In the demo every model keeps its original colours.")]
	return [
		_task("pick", "Pick a part", "Click a part of the model, or choose it from the list on the right.", func(): return pt.part != "", Callable(), true),
		_info("colour", "Choose a paint", "Click a paint swatch to try it on the part. Whole model paints everything. New colours are sold on the computer."),
		_info("save", "Keep it", "Press Save paint to keep your colours, or Discard changes. Factory colour restores the original."),
	]


func _photo_steps(hub: StationHub, ph: StationPhoto) -> Array:
	return [
		_lock(_task("camera", "Move the camera", "Right-drag orbits round the model and the wheel zooms.", func(): return _moved_view(hub), Callable(), true), LOOK),
		_info("frame", "Compose", "The white line is the edge of your photograph. The panel on the right has camera angles, frame shapes and buttons that turn or move the model."),
		_info("light", "Light and scenery", "The other sections of the panel change the lights, the backdrop or place, the platform and props."),
		_task("take", "Take the picture", "Press TAKE PHOTOGRAPH.", func(): return hub.col.photos.size() > int(_base.get("photos", 0)),
				func(): return _button(hub, "TAKE PHOTOGRAPH"), true),
	]


func _pc_steps() -> Array:
	var steps := [
		_info("home", "Your computer", "The desktop holds your hobby apps. Press Next for a quick tour. Esc takes you back."),
		_info("market", "KitMarket", "Buy new model kits here. A bought kit arrives as a sealed box.", func(): return _app("App_market")),
		_info("supply", "HobbySupply", "Better nippers, sanding tools and topcoats." if KitDefs.Demo.on() else "Tools and paints: better nippers, sanding tools, topcoats and new colours.", func(): return _app("App_supply")),
		_info("live", "HobbyLive", "Stream your building to earn followers and money.", func(): return _app("App_live")),
		_info("commissions", "CommissionDesk", "Customers order models from you. Deliver what they ask for to be paid.", func(): return _app("App_commissions")),
		_info("collection", "MyCollection", "Every model you own, with its build rating and where it is.", func(): return _app("App_collection")),
		_info("more", "Awards and Settings", "Awards shows your rank and achievements. Settings changes the computer's look.", func(): return _app("App_awards")),
	]
	for s in steps:
		_lock(s, LOOK)
	return steps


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
	return "%d of %d parts joined." % [wf.kit.placed_count(), wf.kit.total()]


static func _runner_out(wf: Workbench) -> PhysObj:
	for k in wf._objs:
		if String(k).begins_with("r:") and is_instance_valid(wf._objs[k]) and not (wf._objs[k] as PhysObj).has_meta("binned"):
			return wf._objs[k]
	return null


## A runner on the bench that still has parts on it.
static func _runner_to_cut(wf: Workbench) -> PhysObj:
	for k in wf._objs:
		var o = wf._objs[k]
		if String(k).begins_with("r:") and is_instance_valid(o) and not o.has_meta("binned") and not o.has_meta("stowed") and not wf._runner_empty(o.get_meta("rn")):
			return o
	return null


## A sealed bag lying clear of the box, or -1.
static func _loose_bag(wf: Workbench) -> int:
	for i in wf.box.bag_state.size():
		if wf.box.bag_state[i] == "table" and wf._objs.has("bag%d" % i) and not wf._bag_in_box(wf._objs["bag%d" % i]):
			return i
	return -1


## Where a point of the bench is on the screen, or null.
func _screen(p: Vector3) -> Variant:
	var cam: Camera3D = main.rig.camera
	return null if cam == null or cam.is_position_behind(p) else cam.unproject_position(p)


func _at(n: Variant) -> Variant:
	return _screen((n as Node3D).global_position) if is_instance_valid(n) else null


func _lid_point(wf: Workbench) -> Variant:
	var o = wf._objs.get("box")
	return _screen((o as Node3D).global_position + Vector3.UP * wf.box.lid_size().y) if is_instance_valid(o) and wf.lid_on else null


func _bag_point(wf: Workbench) -> Variant:
	if wf.lid_on:
		return _lid_point(wf)
	var torn := wf.box.bag_state.find("torn")
	if torn >= 0:
		return _at(wf.box.bag_node(torn))
	var i := _loose_bag(wf)
	if i >= 0:
		return _screen(wf.box.bag_node(i).to_global(Vector3(-wf.box.bag_width(i) / 2.0 + 0.4, wf.box.bag_top(i), wf.box.bag_half(i) - 0.4)))
	return _grab_point(wf)


## A spot where the mouse really takes hold of a sealed bag: its middle is often behind the wall of the box, and a drag from
## there carries the box away. A bag already lifted out but still against the box comes first.
func _grab_point(wf: Workbench) -> Variant:
	if _t - _grab_t < 0.3:
		return _grab
	_grab_t = _t
	_grab = null
	var bags: Array = range(wf.box.bag_state.size() - 1, -1, -1).filter(func(j): return wf.box.bag_state[j] == "table")
	bags.append_array(range(wf.box.bag_state.size() - 1, -1, -1).filter(func(j): return wf.box.bag_state[j] == "box"))
	var area := _card.get_viewport_rect().grow_individual(-20, -40, -20, -90)
	for j in bags:
		var node := wf.box.bag_node(j)
		var spots := []
		for u in [0.0, -0.25, 0.25, -0.42, 0.42]:
			for v in [0.0, -0.4, 0.4, -0.8, 0.8]:
				spots.append(Vector2(u * wf.box.bag_width(j), v * wf.box.bag_half(j)))
		spots.sort_custom(func(a, b): return a.length_squared() < b.length_squared())
		for s in spots:
			var p = _screen(node.to_global(Vector3(s.x, wf.box.bag_top(j), s.y)))
			if p == null or not area.has_point(p) or _card.visible and _card.get_global_rect().has_point(p):
				continue
			var hit := wf._ray(p)
			if not hit.is_empty() and wf._press_bag_idx(hit["collider"]) == j:
				_grab = p
				return _grab
	if not bags.is_empty():
		_grab = _at(wf.box.bag_node(bags[0]))
	return _grab


## A gate still to be cut, on the runner in hand or any runner that is out.
func _gate_point(wf: Workbench) -> Variant:
	var o: PhysObj = wf._station if wf.mode == "cut" and is_instance_valid(wf._station) else _runner_to_cut(wf)
	if o == null:
		return _bag_point(wf)
	for key in wf.kit.runner_parts[o.get_meta("rn")]:
		if wf.kit.cut[key]:
			continue
		for rec in wf.kit._gates.get(key, []):
			if not rec["cut"]:
				var seg := wf._gate_segment(rec)
				if not seg.is_empty():
					return _screen((seg[0] as Vector3).lerp(seg[1], 0.7))
	return null


## Where to click a piece: its middle, or the nearest spot of it that nothing else covers.
func _spot(wf: Workbench, o: PhysObj) -> Variant:
	var c = _screen(wf.focus_build.center(o))
	if c == null:
		return null
	for r in [0.0, 8.0, 16.0, 28.0]:
		for k in (1 if r == 0.0 else 8):
			var p: Vector2 = c + Vector2.from_angle(TAU * k / 8.0) * r
			var hit := wf._ray(p)
			if not hit.is_empty() and hit["collider"] == o:
				return p
	return c


## The booklet, when it hides one of these parts: a click there would only reach the paper.
func _cover_on(wf: Workbench, parts: Array) -> PhysObj:
	for o in parts:
		var c = _spot(wf, o)
		if c == null:
			continue
		var hit := wf._ray(c)
		if not hit.is_empty() and hit["collider"] is PhysObj and (hit["collider"] as PhysObj).kind == "manual":
			return hit["collider"]
	return null


func _part_point(wf: Workbench, wanted: Callable) -> Variant:
	for o in wf._clusters():
		if wanted.call(o):
			return _spot(wf, o)
	return null


## Two loose pieces that go together: [piece, piece], or [].
func _fitting(wf: Workbench) -> Array:
	if _t - _pair_at < 0.4 and _pair.all(func(o): return is_instance_valid(o)):
		return _pair
	_pair_at = _t
	_pair = []
	var list := wf._clusters().filter(func(o): return wf.focus_build._usable(o))
	for i in list.size():
		for j in range(i + 1, list.size()):
			if not wf.asm.between(list[i].get_meta("members"), list[j].get_meta("members")).is_empty():
				_pair = [list[i], list[j]]
				return _pair
	return _pair


## The two pieces the join step is about, in the order to click them: a selected piece comes first. [] when nothing fits yet,
## one entry when the selected piece has no partner on the mat.
func _join_pair(wf: Workbench) -> Array:
	var sel: Array = wf.focus_build.sel
	if sel.is_empty():
		return _fitting(wf)
	var a: PhysObj = sel[0]
	var hidden: PhysObj = null
	for o in wf._clusters():
		if o != a and wf.focus_build._usable(o) and not wf.asm.between(a.get_meta("members"), o.get_meta("members")).is_empty():
			if _cover_on(wf, [o]) == null:
				return [a, o]
			hidden = o
	return [a] if hidden == null else [a, hidden]


func _join_point(wf: Workbench) -> Variant:
	var fb: FocusBuild = wf.focus_build
	if wf.mode == "pair":
		if not fb._usable(fb.mover) or not fb._usable(fb.base) or fb._busy:
			return null
		if fb._drag:
			return null                            # the see-through copy shows where it goes
		return {2: _screen(fb.center(fb.mover)), 1: _screen(fb.center(fb.base))}
	if wf.mode != "bench":
		return _gate_point(wf) if wf.mode == "cut" else null
	var two := _join_pair(wf)
	if two.is_empty():
		return _more_point(wf)
	var sheet := _cover_on(wf, two)
	if sheet != null:
		return _spot(wf, sheet)
	if two.size() == 1:
		return _spot(wf, two[0])
	if not fb.sel.is_empty():
		return {2: _spot(wf, two[1])}
	return {1: _spot(wf, two[0]), 2: _spot(wf, two[1])}


func _join_text(wf: Workbench) -> String:
	var fb: FocusBuild = wf.focus_build
	if wf.mode == "cut":
		return _cut_text(wf)
	if wf.mode == "inspect":
		return "You are looking at one part closely. Press Esc to go back to the mat."
	if wf.mode == "pair":
		if fb._busy or not fb._usable(fb.mover) or not fb._usable(fb.base):
			return "They snap together."
		if wf.asm.between(fb.mover.get_meta("members"), fb.base.get_meta("members")).is_empty():
			return "These two do not fit each other. Press Esc to go back to the mat."
		if wf.owns_sander() and not (wf.cleanup_list(fb.mover).is_empty() and wf.cleanup_list(fb.base).is_empty()):
			return "One of them still has a rough spot. Press Esc, click that part, then hold F and rub the cyan dot."
		if fb.state == "green":
			return "Green: let go of the mouse button now and they snap together!" if fb._drag else "They line up. Click part 2 to snap it on."
		if fb._frame_error() > 28.0:
			return "Part 2 has to be turned first. Press T to turn it like the blue copy, or hold the RIGHT button and move the mouse to do it yourself."
		return "Hold the LEFT button on part 2 and drag it onto the blue copy. Let go when both turn green."
	if wf._held != null and wf._held.kind == "part":
		return "Dragging only moves a part around. Let it go, then click it once without moving the mouse."
	var two := _join_pair(wf)
	if two.is_empty():
		return "None of these parts fit each other yet, so you need more.\n" + _more_text(wf)
	if _cover_on(wf, two) != null:
		return "The booklet lies on top of a part you need. Drag the booklet aside."
	if two.size() == 1:
		return "Nothing on the mat fits this part yet. Click it again to let it go."
	if not fb.sel.is_empty():
		return "Part 1 is selected. Now click part 2, the one that fits onto it."
	return "Parts 1 and 2 fit together. Click part 1 to select it, then click part 2."


## Where the next loose parts come from.
func _more_text(wf: Workbench) -> String:
	if _runner_to_cut(wf) != null:
		return "Click the marked gate and cut the parts off the next runner."
	if wf.lid_on:
		return "Drag the cover off the box: the other bags are inside."
	if wf.box.bag_state.has("torn"):
		return "Drag the next runner out of the open bag."
	if _loose_bag(wf) >= 0:
		return "Tear the next bag open: hold its marked corner and drag along the sealed edge."
	if wf.box.bag_state.has("table"):
		return "The bag still touches the box. Drag it further away, onto the mat."
	return "Drag the next bag out of the box and let it go on the mat." if wf.box.bag_state.has("box") else "Press G to gather the loose parts."


func _more_point(wf: Workbench) -> Variant:
	return _gate_point(wf) if _runner_to_cut(wf) != null else _bag_point(wf)


func _free_text(wf: Workbench) -> String:
	var head := "%s\n" % _progress(wf)
	if wf.mode == "cut":
		return head + _cut_text(wf)
	if wf.mode == "pair":
		return head + "N brings the next part that fits, T turns it like the blue copy, then drag it on. Esc goes back to the mat."
	if wf.mode == "inspect":
		return head + "Esc puts this part back on the mat."
	if wf.mode == "bench" and _cover_on(wf, _fitting(wf)) != null:
		return head + "The booklet lies on top of a part you need. Drag the booklet aside."
	if not _fitting(wf).is_empty():
		return head + "Click two parts that fit to join them. The booklet (M) shows the order; wait a moment and two that fit are marked."
	return head + _more_text(wf)


func _display_text(wf: Workbench) -> String:
	if _largest(wf) >= wf.kit.total():
		return "Everything is joined. Press Display model."
	return "The last pieces go together the same way.\n" + (_free_text(wf) if wf.mode != "bench" else _join_text(wf))


## Marks the next thing to do only when nothing has happened for a while: this step is the player's own.
func _free_point(wf: Workbench) -> Variant:
	var now := [wf.mode, wf._clusters().size(), wf.kit.cut.values().count(true), wf.box.bag_state.duplicate(), wf._objs.size(), wf.focus_build.sel.size(), wf._held != null]
	if now != _seen_state:
		_seen_state = now
		_seen_at = _t
	return _join_point(wf) if _t - _seen_at > 8.0 and wf.mode == "bench" else null


## An app's tile on the computer's desktop, in window coordinates.
func _app(tile: String) -> Variant:
	var pc: StationComputer = main.hub._stations["computer"]
	var b := pc.os.find_child(tile, true, false) as Control
	if b == null or not b.is_visible_in_tree() or not is_instance_valid(pc._overlay):
		return null
	var k: Vector2 = pc._overlay.size / Vector2(pc.screen.size_2d_override)
	var r := b.get_global_rect()
	return Rect2(pc._overlay.position + r.position * k, r.size * k)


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
	_warn = Label.new()
	_warn.add_theme_font_size_override("font_size", 14)
	_warn.add_theme_color_override("font_color", Color(1.0, 0.72, 0.3))
	v.add_child(_warn)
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
	_card.position = Vector2(16, size.y - _card.size.y - 16.0 if low else size.y - _card.size.y - 66.0 if _guide == "paint" else maxf(90.0, (size.y - _card.size.y) * 0.4))
	if wf != null and is_instance_valid(wf._ask) and wf._ask.get_child_count() > 0:   # narrow window: below the finish question, not over its buttons
		var question: Rect2 = (wf._ask.get_child(0).get_child(0) as Control).get_global_rect().grow(12)
		if question.intersects(Rect2(_card.position, _card.size)):
			_card.position.y = minf(question.end.y, size.y - _card.size.y - 60.0)
	_warn.visible = _warn_left > 0.0
	if _warn_left > 2.1:
		_card.position.x += 7.0 * sin(_t * 55.0) * (_warn_left - 2.1) / 0.4
	_ring_rect = Rect2()
	_ring_tag = ""
	_ring_more = []
	if s.has("point") and not (wf.booklet != null and wf.booklet.is_open()):
		var p = (s["point"] as Callable).call()
		if p is Dictionary:                          # numbered: {1: place, 2: place}, the first one is the one to use now
			for n in p:
				if p[n] == null:
					continue
				var r := Rect2((p[n] as Vector2) - Vector2(30, 30), Vector2(60, 60))
				if _ring_rect.size == Vector2.ZERO:
					_ring_rect = r
					_ring_tag = str(n)
				else:
					_ring_more.append([r, str(n)])
		elif p is Control:
			_ring_rect = (p as Control).get_global_rect().grow(5)
		elif p is Rect2:
			_ring_rect = p
		elif p is Vector2:
			_ring_rect = Rect2(p - Vector2(30, 30), Vector2(60, 60))
	_ring.queue_redraw()


func _draw_ring() -> void:
	for m in _ring_more:                          # the other piece: a quiet ring with its number
		var c: Vector2 = (m[0] as Rect2).get_center()
		_ring.draw_arc(c, 30.0, 0.0, TAU, 48, Color(1.0, 0.82, 0.3, 0.7), 2.0, true)
		_badge(c + Vector2(26, -26), m[1])
	if _ring_rect.size == Vector2.ZERO:
		return
	var pulse := 0.5 + 0.5 * sin(_t * 5.0)
	var sb := StyleBoxFlat.new()
	sb.draw_center = false
	sb.set_border_width_all(3)
	sb.border_color = Color(1.0, 0.82, 0.3, 0.55 + 0.45 * pulse)
	sb.set_corner_radius_all(int(minf(_ring_rect.size.x, _ring_rect.size.y) * 0.5) if absf(_ring_rect.size.x - _ring_rect.size.y) < 1.0 else 10)
	_ring.draw_style_box(sb, _ring_rect.grow(4.0 * pulse))
	if _ring_tag != "":
		_badge(_ring_rect.get_center() + Vector2(26, -26), _ring_tag)
	# an arrow bobbing over it, so the marker reads as "here"
	var tip := Vector2(_ring_rect.get_center().x, _ring_rect.position.y - 10.0 - 8.0 * pulse)
	if tip.y < 40.0:
		return
	var arrow := PackedVector2Array([tip, tip + Vector2(-13, -20), tip + Vector2(13, -20)])
	_ring.draw_colored_polygon(arrow, Color(1.0, 0.82, 0.3))
	arrow.append(tip)
	_ring.draw_polyline(arrow, Color(0.08, 0.13, 0.2), 2.0, true)


func _badge(at: Vector2, text: String) -> void:
	_ring.draw_circle(at, 13.0, Color(1.0, 0.82, 0.3))
	_ring.draw_arc(at, 13.0, 0.0, TAU, 32, Color(0.08, 0.13, 0.2), 2.0, true)
	var font := _title.get_theme_font("font")
	_ring.draw_string(font, at + Vector2(-13, 6), text, HORIZONTAL_ALIGNMENT_CENTER, 26, 18, Color(0.08, 0.13, 0.2))
