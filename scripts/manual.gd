class_name Manual
extends Control
## The instruction booklet. Pages are generated from the kit: cover, kit info, runner inventory, one page per assembly step
## (exploded diagram with insertion arrows, subassembly view, "install here" view, required part IDs) and a paint/decal guide.
## Same code for every kit. Full size ("manual view") or docked as a compact reading stand while building.

signal closed
signal page_changed(index: int)
signal step_turned(step_index: int)       # player turned past a finished step page

const PAPER := Color(0.97, 0.95, 0.89)
const INK := Color(0.1, 0.11, 0.14)
const ORANGE := Color(0.93, 0.45, 0.12)

var kit: Kit
var diagram: Diagram
var wf: Node                      # Workflow (step_state / active_step)
var pages: Array = []
var index := 0
var docked := false
var on_desk := false             # drawn onto the booklet lying on the bench (no screen dimming)
var _sheet: PanelContainer
var _content: VBoxContainer
var _nav_label: Label
var _prev: Button
var _next: Button
var _dim: ColorRect
var _token := 0
var _paper_rect: TextureRect
var _fold: TextureRect
var _flip: ColorRect
var _cover_mode := false

const GUTTER := 64.0              # empty strip over the fold: nothing is ever drawn across it
const HALF_W := 508.0             # one page of the open spread


func setup(k: Kit, d: Diagram, workflow: Node) -> void:
	kit = k
	diagram = d
	wf = workflow
	_build_pages()
	_build_frame()
	visible = false


const SUB_MAX := 4   # parts per booklet page; bigger modules are split into sub-steps like a printed sheet


func _build_pages() -> void:
	pages = [{"t": "cover"}, {"t": "info"}, {"t": "runners"}]
	var i := 0
	for m in kit.steps():
		var groups := sub_groups(m)
		var before: Array = []
		for j in groups.size():
			pages.append({"t": "step", "i": i, "module": m.name, "sub": j, "subs": groups.size(), "parts": groups[j], "before": before.duplicate()})
			before.append_array(groups[j])
		i += 1
	if _studio() != null:
		pages.append({"t": "station"})
		pages.append({"t": "final"})
	else:
		pages.append({"t": "paint"})


## The Paint It Myself workflow of this build, or null.
func _studio() -> PaintStudio:
	return wf.get("studio") as PaintStudio if wf != null else null


## Called when the build switches to (or leaves) the Paint It Myself workflow: the last pages change.
func rebuild_pages() -> void:
	var was := index
	_build_pages()
	index = clampi(was, 0, pages.size() - 1)
	refresh()


## the module's parts in number order, cut into pages of at most SUB_MAX (evenly)
func sub_groups(m: Kit.Mod) -> Array:
	var names: Array = m.part_names.duplicate()
	var nums: Dictionary = kit.def["numbers"]
	names.sort_custom(func(a, b): return String(nums.get(a, a)) < String(nums.get(b, b)))
	var n := int(ceil(float(names.size()) / SUB_MAX))
	n = maxi(n, 1)
	var size := int(ceil(float(names.size()) / n))
	var out: Array = []
	for a in range(0, names.size(), maxi(size, 1)):
		out.append(names.slice(a, a + size))
	return out


func step_page_index(step: int) -> int:
	return page_for_step(step)


## first page of the step, or the first sub-page with an unseated part; the last one when the step is finished
func page_for_step(step: int) -> int:
	var first := -1
	var last := -1
	for pi in pages.size():
		var pg: Dictionary = pages[pi]
		if pg["t"] == "step" and pg["i"] == step:
			if first < 0:
				first = pi
			last = pi
			for k in pg["parts"]:
				if not kit.placed[k]:
					return pi
	if first < 0:
		return pages.size() - 1
	return last


