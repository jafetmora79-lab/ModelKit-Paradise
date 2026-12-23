class_name AppMarket
extends OsApp
## KitMarket: the model kit storefront, built from the kit catalogue and its existing box art.

const CATEGORIES := {"All": [], "Mechanical mammals": ["wolf", "rhino", "lion", "cheetah", "hyena", "panther", "bull"],
	"Insects and arthropods": ["scorpion", "lobster"], "Reptiles": ["ironjaw"],
	"Dinosaur series": ["rex", "ironcrest", "riftspine", "shatterback", "hellhorn"],
	"Humanoid frames": ["phantom", "ravager", "bastion", "velocity", "eclipse", "seraph", "ronin", "reaper"],
	"Chibi frames": ["chibi_phantom", "chibi_eclipse"],
	"Mythic Frame Series": ["azure_emperor"]}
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


static var _art := {}       # box pictures stay loaded, so reopening the shop does not read them from disk again


static func art(id: String, which := "cover") -> Texture2D:
	var key := id + ":" + which
	if not _art.has(key):
		var p := "res://assets/kits/%s/%s_%s.jpg" % [id, id, which]
		var stage := "res://assets/ui/kit_stage/%s.jpg" % id
		if which == "cover" and ResourceLoader.exists(stage):
			p = stage
		_art[key] = load(p) if ResourceLoader.exists(p) else null
	return _art[key]


func locked(id: String) -> bool:
	return not eco().has_kit(id) and not eco().meets(int(KitDefs.get_def(id)["need_followers"]))


func price(id: String) -> int:
	return os.pc.price_now(id, eco(), col()) if eco().has_kit(id) else int(KitDefs.get_def(id)["price"])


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
	if Profile.sandbox():
		var no := hub().start_kit(id)
		if no != "":
			os.notify(no)
		return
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
	head.add_child(OsIcon.make("box", 31, Color(HobbyOs.APPS["market"][3], 0.15), HobbyOs.APPS["market"][3]))
	OsUi.label(head, "KitMarket", "Heading")
	OsUi.label(head, "%d kits" % KitDefs.IDS.size(), "Muted")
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
	var chips := OsUi.flow(body)
	for c in CATEGORIES:
		if c != "All" and not (CATEGORIES[c] as Array).any(func(k): return KitDefs.IDS.has(k)):
			continue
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


func _fill_grid() -> void:
	if not is_instance_valid(_grid_box):
		return
	OsUi.clear(_grid_box)
	var ids := list()
	if ids.is_empty():
		OsUi.label(_grid_box, "No kits match.", "Muted")
		return
	var g := OsUi.grid(_grid_box, clampi(int((os.size.x - (240 if os.size.x >= 1100 else 98)) / 254.0), 2, 4))
	_fill_cards(g, ids)
	if KitDefs.Demo.on() and category == "All" and level == 0 and query == "":
		var rest := KitDefs.ALL.filter(func(id): return not KitDefs.IDS.has(id))
		OsUi.label(_grid_box, "%d more kits in the full game" % rest.size(), "Heading")
		var more := OsUi.grid(_grid_box, clampi(int((os.size.x - (240 if os.size.x >= 1100 else 98)) / 190.0), 3, 6))
		for id in rest:
			var c := OsUi.card(more, OsUi.SURFACE, 6)
			var pic := OsUi.picture(c, art(id), Vector2(0, 92))
			pic.modulate = Color(0.8, 0.8, 0.85)
			OsUi.label(c, KitDefs.get_def(id)["title"], "Muted", true)


func _fill_cards(g: Container, ids: Array) -> void:
	for id in ids:
		var def := KitDefs.get_def(id)
		var c := OsUi.card(g, OsUi.SURFACE, 8)
		var pic := OsUi.picture(c, art(id), Vector2(0, 128))
		if locked(id):
			pic.modulate = Color(0.75, 0.75, 0.8)
		OsUi.label(c, def["title"], "Heading", true).add_theme_font_size_override("font_size", 21)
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
		OsUi.label(row, "" if Profile.sandbox() else ("Free" if price(id) == 0 else "$%d" % price(id)), "Money")
		OsUi.space(row)
		OsUi.button(row, "Details", func():
			detail = id
			os.refresh()).name = "Details_" + id
		OsUi.button(row, "Build" if Profile.sandbox() else ("Locked" if locked(id) else "Buy"), buy.bind(id), "Primary", not locked(id) and eco().afford(price(id))).name = "Buy_" + id


## Finished sizes (bench units) for a kit whose files are not here yet: on the web nothing is downloaded just to print them.
## tests/kit_packs_test.gd checks these.
const SIZES := {
	"wolf": Vector3(11.633, 5.000, 2.783), "rhino": Vector3(10.000, 6.844, 5.252), "lion": Vector3(10.000, 5.017, 3.845),
	"scorpion": Vector3(9.995, 5.298, 7.964), "cheetah": Vector3(10.000, 4.538, 4.704), "hyena": Vector3(10.000, 5.007, 4.402),
	"panther": Vector3(10.000, 4.411, 3.561), "bull": Vector3(10.000, 4.568, 4.460), "lobster": Vector3(5.200, 4.272, 9.995),
	"ironjaw": Vector3(11.952, 3.034, 7.564), "rex": Vector3(11.956, 6.381, 5.888), "ironcrest": Vector3(11.935, 6.778, 5.455),
	"riftspine": Vector3(11.971, 5.558, 4.616), "shatterback": Vector3(11.955, 5.592, 3.652), "hellhorn": Vector3(11.963, 7.115, 5.478),
	"phantom": Vector3(3.607, 4.938, 1.484), "ravager": Vector3(3.514, 4.937, 1.394), "bastion": Vector3(3.565, 4.935, 1.626),
	"velocity": Vector3(3.335, 4.937, 1.369), "eclipse": Vector3(3.028, 4.936, 1.104), "azure_emperor": Vector3(11.989, 5.532, 3.261),
	"seraph": Vector3(4.556, 4.946, 1.648), "ronin": Vector3(3.150, 4.945, 2.345), "chibi_phantom": Vector3(2.958, 3.228, 1.430),
	"chibi_eclipse": Vector3(2.083, 3.227, 1.232), "reaper": Vector3(4.596, 4.939, 2.556),
}


func _size_of(id: String) -> Vector3:
	if not _dims.has(id):
		if not ModelView.KitPacks.has(id):
			return (SIZES[id] as Vector3) * Workbench.KIT_SCALE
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
	if not Profile.sandbox():
		OsUi.label(v, "Free" if price(id) == 0 else "$%d" % price(id), "Display")
	if locked(id):
		OsUi.label(v, "Unlocks at %d followers. You have %d." % [def["need_followers"], eco().followers], "Accent")
	OsUi.button(v, "Build this kit" if Profile.sandbox() else "Buy this kit", buy.bind(id), "Primary", not locked(id) and eco().afford(price(id))).name = "Buy_" + id
	if not locked(id) and not eco().afford(price(id)):
		OsUi.label(v, "Not enough money yet. Post photographs on Modelgram to earn more.", "Muted", true)
