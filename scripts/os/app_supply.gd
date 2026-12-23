class_name AppSupply
extends OsApp
## HobbySupply: paints as bottles, then tools and supplies that change how a model is built, finished, photographed or
## sold (see Supplies). Purchases appear on the rack and in the tool storage.

const CATEGORIES := ["All", "Paints", "Metallic paints", "Cutters", "Sanding", "Painting", "Photography", "Display"]
const TOOL_IMAGES := {
	"file_set": preload("res://assets/ui/shop/file_set.png"),
	"tweezers": preload("res://assets/ui/shop/tweezers.png"),
	"sanding_sticks": preload("res://assets/ui/shop/sanding_sticks.png"),
}
const ICONS := {"spare_nippers": "nippers", "topcoat_matte": "brush", "topcoat_gloss": "brush", "diffuser": "camera", "display_base": "box"}

var category := "All"


func title() -> String:
	return "HobbySupply"


func _paint_in(id: String) -> bool:
	match category:
		"All", "Paints": return true
		"Metallic paints": return PaintShop.finish_of(id) == "Metallic"
	return false


func build(root: VBoxContainer) -> void:
	var head := OsUi.hbox(root)
	head.add_child(OsIcon.make("brush", 31, Color(HobbyOs.APPS["supply"][3], 0.15), HobbyOs.APPS["supply"][3]))
	OsUi.label(head, "HobbySupply", "Heading")
	OsUi.label(head, "Tools and supplies" if KitDefs.Demo.on() else "Paints, tools and supplies", "Muted")
	var chips := OsUi.flow(root)
	for c in CATEGORIES:
		if KitDefs.Demo.on() and String(c).ends_with("aints"):
			continue
		OsUi.chip(chips, c, c == category, func():
			category = c
			os.refresh()).name = "Cat" + c.replace(" ", "")
	var body := OsUi.scroll(root)
	var cols := clampi(int((os.size.x - 100.0) / 186.0), 3, 6)
	var items := Supplies.ITEMS.keys().filter(func(id): return category == "All" or Supplies.ITEMS[id]["group"] == category)
	if not items.is_empty():
		var t := OsUi.grid(body, clampi(int((os.size.x - 92.0) / 270.0), 2, 4))
		for id in items:
			_item(t, id)
	var paints := PaintShop.PAINTS.keys().filter(_paint_in)
	if paints.is_empty() or KitDefs.Demo.on():          # original colours only in the demo
		return
	OsUi.label(body, "Paints", "Heading")
	var g := OsUi.grid(body, cols)
	for id in paints:
		var spec: Array = PaintShop.PAINTS[id]
		var have := col().paints.has(id)
		var c := OsUi.card(g, OsUi.SURFACE, 9)
		c.add_child(OsIcon.Bottle.make(spec[1], float(spec[2]) > 0.0, PaintShop.finish_of(id) == "Matte", Vector2(90, 92)))
		var row := OsUi.hbox(c, 6)
		var sw := ColorRect.new()
		sw.color = spec[1]
		sw.custom_minimum_size = Vector2(12, 12)
		sw.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		row.add_child(sw)
		OsUi.label(row, spec[0]).add_theme_font_override("font", OsUi.bold())
		OsUi.label(c, PaintShop.finish_of(id) + " finish", "Muted")
		OsUi.button(c, "Owned" if have else "Buy  $%d" % spec[3], func():
			var why := PaintShop.buy_paint(col(), eco(), id)
			os.notify(why if why != "" else "%s added to your paint rack" % spec[0])
			hub().refresh_world()
			os.refresh(), "" if have else "Primary", not have and eco().afford(int(spec[3]))).name = "Paint_" + id


func _item(grid: GridContainer, id: String) -> void:
	var it: Dictionary = Supplies.ITEMS[id]
	var permanent := int(it["uses"]) == 0
	var have := permanent and Supplies.owns(col(), id)
	var c := OsUi.card(grid, OsUi.SURFACE, 9)
	var row := OsUi.hbox(c)
	if TOOL_IMAGES.has(id):
		var photo := TextureRect.new()
		photo.custom_minimum_size = Vector2(64, 64)
		photo.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		photo.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		photo.texture = TOOL_IMAGES[id]
		row.add_child(photo)
	else:
		row.add_child(OsIcon.make(ICONS[id], 56, Color("392d49"), Color("e5abfa")))
	var v := OsUi.vbox(row, 0)
	v.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	OsUi.label(v, it["name"], "Heading", true).add_theme_font_size_override("font_size", 20)
	OsUi.label(v, it["group"] + ("" if permanent or Profile.sandbox() else "  ·  %d left" % Supplies.count(col(), id)), "Accent")
	var text := OsUi.label(c, it["text"], "Muted", true)
	text.size_flags_vertical = Control.SIZE_EXPAND_FILL
	OsUi.button(c, "Unlimited" if Profile.sandbox() else ("Owned" if have else "Buy  $%d" % it["price"]), func():
		var why := Supplies.buy(col(), eco(), id)
		os.notify(why if why != "" else "%s delivered" % it["name"])
		hub().refresh_world()
		os.refresh(), "" if have else "Primary", not have and not Profile.sandbox() and eco().afford(int(it["price"]))).name = "Item_" + id