func _build_frame() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_dim = ColorRect.new()
	_dim.color = Color(0, 0, 0, 0.55)
	_dim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(_dim)
	_sheet = PanelContainer.new()
	var sb := StyleBoxFlat.new()
	sb.bg_color = PAPER
	sb.set_corner_radius_all(4)
	sb.set_content_margin_all(18)
	sb.border_color = Color(0.7, 0.66, 0.55)
	sb.set_border_width_all(2)
	sb.shadow_size = 14
	sb.shadow_color = Color(0, 0, 0, 0.45)
	_sheet.add_theme_stylebox_override("panel", sb)
	add_child(_sheet)
	var paper := TextureRect.new()
	paper.texture = _paper_texture()
	paper.stretch_mode = TextureRect.STRETCH_TILE
	paper.modulate = Color(1, 1, 1, 0.9)
	paper.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_sheet.add_child(paper)
	_paper_rect = paper
	var outer := VBoxContainer.new()
	_sheet.add_child(outer)
	_content = VBoxContainer.new()
	_content.size_flags_vertical = Control.SIZE_EXPAND_FILL
	outer.add_child(_content)
	var nav := HBoxContainer.new()
	outer.add_child(nav)
	_prev = Button.new()
	_prev.text = "<  Previous page"
	_prev.focus_mode = Control.FOCUS_NONE
	_prev.pressed.connect(func(): turn(-1))
	nav.add_child(_prev)
	_nav_label = Label.new()
	_nav_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_nav_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_nav_label.add_theme_color_override("font_color", INK)
	nav.add_child(_nav_label)
	_next = Button.new()
	_next.text = "Next page  >"
	_next.focus_mode = Control.FOCUS_NONE
	_next.pressed.connect(func(): turn(1))
	nav.add_child(_next)
	var close := Button.new()
	close.text = "Close (M)"
	close.focus_mode = Control.FOCUS_NONE
	close.pressed.connect(close_book)
	nav.add_child(close)
	_fold = TextureRect.new()
	var gt := GradientTexture2D.new()
	var gr := Gradient.new()
	gr.offsets = PackedFloat32Array([0.0, 0.5, 1.0])
	gr.colors = PackedColorArray([Color(0, 0, 0, 0), Color(0.25, 0.2, 0.1, 0.5), Color(0, 0, 0, 0)])
	gt.gradient = gr
	gt.width = 64
	gt.height = 4
	gt.fill_from = Vector2(0, 0)
	gt.fill_to = Vector2(1, 0)
	_fold.texture = gt
	_fold.stretch_mode = TextureRect.STRETCH_SCALE
	_fold.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_fold.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_fold)
	_flip = ColorRect.new()
	_flip.color = Color(0.93, 0.9, 0.82)
	_flip.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_flip.visible = false
	add_child(_flip)
	_layout()


func _layout() -> void:
	_cover_mode = pages.size() > 0 and index == 0 and not docked
	if docked:
		_dim.visible = false
		mouse_filter = Control.MOUSE_FILTER_IGNORE
		_sheet.anchor_left = 1.0
		_sheet.anchor_right = 1.0
		_sheet.anchor_top = 0.0
		_sheet.anchor_bottom = 0.0
		_sheet.offset_left = -456
		_sheet.offset_right = -10
		_sheet.offset_top = 10
		_sheet.offset_bottom = 520
		_fold.visible = false
	else:
		_dim.visible = not on_desk
		mouse_filter = Control.MOUSE_FILTER_STOP
		_sheet.anchor_left = 0.5
		_sheet.anchor_right = 0.5
		_sheet.anchor_top = 0.5
		_sheet.anchor_bottom = 0.5
		# a closed booklet shows only its cover; opened it is a two-page spread with a fold in the middle
		var hw := 192 if _cover_mode else 560
		_sheet.offset_left = -hw
		_sheet.offset_right = hw
		_sheet.offset_top = -300
		_sheet.offset_bottom = 244
		_fold.visible = not _cover_mode
		_fold.anchor_left = 0.5
		_fold.anchor_right = 0.5
		_fold.anchor_top = 0.5
		_fold.anchor_bottom = 0.5
		_fold.offset_left = -26
		_fold.offset_right = 26
		_fold.offset_top = -296
		_fold.offset_bottom = 240
	_prev.visible = not _cover_mode
	_nav_label.visible = not _cover_mode
	_paper_rect.modulate = Color(1, 1, 1, 0.0 if _cover_mode else 0.9)
	var sb := _sheet.get_theme_stylebox("panel") as StyleBoxFlat
	if sb:
		sb.bg_color = Color(0.09, 0.12, 0.22) if _cover_mode else PAPER


