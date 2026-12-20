class_name AppMarket
extends OsApp
## KitMarket: the model kit storefront, built from the kit catalogue and its existing box art.

const CATEGORIES := {"All": [], "Mechanical mammals": ["wolf", "rhino", "lion", "cheetah", "hyena", "panther", "bull"],
	"Insects and arthropods": ["scorpion", "lobster"], "Reptiles": ["ironjaw"],
	"Dinosaur series": ["rex", "ironcrest", "riftspine", "shatterback", "hellhorn"]}
const SORTS := ["Featured", "Price: low to high", "Price: high to low", "Most pieces"]

var category := "All"
var level := 0
var sort := 0
var query := ""
var detail := ""
var _grid_box: VBoxContainer
static var _dims := {}


func title() -> String:
	return "KitMarket"


func back() -> bool:
	if detail == "":
		return false
	detail = ""
	return true


static func art(id: String, which := "cover") -> Texture2D:
	if which == "cover":
		var stage := "res://assets/ui/kit_stage/%s.jpg" % id
		if ResourceLoader.exists(stage):
			return load(stage)
	var p := "res://assets/kits/%s/%s_%s.jpg" % [id, id, which]
	return load(p) if ResourceLoader.exists(p) else null


func locked(id: String) -> bool:
	return not eco().has_kit(id) and eco().followers < int(KitDefs.get_def(id)["need_followers"])


func price(id: String) -> int:
	return os.pc.price_of(id) if eco().has_kit(id) else int(KitDefs.get_def(id)["price"])


func status(id: String) -> String:
	var bits := []
	var sealed := int(col().stock.get(id, 0))
	if sealed > 0:
		bits.append("%d unopened box%s" % [sealed, "es" if sealed > 1 else ""])
	var built: int = col().models.filter(func(m): return m["kit"] == id).size()
	if built > 0:
		bits.append("%d built" % built)
	if bits.is_empty() and eco().has_kit(id):
		bits.append("In your collection")
	return ", ".join(bits)


func buy(id: String) -> void:
	var why := os.pc.buy_kit(id)
	os.notify(why if why != "" else "%s delivered to your storage shelves" % KitDefs.get_def(id)["title"])
	os.refresh()


func list() -> Array:
	var out := KitDefs.IDS.filter(func(id):
		return (category == "All" or (CATEGORIES[category] as Array).has(id)) and (level == 0 or os.pc.level_of(id) == level) \
			and (query == "" or String(KitDefs.get_def(id)["title"]).to_lower().contains(query.to_lower())))
	match sort:
		1: out.sort_custom(func(a, b): return price(a) < price(b))
		2: out.sort_custom(func(a, b): return price(a) > price(b))
		3: out.sort_custom(func(a, b): return os.pc.pieces(a) > os.pc.pieces(b))
	return out


func build(root: VBoxContainer) -> void:
	if detail != "":
		_detail(root)
		return
	var head := OsUi.flow(root)
	head.add_child(OsIcon.make("box", 30, HobbyOs.APPS["market"][3]))
	OsUi.label(head, "KitMarket", "Heading")
	if os.size.x >= 940.0:
		OsUi.label(head, "Snap-fit kits, delivered to your shelves", "Muted")
	var search := LineEdit.new()
	search.name = "Search"
	search.placeholder_text = "Search kits"
	search.text = query
	search.custom_minimum_size = Vector2(190, 0)
	search.right_icon = OsIcon.texture("search", OsUi.MUTED, 16)
	search.text_changed.connect(func(t):
		query = t
		_fill_grid())
	head.add_child(search)
	var order := OptionButton.new()
	order.focus_mode = Control.FOCUS_NONE
	for s in SORTS:
		order.add_item(s)
	order.selected = sort
	order.item_selected.connect(func(i):
		sort = i
		_fill_grid())
	head.add_child(order)
	var body := OsUi.scroll(root)
	_banner(body)
	var chips := OsUi.flow(body)
	for c in CATEGORIES:
		OsUi.chip(chips, c, c == category, func():
			category = c
			os.refresh())
	OsUi.label(chips, "   Difficulty", "Muted")
	for i in 4:
		OsUi.chip(chips, "All" if i == 0 else "Level %d" % i, i == level, func():
			level = i
			os.refresh())
	_grid_box = OsUi.vbox(body)
	_fill_grid()


func _banner(body: VBoxContainer) -> void:
	var pick := "rex"
	for id in KitDefs.IDS:
		if not eco().has_kit(id) and not locked(id):
			pick = id
			break
	var c := OsUi.card(body, OsUi.SURFACE_2, 0)
	var row := OsUi.hbox(c, 16)
	var narrow := os.size.x < 940.0
	OsUi.picture(row, art(pick), Vector2(170, 90) if narrow else Vector2(250, 112))
	var v := OsUi.vbox(row, 3)
	v.alignment = BoxContainer.ALIGNMENT_CENTER
	v.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	OsUi.label(v, "FEATURED KIT", "Accent")
	OsUi.label(v, KitDefs.get_def(pick)["title"], "Heading" if narrow else "Display", true)
	OsUi.label(v, "%d pieces  -  level %d  -  $%d" % [os.pc.pieces(pick), os.pc.level_of(pick), price(pick)], "Muted")
	var b := OsUi.button(row, "View kit", func():
		detail = pick
		os.refresh(), "Primary")
	b.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	OsUi.label(row, "")