func _paper_texture() -> Texture2D:
	var img := Image.create(128, 128, false, Image.FORMAT_RGBA8)
	var rng := RandomNumberGenerator.new()
	rng.seed = 3
	for y in 128:
		for x in 128:
			var n := rng.randf_range(0.0, 0.07)
			var fib := 0.025 * sin(x * 0.55 + sin(y * 0.2) * 3.0)
			img.set_pixel(x, y, Color(0.9 + fib, 0.87 + fib, 0.78 + fib, n + 0.22))
	return ImageTexture.create_from_image(img)


func open_book(at_page := -1, dock := false) -> void:
	docked = dock
	_layout()
	if at_page >= 0:
		index = clampi(at_page, 0, pages.size() - 1)
	visible = true
	_show(index, false)


func close_book() -> void:
	visible = false
	closed.emit()


func turn(delta: int) -> void:
	var n := clampi(index + delta, 0, pages.size() - 1)
	if n == index:
		return
	# a finished step page: turning forward moves the build on to the next step
	if delta > 0 and pages[index]["t"] == "step" and pages[index]["sub"] == pages[index]["subs"] - 1 and wf != null and wf.has_method("step_done") and wf.step_done(pages[index]["i"]):
		step_turned.emit(pages[index]["i"])
	index = n
	_show(index, true)
	page_changed.emit(index)


func goto_page(n: int) -> void:
	index = clampi(n, 0, pages.size() - 1)
	_show(index, true)
	page_changed.emit(index)


func refresh() -> void:
	if visible:
		_show(index, false)


func _show(i: int, animate: bool) -> void:
	_token += 1
	var tok := _token
	var was_cover := _cover_mode
	_layout()
	if animate and _sheet.is_inside_tree() and not docked and not was_cover and not _cover_mode:
		# page turn: the right page lifts about the fold, swings over, and the next spread settles
		var r := _sheet.get_global_rect()
		var half := Rect2(r.position.x + r.size.x * 0.5, r.position.y + 4, r.size.x * 0.5 - 4, r.size.y - 8)
		_flip.visible = true
		_flip.position = half.position
		_flip.size = half.size
		_flip.pivot_offset = Vector2(0, half.size.y * 0.5)
		_flip.scale = Vector2(1, 1)
		_flip.color = Color(0.93, 0.9, 0.82)
		var tw := create_tween()
		tw.tween_property(_flip, "scale:x", 0.02, 0.14).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN)
		tw.tween_callback(func():
			_fill(i, tok)
			_flip.position = Vector2(r.position.x + 4, half.position.y)
			_flip.pivot_offset = Vector2(half.size.x, half.size.y * 0.5)
			_flip.color = Color(0.84, 0.81, 0.72))
		tw.tween_property(_flip, "scale:x", 1.0, 0.14).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_OUT)
		tw.parallel().tween_property(_flip, "modulate:a", 0.0, 0.14)
		tw.tween_callback(func():
			_flip.visible = false
			_flip.modulate.a = 1.0)
	else:
		_sheet.scale.x = 1.0
		_fill(i, tok)


func _lbl(parent: Control, text: String, size := 14, col := INK, bold := false) -> Label:
	var l := Label.new()
	l.text = text
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_color", col)
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	parent.add_child(l)
	return l


## The two pages of the open spread. Each shrinks its own content if it would run off the paper.
## The narrow docked reading stand has a single column instead.
func _spread_pages(parent: Control) -> Array:
	if docked:
		var one := HBoxContainer.new()
		one.size_flags_vertical = Control.SIZE_EXPAND_FILL
		parent.add_child(one)
		var a := VBoxContainer.new()
		var b := VBoxContainer.new()
		one.add_child(a)
		one.add_child(b)
		return [a, b]
	var row := HBoxContainer.new()
	row.size_flags_vertical = Control.SIZE_EXPAND_FILL
	row.add_theme_constant_override("separation", int(GUTTER))
	parent.add_child(row)
	var out: Array = []
	for side in 2:
		var holder := Control.new()
		holder.custom_minimum_size = Vector2(HALF_W, 0)
		holder.mouse_filter = Control.MOUSE_FILTER_IGNORE
		row.add_child(holder)
		var box := VBoxContainer.new()
		box.name = "page%d" % side
		holder.add_child(box)
		# A bound method, not a lambda: a deferred lambda with captures crashed the game once ("expected 2 arguments, called with 0")
		var fit := _fit_page.bind(box, holder)
		box.minimum_size_changed.connect(fit, CONNECT_DEFERRED)
		holder.resized.connect(fit, CONNECT_DEFERRED)
		out.append(box)
	return out


## Shrinks a page's content when it would run off the paper. Untyped: either node may have been freed by a rebuild.
func _fit_page(box, holder) -> void:
	if not is_instance_valid(box) or not is_instance_valid(holder) or holder.size.y <= 0.0:
		return
	var need: Vector2 = box.get_combined_minimum_size()
	var s := minf(1.0, minf(holder.size.x / maxf(need.x, 1.0), holder.size.y / maxf(need.y, 1.0)))
	box.scale = Vector2(s, s)
	box.size = holder.size / s


func _band(text: String, sub := "") -> Control:
	var pc := PanelContainer.new()
	var sb := StyleBoxFlat.new()
	sb.bg_color = INK
	sb.set_content_margin_all(8)
	pc.add_theme_stylebox_override("panel", sb)
	var h := HBoxContainer.new()
	pc.add_child(h)
	var a := _lbl(h, text, 22 if not docked else 16, Color.WHITE)
	a.autowrap_mode = TextServer.AUTOWRAP_OFF
	var stripe := ColorRect.new()
	stripe.color = ORANGE
	stripe.custom_minimum_size = Vector2(26, 0)
	h.add_child(stripe)
	var b := _lbl(h, sub, 13, Color(0.8, 0.82, 0.88))
	b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	b.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	return pc


func _pic(parent: Control, spec: Dictionary, min_size: Vector2) -> TextureRect:
	var tr := TextureRect.new()
	tr.custom_minimum_size = min_size
	tr.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	tr.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	parent.add_child(tr)
	var tok := _token
	spec["w"] = int(min_size.x * 1.3)
	spec["h"] = int(min_size.y * 1.3)
	var tex = await diagram.get_picture(spec)
	if is_instance_valid(tr) and tok == _token:
		tr.texture = tex
	return tr


func _fill(i: int, tok: int) -> void:
	if tok != _token:
		return
	for c in _content.get_children():
		c.queue_free()
	var pg: Dictionary = pages[i]
	_nav_label.text = "page %d / %d" % [i + 1, pages.size()]
	_prev.disabled = i == 0
	_next.disabled = i == pages.size() - 1
	_next.modulate = Color(1, 1, 1)
	match pg["t"]:
		"cover":
			_cover()
		"info":
			_info()
		"runners":
			_runners()
		"step":
			_step(pg)
		"paint":
			_paint()
		"station":
			_station()
		"final":
			_final()