func _fill_grid() -> void:
	if not is_instance_valid(_grid_box):
		return
	OsUi.clear(_grid_box)
	var ids := list()
	if ids.is_empty():
		OsUi.label(_grid_box, "No kits match.", "Muted")
		return
	var g := OsUi.grid(_grid_box, clampi(int((os.size.x - 90.0) / 292.0), 2, 4))
	for id in ids:
		var def := KitDefs.get_def(id)
		var c := OsUi.card(g, OsUi.SURFACE, 8)
		var pic := OsUi.picture(c, art(id), Vector2(0, 108))
		if locked(id):
			pic.modulate = Color(0.75, 0.75, 0.8)
		OsUi.label(c, def["title"]).add_theme_font_override("font", OsUi.bold())
		var meta := OsUi.hbox(c, 4)
		OsUi.label(meta, "%d pieces" % os.pc.pieces(id), "Muted")
		OsUi.space(meta)
		for i in 3:
			var dot := ColorRect.new()
			dot.custom_minimum_size = Vector2(12, 5)
			dot.size_flags_vertical = Control.SIZE_SHRINK_CENTER
			dot.color = OsUi.ACCENT if i < os.pc.level_of(id) else OsUi.SURFACE_3
			meta.add_child(dot)
		var st := status(id)
		OsUi.label(c, st if st != "" else ("Unlocks at %d followers" % int(def["need_followers"]) if locked(id) else "Available"), "Accent" if st != "" else "Muted")
		var row := OsUi.hbox(c, 5)
		OsUi.label(row, "Free" if price(id) == 0 else "$%d" % price(id), "Heading")
		OsUi.space(row)
		OsUi.button(row, "Details", func():
			detail = id
			os.refresh()).name = "Details_" + id
		OsUi.button(row, "Locked" if locked(id) else "Buy", buy.bind(id), "Primary", not locked(id) and eco().money >= price(id)).name = "Buy_" + id


func _size_of(id: String) -> Vector3:
	if not _dims.has(id):
		var m := ModelView.build({"kit": id, "colors": {}})
		_dims[id] = (m.get_meta("box") as AABB).size * Workbench.KIT_SCALE
		m.free()
	return _dims[id]


func _detail(root: VBoxContainer) -> void:
	var id := detail
	var def := KitDefs.get_def(id)
	var head := OsUi.hbox(root)
	OsUi.button(head, "Back to store", func():
		detail = ""
		os.refresh(), "Ghost", true, "back")
	OsUi.label(head, def["title"], "Heading")
	var body := OsUi.scroll(root)
	var row := OsUi.hbox(body, 14)
	var left := OsUi.vbox(row, 8)
	var w := clampf(os.size.x * 0.34, 280.0, 440.0)
	OsUi.picture(left, art(id), Vector2(w, w * 0.62))
	OsUi.label(left, "Box art", "Muted")
	OsUi.picture(left, art(id, "side"), Vector2(w, w * 0.34), false)
	var v := OsUi.vbox(row, 8)
	v.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	OsUi.label(v, String(def.get("blurb", "")), "", true)
	var d := _size_of(id)
	var box := BoxArt.outer(id) * Workbench.KIT_SCALE
	var facts := OsUi.grid(v, 2, 6)
	for f in [["Pieces", str(os.pc.pieces(id))], ["Difficulty", ["Beginner", "Intermediate", "Advanced"][os.pc.level_of(id) - 1]],
			["Finished size", "%d long x %d high x %d wide cm" % [roundi(maxf(d.x, d.z)), roundi(d.y), roundi(minf(d.x, d.z))]],
			["Box", "%d x %d x %d cm" % [roundi(box.x), roundi(box.z), roundi(box.y)]],
			["You have", status(id) if status(id) != "" else "Not owned yet"]]:
		OsUi.label(facts, f[0], "Muted")
		OsUi.label(facts, f[1])
	OsUi.label(v, "Free" if price(id) == 0 else "$%d" % price(id), "Display")
	if locked(id):
		OsUi.label(v, "Unlocks at %d followers. You have %d." % [def["need_followers"], eco().followers], "Accent")
	OsUi.button(v, "Buy this kit", buy.bind(id), "Primary", not locked(id) and eco().money >= price(id)).name = "Buy_" + id
	if not locked(id) and eco().money < price(id):
		OsUi.label(v, "Not enough money yet. Post photographs on Modelgram to earn more.", "Muted", true)