func _cover() -> void:
	var def := kit.def
	if _cover_mode:
		var art: Texture2D = RetailPackage.manual_covers.get(KitDefs.selected)
		if art != null:
			var tr := TextureRect.new()
			tr.texture = art
			tr.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
			tr.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
			tr.size_flags_vertical = Control.SIZE_EXPAND_FILL
			_content.add_child(tr)
			return
		var meta := KitPlan.meta(def, kit.total())
		var v := VBoxContainer.new()
		v.size_flags_vertical = Control.SIZE_EXPAND_FILL
		_content.add_child(v)
		var br := _lbl(v, "MODELKIT PARADISE      %s" % meta["collection"], 14, Color(0.95, 0.6, 0.2))
		br.autowrap_mode = TextServer.AUTOWRAP_OFF
		var bar := ColorRect.new()
		bar.color = ORANGE
		bar.custom_minimum_size = Vector2(0, 5)
		v.add_child(bar)
		_pic(v, {"kind": "whole", "view": "q"}, Vector2(540, 230))
		var t := _lbl(v, String(def["title"]).to_upper(), 40, Color.WHITE)
		t.autowrap_mode = TextServer.AUTOWRAP_OFF
		_lbl(v, "%s   |   %s SCALE   |   %s PARTS" % [meta["designation"], meta["scale"], meta["parts"]], 15, Color(0.95, 0.75, 0.4))
		_lbl(v, "STEP-BY-STEP ASSEMBLY MANUAL", 18, Color(0.85, 0.88, 0.95))
		_lbl(v, "%s   |   Snap-fit, no glue" % meta["difficulty"], 13, Color(0.7, 0.74, 0.85))
		var op := _lbl(v, "Open the booklet: press Next page.", 14, Color(0.95, 0.6, 0.2))
		op.autowrap_mode = TextServer.AUTOWRAP_OFF
		return
	var halves := _spread_pages(_content)
	var left: VBoxContainer = halves[0]
	var right: VBoxContainer = halves[1]
	_pic(left, {"kind": "whole", "view": "q"}, Vector2(430, 420) if not docked else Vector2(200, 200))
	var brand := _lbl(right, "MODELKIT PARADISE", 13, ORANGE)
	brand.autowrap_mode = TextServer.AUTOWRAP_OFF
	_lbl(right, "NEURAL FRAME SERIES" if KitDefs.MECHAS.has(String(def["id"])) else "MECHANICAL ANIMAL SERIES", 12, Color(0.4, 0.4, 0.45))
	_lbl(right, String(def["title"]).to_upper(), 34 if not docked else 20, INK)
	var bar := ColorRect.new()
	bar.color = ORANGE
	bar.custom_minimum_size = Vector2(0, 6)
	right.add_child(bar)
	_lbl(right, "Assembly manual", 16)
	_lbl(right, "%d parts   %d runners   %d bags" % [kit.total(), kit.runner_nodes.size(), (def.get("bags", []) as Array).size()], 14)
	_lbl(right, "Difficulty: %s" % difficulty(), 14)
	_lbl(right, "Snap-fit, no glue. Hobby nippers recommended. Painting and decals optional.", 12, Color(0.35, 0.35, 0.4))
	_lbl(right, "Turn the page to begin.", 14, ORANGE)


func difficulty() -> String:
	var n := kit.total()
	var stars := 1 if n <= 30 else (2 if n <= 40 else 3)
	return "%s  (%s)" % ["*".repeat(stars) + "-".repeat(3 - stars), ["beginner", "intermediate", "advanced"][stars - 1]]


func _info() -> void:
	_content.add_child(_band("BEFORE YOU START", "kit information"))
	var halves := _spread_pages(_content)
	var a: VBoxContainer = halves[0]
	_lbl(a, "Kit: %s" % kit.def["title"], 16)
	_lbl(a, "Difficulty: %s" % difficulty(), 14)
	_lbl(a, "Parts: %d    Assembly steps: %d" % [kit.total(), kit.steps().size()], 14)
	_lbl(a, "\nTOOLS", 13, ORANGE)
	_lbl(a, "- Side cutters / nippers (on the bench)\n- Hobby knife (optional, to tidy gate marks)\n- Paints and decals (optional)", 13)
	_lbl(a, "\nHOW TO READ THE PAGES", 13, ORANGE)
	_lbl(a, "Blue parts are the ones you handle on this page; grey parts are already built. Dashed lines with an arrowhead show where each piece is pushed in. The small picture top right shows where the finished module is installed on the model. Part IDs (A01, B04...) are moulded next to every part on its runner.", 13)
	var b: VBoxContainer = halves[1]
	_lbl(b, "BAGS AND RUNNERS", 13, ORANGE)
	var bags: Array = kit.def.get("bags", [])
	for bi in bags.size():
		var opened: bool = wf != null and wf.bag_open(bi)
		_lbl(b, "%s: runners %s   %s" % [bags[bi]["name"], ", ".join(bags[bi]["runners"]), "(open)" if opened else "(sealed)"], 14)
	_lbl(b, "\nKEEP EVERYTHING: opened bags, spare runners and unused parts stay on the bench until the kit is finished.", 12, Color(0.35, 0.35, 0.4))


func _side_title(n: String) -> String:
	if n.ends_with(" L") or n.ends_with("_L"):
		return n.substr(0, n.length() - 2).to_upper() + "  (LEFT)"
	if n.ends_with(" R") or n.ends_with("_R"):
		return n.substr(0, n.length() - 2).to_upper() + "  (RIGHT)"
	return n.to_upper()


func _runners() -> void:
	_content.add_child(_band("RUNNER INVENTORY", "check the parts before you start"))
	var grids: Array = []
	for page_box in _spread_pages(_content):
		var g := GridContainer.new()
		g.columns = 2
		(page_box as Control).add_child(g)
		grids.append(g)
	var bags: Array = kit.def.get("bags", [])
	var rkeys: Array = kit.runner_parts.keys()
	rkeys.sort_custom(func(a, b): return KitPlan.runner_letter_of(kit.def, (kit.runner_parts[a] as Array)[0]) < KitPlan.runner_letter_of(kit.def, (kit.runner_parts[b] as Array)[0]))
	for rn in rkeys:
		var letter: String = KitPlan.runner_letter_of(kit.def, (kit.runner_parts[rn] as Array)[0])
		var v := VBoxContainer.new()
		v.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		(grids[0 if rkeys.find(rn) < ceili(rkeys.size() / 2.0) else 1] as GridContainer).add_child(v)
		var ids: Array = []
		for k in kit.runner_parts[rn]:
			ids.append(String(kit.def["numbers"][k]))
		ids.sort()
		_pic(v, {"kind": "runner", "parts": (kit.runner_parts[rn] as Array).duplicate(), "labels": (kit.runner_parts[rn] as Array).size() <= 7}, Vector2(246, 108) if not docked else Vector2(130, 70))
		_lbl(v, "RUNNER %s   (%s)   %d parts\n%s" % [letter, bags[KitPlan.bag_of_runner(kit.def, letter)]["name"] if bags.size() > 0 else "", ids.size(), " ".join(ids)], 11 if not docked else 9).custom_minimum_size.x = 246.0 if not docked else 130.0


func _step(pg: Dictionary) -> void:
	var si: int = pg["i"]
	var m: Kit.Mod = kit.steps()[si]
	var subi: int = pg["sub"]
	var subs: int = pg["subs"]
	var last_sub: bool = subi == subs - 1
	var st: Dictionary = wf.step_state(si) if wf != null else {}
	var done: bool = st.get("done", false)
	var bag: String = st.get("bag", "")
	_content.add_child(_band("STEP %d / %d    %s" % [si + 1, kit.steps().size(), _side_title(String(m.name))], "%s  -  runners %s%s" % [bag, st.get("runners", ""), "" if subs == 1 else "   (sheet %d of %d)" % [subi + 1, subs]]))
	var halves := _spread_pages(_content)
	var left: VBoxContainer = halves[0]
	var big := Vector2(500, 300) if not docked else Vector2(250, 150)
	var espec := {"kind": "explode", "module": m.name, "labels": true}
	if subs > 1:
		espec["sub"] = pg["parts"]
		espec["before"] = pg["before"]
	var built: Array = pg.get("before", []).duplicate()
	for j in si:
		built.append_array((kit.steps()[j] as Kit.Mod).part_names)
	var joints: Array = diagram.joints_for(pg["parts"], built).slice(0, 1 if docked else 3)
	if not joints.is_empty():
		big.y -= 80.0 if not docked else 30.0
	_pic(left, espec, big)
	if not joints.is_empty():
		_joint_panels(left, joints)
	var tl := HFlowContainer.new()
	left.add_child(tl)
	# required parts, with live state
	for k in pg["parts"]:
		var id: String = kit.def["numbers"].get(k, k)
		var s := "ok" if kit.placed[k] else ("clipped" if kit.cut[k] else "on runner")
		var chip := PanelContainer.new()
		var csb := StyleBoxFlat.new()
		csb.bg_color = Color(0.82, 0.93, 0.82) if kit.placed[k] else (Color(1.0, 0.9, 0.7) if kit.cut[k] else Color(0.9, 0.9, 0.92))
		csb.set_content_margin_all(5)
		csb.set_corner_radius_all(4)
		chip.add_theme_stylebox_override("panel", csb)
		tl.add_child(chip)
		_lbl(chip, "%s  %s" % [id, s], 13 if not docked else 10).autowrap_mode = TextServer.AUTOWRAP_OFF
	var right: VBoxContainer = halves[1]
	if docked:
		right.custom_minimum_size = Vector2(170, 0)
	if last_sub:
		_pic(right, {"kind": "attach", "module": m.name}, Vector2(430, 200) if not docked else Vector2(170, 110))
	var sub := HBoxContainer.new()
	right.add_child(sub)
	_pic(sub, {"kind": "module", "module": m.name, "view": "side"}, Vector2(150, 100) if not docked else Vector2(80, 60))
	var cap := _lbl(sub, "Finished %s\n(side view)" % m.name, 11 if not docked else 9)
	cap.autowrap_mode = TextServer.AUTOWRAP_OFF
	var text := ""
	var ids: Array = []
	for k in pg["parts"]:
		ids.append(String(kit.def["numbers"].get(k, k)))
	var runner_ids := {}
	for k in pg["parts"]:
		runner_ids[KitPlan.runner_letter_of(kit.def, k)] = true
	var lines: Array = []
	var stu := _studio()
	var held := stu != null and stu.stage == "build"
	if subs == 1:
		for stp in kit.def.get("steps", []):
			if _is_step_of(stp, m):
				for line in stp["text"]:
					if not (held and String(line).begins_with("Fit the finished")):
						lines.append(line)
	else:
		lines.append("Clip %s from runner %s." % [", ".join(ids), "/".join(runner_ids.keys())])
		# a joint is described on the sheet where its last part turns up, never before
		var seen: Array = []
		for k in (pg["before"] as Array) + (pg["parts"] as Array):
			seen.append(k)
		var later: Array = []
		for k in m.part_names:
			if not seen.has(k):
				later.append(String(kit.def["numbers"].get(k, k)))
		for stp in kit.def.get("steps", []):
			if _is_step_of(stp, m):
				for line in stp["text"]:
					var txt := String(line)
					if txt.begins_with("Clip") or (txt.begins_with("Fit the finished") and (not last_sub or held)):
						continue
					if _mentions(txt, ids) and not _mentions(txt, later):
						lines.append(line)
		if lines.size() == 1 and ids.size() > 1:
			lines.append("Plug %s together in number order." % " -> ".join(ids))
		elif lines.size() == 1:
			lines.append("Push %s into place on the part from the previous sheet." % ids[0])
		if subi > 0:
			lines.append("Grey parts are already built on the previous sheet.")
	var n := 1
	for line in lines:
		text += "%d. %s\n" % [n, line]
		n += 1
	if last_sub:
		if m.name == "Body":
			text += "%d. The finished Body is the main model: join the other modules to it.\n" % n
		elif m.in_place:
			text += "%d. This is the main model: build it on the stand.\n" % n
		elif held:
			text += "%d. Keep this finished module. It is painted at the painting station before final assembly.\n" % n
		else:
			text += "%d. Install on the model: the dashed lines show the position.\n" % n
	else:
		text += "%d. Turn the page for the next parts.\n" % n
	_lbl(right, text, 14 if not docked else 10)
	if done and last_sub:
		var stamp := _lbl(right, "STEP COMPLETE  -  turn the page", 16 if not docked else 12, Color(0.1, 0.55, 0.2))
		stamp.autowrap_mode = TextServer.AUTOWRAP_OFF
		_next.modulate = Color(0.6, 1.0, 0.6)


func _is_step_of(stp: Dictionary, m: Kit.Mod) -> bool:
	var name := String(stp["module"]).replace(" ", "_")
	return name == m.name.replace(" ", "_") or (name == "Chassis" and (m.in_place or m.name == "Body"))


func _mentions(line: String, ids: Array) -> bool:
	for id in ids:
		if line.contains(id):
			return true
	return false


## Framed close-ups under the exploded view, one per real pin-and-socket joint on this sheet.
func _joint_panels(parent: Control, joints: Array) -> void:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 8)
	parent.add_child(row)
	for d in joints:
		var frame := PanelContainer.new()
		var sb := StyleBoxFlat.new()
		sb.bg_color = Color(1, 1, 1, 0.75)
		sb.border_color = ORANGE
		sb.set_border_width_all(2)
		sb.set_corner_radius_all(8)
		sb.set_content_margin_all(4)
		frame.add_theme_stylebox_override("panel", sb)
		row.add_child(frame)
		var v := VBoxContainer.new()
		frame.add_child(v)
		_pic(v, {"kind": "joint", "joint": d}, Vector2(128, 82) if not docked else Vector2(80, 50))
		var cap := _lbl(v, "%s into %s" % [kit.def["numbers"].get(String(d["a"]), d["a"]), kit.def["numbers"].get(String(d["b"]), d["b"])], 11 if not docked else 9)
		cap.autowrap_mode = TextServer.AUTOWRAP_OFF


func _paint() -> void:
	_content.add_child(_band("PAINT AND DECALS", "optional finishing"))
	var halves := _spread_pages(_content)
	var l: VBoxContainer = halves[0]
	_pic(l, {"kind": "paint", "view": "q", "decals": kit.sticker_total() > 0}, Vector2(470, 330) if not docked else Vector2(230, 160))
	var r: VBoxContainer = halves[1]
	_lbl(r, "PAINT ZONES (colours match the diagram)", 13, ORANGE)
	var pal := ["F58C40", "59A6F2", "80CC73", "D973BF", "F2D94D"]
	var gi := 0
	for stp in kit.paint_steps():
		_lbl(r, "%d. %s" % [gi + 1, stp["name"]], 14)
		gi += 1
	_lbl(r, "\nIn the paint booth: sweep the airbrush over the glowing parts until they take their real colours.", 12)
	if kit.sticker_total() > 0:
		_lbl(r, "\nDECALS (numbered on the diagram)", 13, ORANGE)
		for i in kit.sticker_total():
			_lbl(r, "%d. %s" % [i + 1, kit.sticker_label(i)], 12)
	_lbl(r, "\nThe kit is finished when the last coat is dry. Take a photo!", 12, ORANGE)


func _station() -> void:
	_content.add_child(_band("PAINTING STATION", "paint each module on its own"))
	var halves := _spread_pages(_content)
	var l: VBoxContainer = halves[0]
	var st := _studio()
	_lbl(l, "1. Build every module on this mat (steps above).\n2. Press Move to painting station. The whole tray goes together.\n3. Spray each module at the booth. Right-drag turns it, F finds an unpainted angle, Z undoes.\n4. When every module is painted, press Return to workbench.", 14 if not docked else 10)
	var r: VBoxContainer = halves[1]
	_lbl(r, "MODULES", 13, ORANGE)
	if st != null:
		for n in st.module_names():
			var pct := int(100.0 * st.module_progress(n))
			_lbl(r, "%s    %s" % [n, "painted" if st.module_finished(n) else ("%d%%" % pct if pct > 0 else "not started")], 14 if not docked else 10)
	_lbl(r, "\nThe factory palette is free. Nothing is lost if you leave the booth: your paint is saved.", 12)


func _final() -> void:
	_content.add_child(_band("FINAL ASSEMBLY", "join the painted modules"))
	var halves := _spread_pages(_content)
	var st := _studio()
	var l: VBoxContainer = halves[0]
	var open := st != null and st.stage == "final"
	if not open:
		_lbl(l, "LOCKED\n\nThe modules are joined together only after every one has been painted at the booth.", 15 if not docked else 11, ORANGE)
	var r: VBoxContainer = halves[1]
	var n := 1
	for stp in kit.def.get("steps", []):
		for line in stp["text"]:
			if String(line).begins_with("Fit the finished"):
				_lbl(r, "%d. %s" % [n, line], 14 if not docked else 10, INK if open else Color(0.55, 0.55, 0.55))
				n += 1
	if open:
		_lbl(r, "\nThe kit is finished when the last module is on.", 12, ORANGE)
